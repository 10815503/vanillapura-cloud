-- ============================================================
-- VanillaPura BI and Inventory Management System
-- 01_schema.sql  -  creates the tables (Azure Database for PostgreSQL)
--
-- Run by scripts/db-setup.sh the first time the database is set up.
-- WARNING: it drops and recreates every table (all data is lost).
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- bcrypt password hashing for seed users

DROP TABLE IF EXISTS data_protection_keys, sync_runs, inventory_transactions, sales_order_items,
                     sales_orders, inventory_levels, products, app_users CASCADE;

-- Users and roles (FR-01, NFR Security) ------------------------
CREATE TABLE app_users (
    id             SERIAL PRIMARY KEY,
    email          VARCHAR(255) NOT NULL UNIQUE,
    display_name   VARCHAR(100) NOT NULL,
    password_hash  VARCHAR(255) NOT NULL,          -- bcrypt hash, never plain text
    role           VARCHAR(20)  NOT NULL
                   CHECK (role IN ('InventoryStaff', 'Leadership')),
    is_active      BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Product catalog --------------------------------------------
CREATE TABLE products (
    id                 SERIAL PRIMARY KEY,
    sku                VARCHAR(40)   NOT NULL UNIQUE,
    name               VARCHAR(150)  NOT NULL,
    category           VARCHAR(50)   NOT NULL,
    unit_price         NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0),
    unit_cost          NUMERIC(10,2) NOT NULL CHECK (unit_cost >= 0),
    reorder_threshold  INT           NOT NULL DEFAULT 20 CHECK (reorder_threshold >= 0),
    is_active          BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ   NOT NULL DEFAULT now()
);

-- Current stock, one row per product (FR-02, FR-03) -----------
CREATE TABLE inventory_levels (
    product_id         INT PRIMARY KEY REFERENCES products(id) ON DELETE CASCADE,
    quantity_on_hand   INT         NOT NULL CHECK (quantity_on_hand >= 0),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Sales orders from the simulated store (FR-04, FR-05 revised) -
CREATE TABLE sales_orders (
    id             SERIAL PRIMARY KEY,
    order_number   VARCHAR(20)   NOT NULL UNIQUE,
    order_date     TIMESTAMPTZ   NOT NULL,
    channel        VARCHAR(20)   NOT NULL CHECK (channel IN ('Online', 'Wholesale')),
    status         VARCHAR(20)   NOT NULL DEFAULT 'Fulfilled'
                   CHECK (status IN ('Pending', 'Fulfilled', 'Cancelled')),
    total_amount   NUMERIC(12,2) NOT NULL DEFAULT 0
);

CREATE TABLE sales_order_items (
    id           SERIAL PRIMARY KEY,
    order_id     INT           NOT NULL REFERENCES sales_orders(id) ON DELETE CASCADE,
    product_id   INT           NOT NULL REFERENCES products(id),
    quantity     INT           NOT NULL CHECK (quantity > 0),
    unit_price   NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0)
);

-- Every stock change is logged (audit trail, reconciliation) --
CREATE TABLE inventory_transactions (
    id                BIGSERIAL PRIMARY KEY,
    product_id        INT          NOT NULL REFERENCES products(id),
    change_qty        INT          NOT NULL,          -- negative = stock out
    transaction_type  VARCHAR(20)  NOT NULL
                      CHECK (transaction_type IN ('Opening', 'Sale', 'Restock', 'Adjustment')),
    reference         VARCHAR(100),                   -- order number, PO, or reason
    user_id           INT          REFERENCES app_users(id),  -- who made a manual adjustment
    created_at        TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- Log of each scheduled sync with the simulated store (NFR Maintainability/Reliability)
CREATE TABLE sync_runs (
    id               SERIAL PRIMARY KEY,
    started_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at      TIMESTAMPTZ,
    status           VARCHAR(20) NOT NULL CHECK (status IN ('Running', 'Succeeded', 'Failed')),
    orders_imported  INT         NOT NULL DEFAULT 0,
    notes            TEXT
);

-- Login-cookie signing keys shared by every app instance (ASP.NET Core Data Protection)
CREATE TABLE data_protection_keys (
    id             SERIAL PRIMARY KEY,
    friendly_name  TEXT,
    xml            TEXT
);

-- Indexes for the dashboard queries (NFR Performance) --------
CREATE INDEX ix_sales_orders_order_date      ON sales_orders (order_date);
CREATE INDEX ix_sales_order_items_order_id   ON sales_order_items (order_id);
CREATE INDEX ix_sales_order_items_product_id ON sales_order_items (product_id);
CREATE INDEX ix_inv_tx_product_created       ON inventory_transactions (product_id, created_at);
