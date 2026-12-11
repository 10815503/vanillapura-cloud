using System.Text.RegularExpressions;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;
using VanillaPura.Api.Models;

namespace VanillaPura.Api.Data;

public class AppDbContext(DbContextOptions<AppDbContext> options) : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<AppUser> AppUsers => Set<AppUser>();
    public DbSet<Product> Products => Set<Product>();
    public DbSet<InventoryLevel> InventoryLevels => Set<InventoryLevel>();
    public DbSet<SalesOrder> SalesOrders => Set<SalesOrder>();
    public DbSet<SalesOrderItem> SalesOrderItems => Set<SalesOrderItem>();
    public DbSet<InventoryTransaction> InventoryTransactions => Set<InventoryTransaction>();
    public DbSet<SyncRun> SyncRuns => Set<SyncRun>();

    // Login-cookie signing keys are stored in PostgreSQL so every container
    // instance shares them and users stay signed in after a restart.
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<AppUser>().ToTable("app_users");
        b.Entity<Product>().ToTable("products");
        b.Entity<SalesOrder>().ToTable("sales_orders");
        b.Entity<SyncRun>().ToTable("sync_runs");
        b.Entity<DataProtectionKey>().ToTable("data_protection_keys");

        b.Entity<InventoryLevel>(e =>
        {
            e.ToTable("inventory_levels");
            e.HasKey(l => l.ProductId);
            e.HasOne(l => l.Product)
             .WithOne(p => p.InventoryLevel)
             .HasForeignKey<InventoryLevel>(l => l.ProductId);
        });

        b.Entity<SalesOrderItem>(e =>
        {
            e.ToTable("sales_order_items");
            e.HasOne(i => i.Order).WithMany(o => o.Items).HasForeignKey(i => i.OrderId);
            e.HasOne(i => i.Product).WithMany().HasForeignKey(i => i.ProductId);
        });

        b.Entity<InventoryTransaction>(e =>
        {
            e.ToTable("inventory_transactions");
            e.HasOne(t => t.Product).WithMany().HasForeignKey(t => t.ProductId);
        });

        // Column names in the SQL scripts are snake_case (quantity_on_hand);
        // C# properties are PascalCase (QuantityOnHand). Map them here.
        foreach (var entity in b.Model.GetEntityTypes())
            foreach (var property in entity.GetProperties())
                property.SetColumnName(ToSnakeCase(property.Name));
    }

    private static string ToSnakeCase(string name) =>
        Regex.Replace(name, "(?<=[a-z0-9])([A-Z])", "_$1").ToLowerInvariant();
}
