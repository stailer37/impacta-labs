-- Synthetic data for the retail case followed in class: "why did repurchase drop this quarter?"
--
-- The story is built into the data, so the lab finds the same answer as the slides:
--   * From 2026-05-01 on, the carrier that serves Nordeste and Norte starts delivering late
--     (about 45% of orders, versus 8% elsewhere).
--   * A customer whose last delivery was late is far more likely to stop buying.
--   * So the 90-day repurchase of 2026-Q3 drops, and the drop concentrates in those two regions.
--
-- Period: 2025-01-01 to 2026-09-30. ~5,000 customers, ~25,000 online orders.
-- The seed is deterministic (setseed + no parallel plans): every student gets the same numbers.

SELECT setseed(0.42);
SET max_parallel_workers_per_gather = 0;

-- Regions, cities and the carrier that serves each region.
CREATE TEMP TABLE geo (city, state, region, carrier, promised_days, weight) AS VALUES
    ('São Paulo',      'SP', 'Sudeste',      'Via Expressa', 4, 20),
    ('Rio de Janeiro', 'RJ', 'Sudeste',      'Via Expressa', 4, 10),
    ('Belo Horizonte', 'MG', 'Sudeste',      'Via Expressa', 5, 7),
    ('Curitiba',       'PR', 'Sul',          'Sul Cargas',   5, 8),
    ('Porto Alegre',   'RS', 'Sul',          'Sul Cargas',   5, 7),
    ('Salvador',       'BA', 'Nordeste',     'Rota Norte',   7, 12),
    ('Recife',         'PE', 'Nordeste',     'Rota Norte',   7, 10),
    ('Fortaleza',      'CE', 'Nordeste',     'Rota Norte',   7, 9),
    ('Brasília',       'DF', 'Centro-Oeste', 'Via Expressa', 6, 6),
    ('Manaus',         'AM', 'Norte',        'Rota Norte',   9, 5),
    ('Belém',          'PA', 'Norte',        'Rota Norte',   9, 4);

-- Cumulative weights, used to draw a city proportionally to its weight.
CREATE TEMP TABLE geo_pick AS
SELECT *, sum(weight) OVER (ORDER BY city) - weight AS lo, sum(weight) OVER (ORDER BY city) AS hi,
       sum(weight) OVER () AS total
FROM geo;

INSERT INTO stores (store_id, store_name, city, state, region, opened_at) VALUES
    ('STORE-01', 'Loja Paulista',     'São Paulo',      'SP', 'Sudeste',  '2019-03-10'),
    ('STORE-02', 'Loja Copacabana',   'Rio de Janeiro', 'RJ', 'Sudeste',  '2019-08-22'),
    ('STORE-03', 'Loja Savassi',      'Belo Horizonte', 'MG', 'Sudeste',  '2020-05-04'),
    ('STORE-04', 'Loja Batel',        'Curitiba',       'PR', 'Sul',      '2021-02-15'),
    ('STORE-05', 'Loja Barra',        'Salvador',       'BA', 'Nordeste', '2021-10-01'),
    ('STORE-06', 'Loja Boa Viagem',   'Recife',         'PE', 'Nordeste', '2022-06-18');

-- Three people per store: one manager and two cashiers.
INSERT INTO employees (first_name, last_name, role, store_id, hire_date, updated_at)
SELECT
    (ARRAY['Ana', 'Bruno', 'Carla', 'Diego', 'Elisa', 'Felipe', 'Gabriela', 'Henrique', 'Isabela',
           'João', 'Karina', 'Leonardo', 'Mariana', 'Nicolas', 'Olívia', 'Paulo', 'Rafael', 'Sofia'])[(s.n - 1) * 3 + r.k],
    (ARRAY['Silva', 'Souza', 'Costa', 'Pereira', 'Lima', 'Carvalho', 'Ferreira', 'Rodrigues', 'Almeida',
           'Nascimento', 'Araújo', 'Ribeiro', 'Martins', 'Barbosa', 'Rocha', 'Dias', 'Monteiro', 'Cardoso'])[(s.n - 1) * 3 + r.k],
    CASE WHEN r.k = 1 THEN 'Store Manager' ELSE 'Cashier' END,
    s.store_id,
    s.opened_at + (r.k * 30),
    '2025-01-01'::timestamptz
FROM (SELECT store_id, opened_at, row_number() OVER (ORDER BY store_id) AS n FROM stores) s
CROSS JOIN generate_series(1, 3) AS r(k);

-- Products: 10 per category, 6 categories; a few are inactive (out of the catalog).
INSERT INTO products (sku, product_name, category, unit_price, active, updated_at)
SELECT
    'SKU-' || lpad(row_number() OVER (ORDER BY base.category, base.name)::text, 4, '0'),
    base.name,
    base.category,
    round((random() * 290 + 10)::numeric, 2),
    random() > 0.05,
    '2025-01-01'::timestamptz
