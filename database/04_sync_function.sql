-- ============================================================
-- VanillaPura BI and Inventory Management System
-- 04_sync_function.sql  -  the "hourly sync" with the simulated store
--
-- Creates simulate_store_sync(). Each call:
--   1. logs a 'Running' row in sync_runs
--   2. generates the online orders the simulated store would have
--      received since the last order (same seasonal pattern as the seed)
--   3. picks products by how well they sold in the last 90 days
--   4. never sells more than is on hand (a line is skipped if stock is short)
--   5. writes a 'Sale' ledger row and lowers inventory_levels for every line
--   6. marks the run 'Succeeded' (or 'Failed' with the error message)
-- and returns the sync_runs id.
--
-- The API's background job calls this every hour (and once at startup).
-- You can also run it by hand with psql:
--     SELECT simulate_store_sync();
--
-- Installed by scripts/db-setup.sh on every deployment.
-- Safe to re-run: it replaces the function.
-- ============================================================

CREATE OR REPLACE FUNCTION simulate_store_sync(max_catch_up_days INT DEFAULT 14)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_run_id        INT;
    v_since         TIMESTAMPTZ;
    v_now           TIMESTAMPTZ := now();
    v_hours         NUMERIC;
    v_factor        NUMERIC;
    v_n_orders      INT;
    v_next_num      INT;
    v_order_id      INT;
    v_order_ts      TIMESTAMPTZ;
    v_lines         INT;
    v_product_id    INT;
    v_qty           INT;
    v_price         NUMERIC(10,2);
    v_on_hand       INT;
    v_imported      INT := 0;
    v_line_count    INT := 0;
    v_skipped       INT := 0;
    i               INT;
    j               INT;
