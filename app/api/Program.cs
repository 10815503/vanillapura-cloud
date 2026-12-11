using System.Diagnostics;
using System.Security.Claims;
using System.Threading.RateLimiting;
using Azure.Monitor.OpenTelemetry.AspNetCore;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using VanillaPura.Api.Data;
using VanillaPura.Api.Models;
using VanillaPura.Api.Services;

var builder = WebApplication.CreateBuilder(args);

// ---- Database ---------------------------------------------------------------
// In Azure the connection string comes from Key Vault: the Container App reads the
// secret with its managed identity and passes it in as ConnectionStrings__Database.
// Locally it comes from .NET user-secrets. It is never in source control.
var connectionString = builder.Configuration.GetConnectionString("Database")
    ?? throw new InvalidOperationException(
        "Connection string 'Database' is missing. See README: Configuration.");

builder.Services.AddDbContext<AppDbContext>(options => options.UseNpgsql(connectionString));

// Login-cookie signing keys live in the database (data_protection_keys), so every
// container instance uses the same keys and sign-ins survive restarts.
builder.Services.AddDataProtection()
    .SetApplicationName("VanillaPura")
    .PersistKeysToDbContext<AppDbContext>();

// ---- Monitoring -------------------------------------------------------------
// Sends requests, dependencies (SQL), exceptions and logs to Application Insights
// when the connection string is configured (it is set by Terraform in Azure).
if (!string.IsNullOrWhiteSpace(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
    builder.Services.AddOpenTelemetry().UseAzureMonitor();

// ---- Running behind the Container Apps ingress ------------------------------
// The ingress terminates HTTPS and forwards the request. Trust its X-Forwarded-*
// headers so the app knows the real scheme (for secure cookies) and the real
// client IP (for the login rate limit).
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.KnownIPNetworks.Clear();
    options.KnownProxies.Clear();
});

// ---- Login and role-based access (FR-01, NFR-01) ----------------------------
// A secure, HttpOnly cookie holds the signed-in user and their role. The React
// app is served by this same API, so the browser sends the cookie automatically
// and JavaScript can never read it.
builder.Services
    .AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
    .AddCookie(options =>
    {
        options.Cookie.Name = "vp_auth";
        options.Cookie.HttpOnly = true;
        options.Cookie.SameSite = SameSiteMode.Strict;
        options.Cookie.SecurePolicy = builder.Environment.IsDevelopment()
            ? CookieSecurePolicy.SameAsRequest
            : CookieSecurePolicy.Always;  // HTTPS-only in Azure
        options.ExpireTimeSpan = TimeSpan.FromHours(8);
        options.SlidingExpiration = true;
        // An API should answer 401/403, not redirect to a login page.
        options.Events.OnRedirectToLogin = ctx => { ctx.Response.StatusCode = 401; return Task.CompletedTask; };
        options.Events.OnRedirectToAccessDenied = ctx => { ctx.Response.StatusCode = 403; return Task.CompletedTask; };
    });

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("ViewInventory", p => p.RequireRole("InventoryStaff", "Leadership"))
    .AddPolicy("EditInventory", p => p.RequireRole("InventoryStaff"))
    .AddPolicy("Leadership", p => p.RequireRole("Leadership"));

// Slow down password guessing: 5 login attempts per minute per IP address.
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("login", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 5, Window = TimeSpan.FromMinutes(1) }));
});

// ---- Hourly sync with the simulated store (FR-05, revised) ------------------
builder.Services.AddHostedService<StoreSyncService>();

var app = builder.Build();

app.UseForwardedHeaders();
if (!app.Environment.IsDevelopment())
    app.UseHsts();

app.UseDefaultFiles();   // serves wwwroot/index.html (the built React app)
app.UseStaticFiles();
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();

var api = app.MapGroup("/api");

// ---- Health checks (public) ---------------------------------------------------
// /healthz: the container is up (used by the Container Apps liveness probe).
app.MapGet("/healthz", () => Results.Ok(new { status = "ok" }));

// /api/health/db: the app can reach PostgreSQL (used by the post-deploy smoke test).
api.MapGet("/health/db", async (AppDbContext db) =>
{
    if (!await db.Database.CanConnectAsync())
        return Results.Problem("Cannot connect to the database.");

    return Results.Ok(new
    {
        database = "connected",
        products = await db.Products.CountAsync(),
        orders = await db.SalesOrders.CountAsync(),
        checkedAtUtc = DateTime.UtcNow
    });
});

