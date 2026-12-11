namespace VanillaPura.Api.Models;

// Each class maps to one table in Neon (see database/01_schema.sql).
// Column names are converted to snake_case by UseSnakeCaseNamingConvention().

public class AppUser
{
    public int Id { get; set; }
    public string Email { get; set; } = "";
    public string DisplayName { get; set; } = "";
    public string PasswordHash { get; set; } = "";     // bcrypt hash
    public string Role { get; set; } = "";             // "InventoryStaff" or "Leadership"
    public bool IsActive { get; set; }
    public DateTime CreatedAt { get; set; }
}

public class Product
{
    public int Id { get; set; }
    public string Sku { get; set; } = "";
    public string Name { get; set; } = "";
    public string Category { get; set; } = "";
    public decimal UnitPrice { get; set; }
    public decimal UnitCost { get; set; }
    public int ReorderThreshold { get; set; }
    public bool IsActive { get; set; }
    public DateTime CreatedAt { get; set; }

    public InventoryLevel? InventoryLevel { get; set; }
}

public class InventoryLevel
{
    public int ProductId { get; set; }
    public int QuantityOnHand { get; set; }
    public DateTime UpdatedAt { get; set; }

    public Product Product { get; set; } = null!;
}

public class SalesOrder
{
    public int Id { get; set; }
    public string OrderNumber { get; set; } = "";
    public DateTime OrderDate { get; set; }
    public string Channel { get; set; } = "";          // "Online" or "Wholesale"
    public string Status { get; set; } = "";           // "Pending", "Fulfilled", "Cancelled"
    public decimal TotalAmount { get; set; }

    public List<SalesOrderItem> Items { get; set; } = new();
}

public class SalesOrderItem
{
    public int Id { get; set; }
    public int OrderId { get; set; }
    public int ProductId { get; set; }
    public int Quantity { get; set; }
    public decimal UnitPrice { get; set; }

    public SalesOrder Order { get; set; } = null!;
    public Product Product { get; set; } = null!;
}

public class InventoryTransaction
{
    public long Id { get; set; }
    public int ProductId { get; set; }
    public int ChangeQty { get; set; }                 // negative = stock out
    public string TransactionType { get; set; } = "";  // Opening, Sale, Restock, Adjustment
    public string? Reference { get; set; }
    public int? UserId { get; set; }
    public DateTime CreatedAt { get; set; }

    public Product Product { get; set; } = null!;
}

public class SyncRun
{
    public int Id { get; set; }
    public DateTime StartedAt { get; set; }
    public DateTime? FinishedAt { get; set; }
    public string Status { get; set; } = "";
    public int OrdersImported { get; set; }
    public string? Notes { get; set; }
}