BEGIN
    INSERT INTO sync_runs (status, started_at) VALUES ('Running', v_now)
    RETURNING id INTO v_run_id;

    BEGIN
        -- Only one sync at a time (the hourly job and a manual run could overlap).
        IF NOT pg_try_advisory_xact_lock(4750) THEN
            RAISE EXCEPTION 'Another sync is already running';
        END IF;

        -- Start from the newest order or the last successful sync, whichever is
        -- later (capped so a long gap does not create months of orders at once).
        SELECT greatest(coalesce((SELECT max(order_date) FROM sales_orders), v_now - interval '1 day'),
                        coalesce((SELECT max(started_at) FROM sync_runs
                                  WHERE status = 'Succeeded'), '-infinity'::timestamptz),
                        v_now - make_interval(days => max_catch_up_days))
        INTO v_since;

        v_hours := greatest(0, extract(epoch FROM (v_now - v_since)) / 3600.0);

        -- Same monthly demand pattern as the seed script (holiday peak).
        v_factor := CASE extract(month FROM v_now)::int
                        WHEN 1 THEN 0.80 WHEN 2 THEN 0.90 WHEN 3 THEN 1.00
                        WHEN 4 THEN 1.20 WHEN 5 THEN 1.05 WHEN 6 THEN 0.80
                        WHEN 7 THEN 0.75 WHEN 8 THEN 0.85 WHEN 9 THEN 1.00
                        WHEN 10 THEN 1.30 WHEN 11 THEN 1.85 ELSE 2.40 END;

        -- About 6 orders a day at a normal time of year.
        v_n_orders := floor(v_hours * 6 * v_factor / 24.0 * (0.7 + random() * 0.6)
                            + random())::int;

        SELECT coalesce(max(substring(order_number FROM 4)::int), 0) + 1
        INTO v_next_num
        FROM sales_orders;

        -- Popularity = units sold in the last 90 days (+1 so new items can sell).
        CREATE TEMP TABLE IF NOT EXISTS sync_weights (product_id INT, lo NUMERIC, hi NUMERIC, total NUMERIC) ON COMMIT DROP;
        TRUNCATE sync_weights;
        INSERT INTO sync_weights
        SELECT id, sum(w) OVER (ORDER BY id) - w, sum(w) OVER (ORDER BY id), sum(w) OVER ()
        FROM (
            SELECT p.id, 1 + coalesce(sum(i.quantity) FILTER (WHERE o.id IS NOT NULL), 0) AS w
            FROM products p
            LEFT JOIN sales_order_items i ON i.product_id = p.id
            LEFT JOIN sales_orders o ON o.id = i.order_id
                                    AND o.order_date >= v_since - interval '90 days'
            WHERE p.is_active
            GROUP BY p.id
        ) x;

        FOR i IN 1..v_n_orders LOOP
            v_order_ts := v_since + random() * (v_now - v_since);

            INSERT INTO sales_orders (order_number, order_date, channel, status)
            VALUES ('VP-' || lpad(v_next_num::text, 6, '0'), v_order_ts, 'Online', 'Fulfilled')
            RETURNING id INTO v_order_id;

            v_lines := 1 + (random() < 0.35)::int + (random() < 0.12)::int;

            FOR j IN 1..v_lines LOOP
                SELECT w.product_id INTO v_product_id
                FROM sync_weights w, (SELECT random() AS r) rr
                WHERE rr.r * w.total >= w.lo AND rr.r * w.total < w.hi
                LIMIT 1;

                v_qty := 1 + (random() < 0.25)::int;

                SELECT il.quantity_on_hand, p.unit_price INTO v_on_hand, v_price
                FROM inventory_levels il JOIN products p ON p.id = il.product_id
                WHERE il.product_id = v_product_id
                FOR UPDATE OF il;

                IF EXISTS (SELECT 1 FROM sales_order_items
                           WHERE order_id = v_order_id AND product_id = v_product_id) THEN
                    CONTINUE;                                  -- already on this order
                END IF;

                IF v_on_hand IS NULL OR v_on_hand < v_qty THEN
                    v_skipped := v_skipped + 1;                -- not enough stock to sell
                    CONTINUE;
                END IF;

                INSERT INTO sales_order_items (order_id, product_id, quantity, unit_price)
                VALUES (v_order_id, v_product_id, v_qty, v_price);

                UPDATE inventory_levels
                SET quantity_on_hand = quantity_on_hand - v_qty, updated_at = v_now
                WHERE product_id = v_product_id;

                INSERT INTO inventory_transactions (product_id, change_qty, transaction_type, reference, created_at)
                VALUES (v_product_id, -v_qty, 'Sale', 'VP-' || lpad(v_next_num::text, 6, '0'), v_order_ts);

                v_line_count := v_line_count + 1;
            END LOOP;

            IF EXISTS (SELECT 1 FROM sales_order_items WHERE order_id = v_order_id) THEN
                UPDATE sales_orders
                SET total_amount = (SELECT sum(quantity * unit_price) FROM sales_order_items WHERE order_id = v_order_id)
                WHERE id = v_order_id;
                v_imported := v_imported + 1;
                v_next_num := v_next_num + 1;
            ELSE
                DELETE FROM sales_orders WHERE id = v_order_id;   -- every item was out of stock
            END IF;
        END LOOP;

        UPDATE sync_runs
        SET status = 'Succeeded', finished_at = clock_timestamp(), orders_imported = v_imported,
            notes = format('%s order lines imported since %s; %s lines skipped (not enough stock)',
                           v_line_count, to_char(v_since AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI "UTC"'), v_skipped)
        WHERE id = v_run_id;

    EXCEPTION WHEN OTHERS THEN
        -- Everything inside this block is rolled back; the run is kept and marked Failed.
        UPDATE sync_runs
        SET status = 'Failed', finished_at = clock_timestamp(), orders_imported = 0,
            notes = left(SQLERRM, 500)
        WHERE id = v_run_id;
    END;

    RETURN v_run_id;
END;
$$;

-- Check it worked: run one sync and look at the log
-- SELECT simulate_store_sync();
-- SELECT * FROM sync_runs ORDER BY id DESC;
