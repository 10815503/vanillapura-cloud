-- ============================================================
-- VanillaPura BI and Inventory Management System
-- 03_verify_queries.sql  -  checks the data and previews the dashboard
--
-- Run each query separately with psql or the Azure portal query editor
-- and screenshot the results for the implementation evidence.
-- These are the same queries the API's dashboard endpoints use.
-- ============================================================

-- Q1. Row counts in every table
SELECT 'app_users' AS table_name, count(*) FROM app_users
UNION ALL SELECT 'products',               count(*) FROM products
UNION ALL SELECT 'inventory_levels',       count(*) FROM inventory_levels
UNION ALL SELECT 'sales_orders',           count(*) FROM sales_orders
UNION ALL SELECT 'sales_order_items',      count(*) FROM sales_order_items
UNION ALL SELECT 'inventory_transactions', count(*) FROM inventory_transactions;

-- Q2. Low-stock alerts (FR-03): products below their reorder threshold
SELECT p.sku, p.name, il.quantity_on_hand, p.reorder_threshold,
       p.reorder_threshold - il.quantity_on_hand AS units_short
FROM products p
JOIN inventory_levels il ON il.product_id = p.id
WHERE il.quantity_on_hand < p.reorder_threshold
ORDER BY units_short DESC;

-- Q3. Monthly sales trend (FR-04): should peak in Nov/Dec
SELECT to_char(date_trunc('month', order_date), 'YYYY-MM') AS month,
       count(*)                AS orders,
       sum(total_amount)       AS revenue
FROM sales_orders
WHERE status <> 'Cancelled'
GROUP BY 1
ORDER BY 1;

-- Q4. Top 10 products by revenue over the last 12 months
SELECT p.name, sum(i.quantity) AS units_sold,
       sum(i.quantity * i.unit_price) AS revenue
FROM sales_order_items i
JOIN products p ON p.id = i.product_id
GROUP BY p.name
ORDER BY revenue DESC
LIMIT 10;

-- Q5. Dashboard KPI cards
SELECT (SELECT sum(total_amount) FROM sales_orders)                         AS total_sales,
       (SELECT sum(quantity) FROM sales_order_items)                        AS units_sold,
       (SELECT count(*) FROM products p JOIN inventory_levels il ON il.product_id = p.id
         WHERE il.quantity_on_hand < p.reorder_threshold)                   AS low_stock_items,
       (SELECT sum(il.quantity_on_hand * p.unit_cost)
          FROM inventory_levels il JOIN products p ON p.id = il.product_id) AS inventory_value_at_cost;

-- Q6. Reconciliation check (NFR Reliability): the ledger must add up to
--     the stock on hand for every product. Expected result: 0 rows.
SELECT p.sku, il.quantity_on_hand, sum(t.change_qty) AS ledger_total
FROM products p
JOIN inventory_levels il       ON il.product_id = p.id
JOIN inventory_transactions t  ON t.product_id = p.id
GROUP BY p.sku, il.quantity_on_hand
HAVING il.quantity_on_hand <> sum(t.change_qty);

-- Q7. Passwords are stored as bcrypt hashes, never plain text (NFR Security)
SELECT email, role, left(password_hash, 7) || '...' AS hash_prefix FROM app_users;

-- Q8. Performance baseline (NFR Performance): run the trend query with timing
EXPLAIN ANALYZE
SELECT date_trunc('month', order_date), sum(total_amount)
FROM sales_orders
WHERE order_date >= now() - interval '12 months'
GROUP BY 1;