FROM (
    SELECT unnest(ARRAY['Headphones', 'Monitor', 'Keyboard', 'Mouse', 'Webcam', 'Tablet', 'Speaker', 'Charger', 'Router', 'SSD Drive']) AS name, 'Electronics' AS category
    UNION ALL
    SELECT unnest(ARRAY['Sofa Cushion', 'Desk Lamp', 'Bookshelf', 'Rug', 'Wall Clock', 'Curtain', 'Mirror', 'Vase', 'Bed Sheet Set', 'Towel Set']), 'Home'
    UNION ALL
    SELECT unnest(ARRAY['T-Shirt', 'Hoodie', 'Jacket', 'Cap', 'Socks Pack', 'Jeans', 'Sneakers', 'Backpack', 'Scarf', 'Dress']), 'Apparel'
    UNION ALL
    SELECT unnest(ARRAY['Shampoo', 'Conditioner', 'Face Cream', 'Sunscreen', 'Perfume', 'Body Lotion', 'Lipstick', 'Hair Oil', 'Soap Kit', 'Deodorant']), 'Beauty'
    UNION ALL
    SELECT unnest(ARRAY['Coffee Beans', 'Tea Box', 'Snack Pack', 'Olive Oil', 'Granola', 'Chocolate Box', 'Spice Set', 'Honey Jar', 'Pasta Kit', 'Wine Bottle']), 'Grocery'
    UNION ALL
    SELECT unnest(ARRAY['Building Blocks', 'Puzzle', 'Board Game', 'Action Figure', 'Remote Car', 'Plush Bear', 'Drone Mini', 'Card Game', 'Art Kit', 'Yo-Yo']), 'Toys'
) base;

-- Customers: signed up between 2024-10 and 2026-08, more of them over time (the base keeps growing).
INSERT INTO customers (customer_code, customer_name, email, loyalty_tier, city, state, region, created_at, updated_at)
SELECT
    'C-' || (1000 + c.n),
    c.first_name || ' ' || c.last_name,
    lower(translate(c.first_name || '.' || c.last_name, 'áãâéêíóôõúçÁÉÍÓÚ', 'aaaeeioooucAEIOU')) || c.n || '@example.com',
    CASE WHEN c.r_tier < 0.60 THEN 'Classic' WHEN c.r_tier < 0.90 THEN 'Plus' ELSE 'Premium' END,
    g.city, g.state, g.region,
    c.created_at,
    c.created_at
FROM (
    SELECT
        n,
        (ARRAY['Ana', 'Bruno', 'Carla', 'Diego', 'Elisa', 'Felipe', 'Gabriela', 'Henrique', 'Isabela', 'João',
               'Karina', 'Leonardo', 'Mariana', 'Nicolas', 'Olívia', 'Paulo', 'Quênia', 'Rafael', 'Sofia', 'Tiago',
               'Úrsula', 'Vinícius', 'Wesley', 'Yara', 'Zeca', 'Beatriz', 'Caio', 'Lívia', 'Marcos', 'Renata'])[(floor(random() * 30) + 1)::int] AS first_name,
        (ARRAY['Silva', 'Souza', 'Costa', 'Pereira', 'Lima', 'Carvalho', 'Ferreira', 'Rodrigues', 'Almeida',
               'Nascimento', 'Araújo', 'Ribeiro', 'Martins', 'Barbosa', 'Rocha', 'Dias', 'Monteiro', 'Cardoso',
               'Teixeira', 'Moreira'])[(floor(random() * 20) + 1)::int] AS last_name,
        random() AS r_tier,
        random() AS r_geo,
        -- Sign-ups spread evenly over the window, so the repurchase rate is stable until the incident.
        timestamptz '2024-10-01' + random() * (timestamptz '2026-08-31' - timestamptz '2024-10-01') AS created_at
    FROM generate_series(1, 5000) AS n
) c
JOIN geo_pick g ON c.r_geo * g.total >= g.lo AND c.r_geo * g.total < g.hi;

-- Online orders, one customer journey at a time. Each order either leads to the next one, after a gap
-- of 15 to 85 days, or is the last one: the customer stops buying. The chance of stopping is what tells
-- the story: 12% after a good experience, 70% after a late delivery.
CREATE TEMP TABLE journey AS
WITH RECURSIVE j AS (
    SELECT
        c.customer_id, c.region, 1 AS n,
        c.created_at + random() * interval '20 days' AS order_date,
        random() < 0.04 AS canceled,
        random() AS r_late
    FROM customers c

    UNION ALL

    SELECT
        j.customer_id, j.region, j.n + 1,
        j.order_date + (15 + random() * 70) * interval '1 day',
        random() < 0.04,
        random()
    FROM j
    WHERE j.n < 40
      AND j.order_date < timestamptz '2026-09-30'
      -- Stop or continue, based on how this order went (canceled orders are neutral).
      AND random() > CASE
            WHEN NOT j.canceled AND j.r_late < CASE
                WHEN j.region IN ('Nordeste', 'Norte') AND j.order_date >= timestamptz '2026-05-01' THEN 0.45
                ELSE 0.08 END
            THEN 0.70
            ELSE 0.12 END
)
SELECT
    j.*,
    NOT j.canceled AND j.r_late < CASE
        WHEN j.region IN ('Nordeste', 'Norte') AND j.order_date >= timestamptz '2026-05-01' THEN 0.45
        ELSE 0.08 END AS late