// ---- Auth -------------------------------------------------------------------
api.MapPost("/auth/login", async (LoginRequest req, AppDbContext db, HttpContext http, ILogger<Program> log) =>
{
    var email = (req.Email ?? "").Trim().ToLowerInvariant();
    if (email.Length == 0 || string.IsNullOrEmpty(req.Password))
        return Results.BadRequest("Email and password are required.");

    // The bcrypt check runs in PostgreSQL (pgcrypto), so the stored hash never
    // leaves the database. The values are sent as query parameters, not pasted
    // into the SQL text, so this is safe from SQL injection.
    var user = await db.AppUsers
        .FromSqlInterpolated($"SELECT * FROM app_users WHERE email = {email} AND is_active AND password_hash = crypt({req.Password}, password_hash)")
        .AsNoTracking()
        .FirstOrDefaultAsync();

    if (user is null)
    {
        log.LogWarning("Failed login for {Email} from {Ip}", email, http.Connection.RemoteIpAddress);
        return Results.Unauthorized();   // same answer for wrong email or wrong password
    }

    var claims = new List<Claim>
    {
        new(ClaimTypes.NameIdentifier, user.Id.ToString()),
        new(ClaimTypes.Email, user.Email),
        new(ClaimTypes.Name, user.DisplayName),
        new(ClaimTypes.Role, user.Role)
    };
    await http.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme,
        new ClaimsPrincipal(new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme)));

    log.LogInformation("User {Email} signed in as {Role}", user.Email, user.Role);
    return Results.Ok(new UserDto(user.Id, user.Email, user.DisplayName, user.Role));
}).RequireRateLimiting("login");

api.MapPost("/auth/logout", async (HttpContext http) =>
{
    await http.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
    return Results.NoContent();
});

api.MapGet("/auth/me", (ClaimsPrincipal user) => Results.Ok(new UserDto(
    int.Parse(user.FindFirstValue(ClaimTypes.NameIdentifier)!),
    user.FindFirstValue(ClaimTypes.Email)!,
    user.FindFirstValue(ClaimTypes.Name)!,
    user.FindFirstValue(ClaimTypes.Role)!))).RequireAuthorization();

// ---- Inventory page (FR-02) -------------------------------------------------
api.MapGet("/inventory", async (AppDbContext db) =>
    await db.Products
        .Where(p => p.IsActive && p.InventoryLevel != null)
        .OrderBy(p => p.Category).ThenBy(p => p.Name)
        .Select(p => new InventoryItemDto(
            p.Id, p.Sku, p.Name, p.Category,
            p.InventoryLevel!.QuantityOnHand,
            p.ReorderThreshold,
            p.InventoryLevel.QuantityOnHand < p.ReorderThreshold,
            p.InventoryLevel.UpdatedAt))
        .ToListAsync())
    .RequireAuthorization("ViewInventory");

// Manual stock update: saves the new quantity AND logs it in the ledger, with the
// signed-in user, in one database transaction so the two can never disagree.
api.MapPut("/inventory/{productId:int}", async (int productId, AdjustInventoryRequest req,
    AppDbContext db, ClaimsPrincipal user, ILogger<Program> log) =>
{
    if (req.NewQuantity < 0 || req.NewQuantity > 100_000)
        return Results.BadRequest("Quantity must be between 0 and 100,000.");
    var reason = (req.Reason ?? "").Trim();
    if (reason.Length == 0)
        return Results.BadRequest("A reason is required for every manual adjustment.");
    if (reason.Length > 100)
        return Results.BadRequest("Keep the reason under 100 characters.");

    var userId = int.Parse(user.FindFirstValue(ClaimTypes.NameIdentifier)!);

    await using var tx = await db.Database.BeginTransactionAsync();
    var level = await db.InventoryLevels
        .FromSqlInterpolated($"SELECT * FROM inventory_levels WHERE product_id = {productId} FOR UPDATE")
        .SingleOrDefaultAsync();
    if (level is null)
        return Results.NotFound($"No inventory record for product {productId}.");

    var change = req.NewQuantity - level.QuantityOnHand;
    if (change == 0)
        return Results.Ok(new { productId, level.QuantityOnHand, change, message = "No change." });

    level.QuantityOnHand = req.NewQuantity;
    level.UpdatedAt = DateTime.UtcNow;
    db.InventoryTransactions.Add(new InventoryTransaction
    {
        ProductId = productId,
        ChangeQty = change,
        TransactionType = "Adjustment",
        Reference = reason,
        UserId = userId,
        CreatedAt = DateTime.UtcNow
    });
    await db.SaveChangesAsync();
    await tx.CommitAsync();

    log.LogInformation("User {UserId} adjusted product {ProductId} by {Change} ({Reason})", userId, productId, change, reason);
    return Results.Ok(new { productId, level.QuantityOnHand, change });
}).RequireAuthorization("EditInventory");

