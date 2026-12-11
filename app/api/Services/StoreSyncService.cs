using Microsoft.EntityFrameworkCore;
using VanillaPura.Api.Data;
using VanillaPura.Api.Models;

namespace VanillaPura.Api.Services;

/// <summary>
/// Runs one sync with the simulated store by calling the simulate_store_sync()
/// database function (database/04_sync_function.sql). The function does all the
/// work in one transaction and records the result in the sync_runs table.
/// </summary>
public static class StoreSync
{
    public static async Task<SyncRun?> RunOnceAsync(AppDbContext db, CancellationToken ct = default)
    {
        var runId = await db.Database
            .SqlQuery<int>($"SELECT simulate_store_sync() AS \"Value\"")
            .SingleAsync(ct);

        return await db.SyncRuns.AsNoTracking().SingleOrDefaultAsync(r => r.Id == runId, ct);
    }
}

/// <summary>
/// The hourly sync job (FR-05, revised). Runs once when the API starts, then
/// every Sync:IntervalMinutes (60 by default). Failures are logged and the job
/// keeps running, so one bad run does not stop future syncs.
/// </summary>
public class StoreSyncService(
    IServiceScopeFactory scopeFactory,
    IConfiguration config,
    ILogger<StoreSyncService> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!config.GetValue("Sync:Enabled", true))
        {
            logger.LogInformation("Store sync is turned off (Sync:Enabled = false).");
            return;
        }

        var minutes = Math.Max(1, config.GetValue("Sync:IntervalMinutes", 60));
        logger.LogInformation("Store sync job started. Runs every {Minutes} minutes.", minutes);

        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(minutes));
        do
        {
            await RunAndLogAsync(stoppingToken);
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    private async Task RunAndLogAsync(CancellationToken ct)
    {
        try
        {
            using var scope = scopeFactory.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var run = await StoreSync.RunOnceAsync(db, ct);

            if (run is null)
                logger.LogWarning("Sync finished but no sync_runs row was found.");
            else if (run.Status == "Succeeded")
                logger.LogInformation("Sync run {Id} succeeded: {Orders} orders imported. {Notes}",
                    run.Id, run.OrdersImported, run.Notes);
            else
                logger.LogError("Sync run {Id} {Status}: {Notes}", run.Id, run.Status, run.Notes);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            // app is shutting down
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Sync could not run. Check the database connection and that 04_sync_function.sql was installed.");
        }
    }
}
