-- T-DB-01: the simulated store loaded correctly and the ledger balances
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM products;
  IF n <> 24 THEN RAISE EXCEPTION 'FAIL: expected 24 products, found %', n; END IF;

  SELECT count(*) INTO n FROM sales_orders;
  IF n < 2000 THEN RAISE EXCEPTION 'FAIL: expected about 12 months of orders, found %', n; END IF;

  IF EXISTS (SELECT 1 FROM inventory_levels WHERE quantity_on_hand < 0) THEN
    RAISE EXCEPTION 'FAIL: negative stock found';
  END IF;

  SELECT count(*) INTO n FROM (
    SELECT p.sku FROM products p
    JOIN inventory_levels il      ON il.product_id = p.id
    JOIN inventory_transactions t ON t.product_id = p.id
    GROUP BY p.sku, il.quantity_on_hand
    HAVING il.quantity_on_hand <> sum(t.change_qty)) x;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL: % products do not match their ledger', n; END IF;

  SELECT count(*) INTO n FROM products p JOIN inventory_levels il ON il.product_id = p.id
  WHERE il.quantity_on_hand < p.reorder_threshold;
  IF n <> 4 THEN RAISE EXCEPTION 'FAIL: expected 4 low-stock products, found %', n; END IF;

  RAISE NOTICE 'PASS T-DB-01: 24 products, % orders, ledger balances, 4 low-stock alerts',
    (SELECT count(*) FROM sales_orders);
END $$;