// Audit trail: the latest manual adjustments and who made them.
api.MapGet("/inventory/adjustments", async (AppDbContext db, int? limit) =>
{
    var take = Math.Clamp(limit ?? 10, 1, 100);
    var rows = await (
        from t in db.InventoryTransactions
        where t.TransactionType == "Adjustment"
        join u in db.AppUsers on t.UserId equals (int?)u.Id into users
        from u in users.DefaultIfEmpty()
        orderby t.CreatedAt descending
        select new AdjustmentDto(t.Id, t.Product.Sku, t.Product.Name, t.ChangeQty, t.Reference,
                                 u == null ? null : u.DisplayName, t.CreatedAt))
        .Take(take)
        .ToListAsync();
    return Results.Ok(rows);
}).RequireAuthorization("ViewInventory");

// ---- Dashboard (FR-03, FR-04) - leadership only -----------------------------
var dash = api.MapGroup("/dashboard").RequireAuthorization("Leadership");

dash.MapGet("/low-stock", async (AppDbContext db) =>
    await db.InventoryLevels
        .Where(l => l.QuantityOnHand < l.Product.ReorderThreshold)
        .OrderByDescending(l => l.Product.ReorderThreshold - l.QuantityOnHand)
        .Select(l => new LowStockDto(
            l.Product.Sku, l.Product.Name, l.QuantityOnHand,
            l.Product.ReorderThreshold, l.Product.ReorderThreshold - l.QuantityOnHand))
        .ToListAsync());

dash.MapGet("/sales-trend", async (AppDbContext db, int? months) =>
{
    // Measured back from the most recent order, so the simulated data always shows a full window.
    var latest = await db.SalesOrders.MaxAsync(o => (DateTime?)o.OrderDate);
    if (latest is null) return Results.Ok(Array.Empty<SalesTrendPointDto>());

    var since = new DateTime(latest.Value.Year, latest.Value.Month, 1, 0, 0, 0, DateTimeKind.Utc)
        .AddMonths(-(Math.Clamp(months ?? 12, 1, 36) - 1));

    var rows = await db.SalesOrders
        .Where(o => o.Status != "Cancelled" && o.OrderDate >= since)
        .GroupBy(o => new { o.OrderDate.Year, o.OrderDate.Month })
        .Select(g => new { g.Key.Year, g.Key.Month, Orders = g.Count(), Revenue = g.Sum(o => o.TotalAmount) })
        .OrderBy(r => r.Year).ThenBy(r => r.Month)
        .ToListAsync();

    return Results.Ok(rows.Select(r => new SalesTrendPointDto($"{r.Year}-{r.Month:00}", r.Orders, r.Revenue)));
});

dash.MapGet("/top-products", async (AppDbContext db, int? limit) =>
{
    var rows = await db.SalesOrderItems
        .GroupBy(i => i.Product.Name)
        .Select(g => new { Name = g.Key, UnitsSold = g.Sum(i => i.Quantity), Revenue = g.Sum(i => i.Quantity * i.UnitPrice) })
        .OrderByDescending(r => r.Revenue)
        .Take(Math.Clamp(limit ?? 10, 1, 50))
        .ToListAsync();

    return rows.Select(r => new TopProductDto(r.Name, r.UnitsSold, r.Revenue));
});

dash.MapGet("/kpis", async (AppDbContext db) => new KpiDto(
    TotalSales: await db.SalesOrders.Where(o => o.Status != "Cancelled").SumAsync(o => o.TotalAmount),
    UnitsSold: await db.SalesOrderItems.SumAsync(i => i.Quantity),
    LowStockItems: await db.InventoryLevels.CountAsync(l => l.QuantityOnHand < l.Product.ReorderThreshold),
    InventoryValueAtCost: await db.InventoryLevels.SumAsync(l => l.QuantityOnHand * l.Product.UnitCost)));

// ---- Sync status and manual run (operations) - leadership only --------------
var sync = api.MapGroup("/sync").RequireAuthorization("Leadership");

sync.MapGet("/runs", async (AppDbContext db, int? limit) =>
    await db.SyncRuns
        .OrderByDescending(r => r.Id)
        .Take(Math.Clamp(limit ?? 5, 1, 50))
        .Select(r => new SyncRunDto(r.Id, r.StartedAt, r.FinishedAt, r.Status, r.OrdersImported, r.Notes))
        .ToListAsync());

sync.MapPost("/run-now", async (AppDbContext db, ILogger<Program> log) =>
{
    var sw = Stopwatch.StartNew();
    var run = await StoreSync.RunOnceAsync(db);
    log.LogInformation("Manual sync run {Id}: {Status}, {Orders} orders in {Ms} ms",
        run?.Id, run?.Status, run?.OrdersImported, sw.ElapsedMilliseconds);
    return run is null
        ? Results.Problem("Sync ran but no result was recorded.")
        : Results.Ok(new SyncRunDto(run.Id, run.StartedAt, run.FinishedAt, run.Status, run.OrdersImported, run.Notes));
});

// Anything that is not /api/... is a page in the React app.
app.MapFallbackToFile("index.html");

app.Run();
