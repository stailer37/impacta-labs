-- Fato de entregas. Grão: uma entrega de pedido online.
select
    sh.shipment_id,
    sh.order_id,
    o.customer_id,
    c.region,
    sh.carrier,
    o.order_date,
    sh.promised_date,
    sh.delivered_date,
    sh.is_delivered,
    sh.is_late,
    sh.delay_days
from {{ ref('stg_shipments') }} sh
join {{ ref('stg_orders') }} o on o.order_id = sh.order_id
join {{ ref('stg_customers') }} c on c.customer_id = o.customer_id
