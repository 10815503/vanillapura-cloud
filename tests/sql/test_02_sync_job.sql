-- T-DB-02: the sync job imports orders, never oversells, and keeps the ledger balanced
DO $$
DECLARE run_id int; r sync_runs%ROWTYPE; n int;
BEGIN
  run_id := simulate_store_sync();
  SELECT * INTO r FROM sync_runs WHERE id = run_id;
  IF r.status <> 'Succeeded' THEN
    RAISE EXCEPTION 'FAIL: sync run % ended as % (%)', run_id, r.status, r.notes;
  END IF;

  IF EXISTS (SELECT 1 FROM inventory_levels WHERE quantity_on_hand < 0) THEN
    RAISE EXCEPTION 'FAIL: sync oversold stock';
  END IF;

  SELECT count(*) INTO n FROM (
    SELECT p.sku FROM products p
    JOIN inventory_levels il      ON il.product_id = p.id
    JOIN inventory_transactions t ON t.product_id = p.id
    GROUP BY p.sku, il.quantity_on_hand
    HAVING il.quantity_on_hand <> sum(t.change_qty)) x;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL: ledger out of balance after sync'; END IF;

  -- A second run right away should find nothing new to import
  run_id := simulate_store_sync();
  SELECT * INTO r FROM sync_runs WHERE id = run_id;
  IF r.status <> 'Succeeded' OR r.orders_imported <> 0 THEN
    RAISE EXCEPTION 'FAIL: immediate second sync imported % orders (expected 0)', r.orders_imported;
  END IF;

  RAISE NOTICE 'PASS T-DB-02: sync succeeded, no overselling, ledger balanced, no duplicate import';
END $$;
