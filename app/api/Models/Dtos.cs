namespace VanillaPura.Api.Models;

// Shapes returned to (or accepted from) the React front end.

public record LoginRequest(string Email, string Password);

public record UserDto(int Id, string Email, string DisplayName, string Role);

public record InventoryItemDto(
    int ProductId, string Sku, string Name, string Category,
    int QuantityOnHand, int ReorderThreshold, bool IsLowStock, DateTime UpdatedAt);

public record AdjustInventoryRequest(int NewQuantity, string Reason);

public record AdjustmentDto(
    long Id, string Sku, string ProductName, int ChangeQty, string? Reason,
    string? AdjustedBy, DateTime CreatedAt);

public record LowStockDto(
    string Sku, string Name, int QuantityOnHand, int ReorderThreshold, int UnitsShort);

public record SalesTrendPointDto(string Month, int Orders, decimal Revenue);

public record TopProductDto(string Name, int UnitsSold, decimal Revenue);

public record KpiDto(decimal TotalSales, int UnitsSold, int LowStockItems, decimal InventoryValueAtCost);

public record SyncRunDto(
    int Id, DateTime StartedAt, DateTime? FinishedAt, string Status, int OrdersImported, string? Notes);