FROM j
WHERE j.order_date < timestamptz '2026-09-30';

-- Shipping times per order: shipped the next day; on time arrives 0 to 2 days before the promise,
-- late arrives 2 to 9 days after it.
CREATE TEMP TABLE journey_shipping AS
SELECT
    jr.*,
    (random() < 0.6) AS app,
    jr.order_date + (12 + random() * 24) * interval '1 hour' AS shipped_at,
    (jr.order_date + g.promised_days * interval '1 day')::date AS promised_date,
    g.carrier,
    random() AS r_delivery
FROM journey jr
JOIN customers c USING (customer_id)
JOIN geo g ON g.city = c.city
ORDER BY jr.order_date, jr.customer_id;

ALTER TABLE journey_shipping ADD COLUMN delivered_at timestamptz;
UPDATE journey_shipping SET delivered_at = CASE
    WHEN canceled THEN NULL
    WHEN late THEN promised_date + (2 + floor(r_delivery * 8)) * interval '1 day' + interval '15 hours'
    ELSE promised_date - floor(r_delivery * 3) * interval '1 day' + interval '15 hours' END;
-- Packages not delivered by the data cut-off are still in transit.
UPDATE journey_shipping SET delivered_at = NULL WHERE delivered_at > timestamptz '2026-09-30';

-- order_id follows the order date, like in a real system.
CREATE TEMP TABLE journey_ids AS
SELECT row_number() OVER (ORDER BY order_date, customer_id) AS order_id, js.* FROM journey_shipping js;

INSERT INTO orders (order_id, customer_id, channel, order_date, status, created_at, updated_at)
SELECT
    order_id, customer_id,
    CASE WHEN app THEN 'app' ELSE 'web' END,
    order_date,
    CASE WHEN canceled THEN 'canceled' WHEN delivered_at IS NULL THEN 'shipped' ELSE 'delivered' END,
    order_date,
    CASE WHEN canceled THEN order_date + interval '2 hours' ELSE coalesce(delivered_at, shipped_at) END
FROM journey_ids;
SELECT setval('orders_order_id_seq', (SELECT max(order_id) FROM orders));

INSERT INTO shipments (order_id, carrier, shipped_at, promised_date, delivered_at, updated_at)
SELECT order_id, carrier, shipped_at, promised_date, delivered_at, coalesce(delivered_at, shipped_at)
FROM journey_ids
WHERE NOT canceled
ORDER BY order_id;

-- Items: 1 to 4 distinct active products per order. The number of items is drawn in the outer query
-- and passed to the LATERAL's LIMIT; a random() only inside the LIMIT would be evaluated once for all orders.
INSERT INTO order_items (order_id, line_number, product_id, quantity, unit_price, discount)
SELECT
    o.order_id,
    row_number() OVER (PARTITION BY o.order_id ORDER BY p.product_id),
    p.product_id,
    (floor(random() * 3) + 1)::int,
    p.unit_price,
    (ARRAY[0, 0, 0, 0.05, 0.1, 0.15])[(floor(random() * 6) + 1)::int]::numeric(4, 3)
FROM (SELECT order_id, (floor(random() * 4) + 1)::int AS n_items FROM orders) o
CROSS JOIN LATERAL (
    SELECT product_id, unit_price
    FROM products
    WHERE active AND o.n_items > 0
    ORDER BY random()
    LIMIT o.n_items
) p;

-- Customers who keep buying move up a tier; the CRM overwrites the row and bumps updated_at.
UPDATE customers c SET
    loyalty_tier = CASE WHEN s.orders >= 12 THEN 'Premium' WHEN s.orders >= 6 AND c.loyalty_tier = 'Classic' THEN 'Plus' ELSE c.loyalty_tier END,
    updated_at = s.last_order
FROM (SELECT customer_id, count(*) AS orders, max(order_date) AS last_order FROM orders GROUP BY customer_id) s
WHERE s.customer_id = c.customer_id
  AND (s.orders >= 12 AND c.loyalty_tier <> 'Premium' OR s.orders >= 6 AND c.loyalty_tier = 'Classic');

ANALYZE;
