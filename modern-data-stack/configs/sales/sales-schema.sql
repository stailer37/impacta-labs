-- Source system of an omnichannel retailer: online orders (app and web) with their shipments,
-- plus the store and customer registers shared with the physical stores.
-- Batch source of the lab (Spark JDBC -> bronze). In-store sales do not live here: they arrive
-- as POS events through Kafka, and app clicks arrive the same way.
-- Every mutable table has updated_at, the watermark column used by the incremental load.

CREATE TABLE stores (
    store_id   TEXT PRIMARY KEY,
    store_name TEXT NOT NULL,
    city       TEXT NOT NULL,
    state      TEXT NOT NULL,
    region     TEXT NOT NULL,
    opened_at  DATE NOT NULL
);

CREATE TABLE employees (
    employee_id SERIAL PRIMARY KEY,
    first_name  TEXT NOT NULL,
    last_name   TEXT NOT NULL,
    role        TEXT NOT NULL,
    store_id    TEXT NOT NULL REFERENCES stores (store_id),
    hire_date   DATE NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- loyalty_tier changes over time (Classic -> Plus -> Premium) and the CRM overwrites it:
-- the history only exists in the lakehouse, through the dbt snapshot (SCD type 2).
CREATE TABLE customers (
    customer_id   SERIAL PRIMARY KEY,
    customer_code TEXT NOT NULL UNIQUE,
    customer_name TEXT NOT NULL,
    email         TEXT NOT NULL,
    loyalty_tier  TEXT NOT NULL CHECK (loyalty_tier IN ('Classic', 'Plus', 'Premium')),
    city          TEXT NOT NULL,
    state         TEXT NOT NULL,
    region        TEXT NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL,
    updated_at    TIMESTAMPTZ NOT NULL
);

CREATE TABLE products (
    product_id   SERIAL PRIMARY KEY,
    sku          TEXT NOT NULL UNIQUE,
    product_name TEXT NOT NULL,
    category     TEXT NOT NULL,
    unit_price   NUMERIC(10, 2) NOT NULL,
    active       BOOLEAN NOT NULL DEFAULT true,
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE orders (
    order_id    SERIAL PRIMARY KEY,
    customer_id INTEGER NOT NULL REFERENCES customers (customer_id),
    channel     TEXT NOT NULL CHECK (channel IN ('app', 'web')),
    order_date  TIMESTAMPTZ NOT NULL,
    status      TEXT NOT NULL CHECK (status IN ('shipped', 'delivered', 'canceled')),
    created_at  TIMESTAMPTZ NOT NULL,
    updated_at  TIMESTAMPTZ NOT NULL
);

CREATE TABLE order_items (
    order_id    INTEGER NOT NULL REFERENCES orders (order_id),
    line_number INTEGER NOT NULL,
    product_id  INTEGER NOT NULL REFERENCES products (product_id),
    quantity    INTEGER NOT NULL CHECK (quantity > 0),
    unit_price  NUMERIC(10, 2) NOT NULL,
    discount    NUMERIC(4, 3) NOT NULL DEFAULT 0,
    PRIMARY KEY (order_id, line_number)
);

-- One shipment per non-canceled order. A delivery is late when delivered_at falls after promised_date;
-- delivered_at stays NULL while the package is in transit.
CREATE TABLE shipments (
    shipment_id   SERIAL PRIMARY KEY,
    order_id      INTEGER NOT NULL UNIQUE REFERENCES orders (order_id),
    carrier       TEXT NOT NULL,
    shipped_at    TIMESTAMPTZ NOT NULL,
    promised_date DATE NOT NULL,
    delivered_at  TIMESTAMPTZ,
    updated_at    TIMESTAMPTZ NOT NULL
);

CREATE INDEX customers_updated_at ON customers (updated_at);
CREATE INDEX products_updated_at ON products (updated_at);
CREATE INDEX orders_updated_at ON orders (updated_at);
CREATE INDEX orders_customer ON orders (customer_id, order_date);
CREATE INDEX shipments_updated_at ON shipments (updated_at);
