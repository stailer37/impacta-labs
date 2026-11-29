-- Uma entrega está atrasada quando chega depois da data prometida ao cliente.
-- Pacotes ainda em trânsito (delivered_at nulo) não contam como atrasados nem como no prazo.
select
    shipment_id,
    order_id,
    carrier,
    shipped_at,
    promised_date,
    delivered_at,
    cast(delivered_at as date) as delivered_date,
    delivered_at is not null as is_delivered,
    delivered_at is not null and cast(delivered_at as date) > promised_date as is_late,
    case
        when delivered_at is not null
        then greatest(date_diff('day', promised_date, cast(delivered_at as date)), 0)
    end as delay_days
from ({{ latest_version(source('bronze_sales_db', 'shipments'), ['shipment_id']) }})
