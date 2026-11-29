-- O insight do caso: quem recebeu um pedido atrasado volta a comprar menos?
-- Coorte: clientes que receberam pelo menos uma entrega no trimestre. A experiência é "late" se
-- alguma dessas entregas chegou depois da data prometida. O retorno é ter feito um novo pedido
-- (não cancelado) no trimestre seguinte.
with deliveries as (
    select
        s.customer_id,
        s.region,
        d.year_quarter,
        date_trunc('quarter', s.delivered_date) as quarter_start,
        bool_or(s.is_late) as had_late_delivery
    from {{ ref('fct_shipments') }} s
    join {{ ref('dim_date') }} d on d.date_day = s.delivered_date
    where s.is_delivered
    group by 1, 2, 3, 4
),

orders as (
    select distinct customer_id, date_trunc('quarter', order_date) as quarter_start
    from {{ ref('fct_sales') }}
    where customer_id is not null and not is_canceled
),

last_day as (
    select max(order_date) as max_order_date from {{ ref('fct_sales') }}
)

select
    d.year_quarter as delivery_quarter,
    -- O retorno só pode ser medido quando o trimestre seguinte já fechou.
    date_add('day', -1, date_add('quarter', 2, d.quarter_start)) <= (select max_order_date from last_day) as is_complete,
    d.region,
    case when d.had_late_delivery then 'late' else 'on_time' end as delivery_experience,
    count(*) as customers_delivered,
    count(o.customer_id) as returned_next_quarter,
    round(cast(count(o.customer_id) as double) / count(*), 4) as return_rate
from deliveries d
left join orders o
  on o.customer_id = d.customer_id
 and o.quarter_start = date_add('quarter', 1, d.quarter_start)
group by 1, 2, 3, 4
