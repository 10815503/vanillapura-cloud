-- T-DB-03: the app's database role can do its job and nothing more
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'vanillapura_app'
             AND (rolsuper OR rolcreaterole OR rolcreatedb)) THEN
    RAISE EXCEPTION 'FAIL: vanillapura_app has admin rights';
  END IF;
END $$;

SET ROLE vanillapura_app;

DO $$
DECLARE run_id int; s text;
BEGIN
  -- Allowed: what the app actually does
  PERFORM count(*) FROM products;
  UPDATE inventory_levels SET quantity_on_hand = quantity_on_hand + 1 WHERE product_id = 1;
  INSERT INTO inventory_transactions (product_id, change_qty, transaction_type, reference)
  VALUES (1, 1, 'Adjustment', 'Least-privilege test');
  run_id := simulate_store_sync();
  SELECT status INTO s FROM sync_runs WHERE id = run_id;
  IF s <> 'Succeeded' THEN RAISE EXCEPTION 'FAIL: sync failed when run as the app role'; END IF;

  -- Not allowed: each of these must be refused
  BEGIN DROP TABLE products;
    RAISE EXCEPTION 'FAIL: app role could drop a table';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  BEGIN DELETE FROM app_users;
    RAISE EXCEPTION 'FAIL: app role could delete users';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  BEGIN DELETE FROM inventory_transactions;
    RAISE EXCEPTION 'FAIL: app role could delete stock history';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  BEGIN UPDATE products SET unit_price = 0;
    RAISE EXCEPTION 'FAIL: app role could change prices';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  BEGIN CREATE TABLE should_not_exist (id int);
    RAISE EXCEPTION 'FAIL: app role could create tables';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  RAISE NOTICE 'PASS T-DB-03: app role can read, adjust stock and sync; cannot drop, delete users/history, change prices or create tables';
END $$;

RESET ROLE;
