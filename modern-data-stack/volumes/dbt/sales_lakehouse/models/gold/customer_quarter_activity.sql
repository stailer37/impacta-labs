-- Base da recompra: uma linha por cliente ativo em cada fechamento de trimestre.
-- Cliente ativo no trimestre = pelo menos 1 pedido não cancelado nos 90 dias até o fechamento.
with sales_orders as (
    -- Um pedido conta uma vez, não um item.
    select distinct order_key, customer_id, order_date
    from {{ ref('fct_sales') }}
    where customer_id is not null and not is_canceled
),

periods as (
    select date_day as period_end, year_quarter
    from {{ ref('dim_date') }}
    where is_quarter_end
      and date_day >= date '2025-03-31'
      and date_day <= (
          select date_add('day', -1, date_add('quarter', 1, date_trunc('quarter', max(order_date))))
          from sales_orders
      )
),

activity as (
    select p.period_end, p.year_quarter, o.customer_id, count(*) as orders_90d
    from periods p
    join sales_orders o
      on o.order_date between date_add('day', -89, p.period_end) and p.period_end
    group by 1, 2, 3
),

late_deliveries as (
    select p.period_end, s.customer_id, bool_or(s.is_late) as had_late_delivery
    from periods p
    join {{ ref('fct_shipments') }} s
      on s.delivered_date between date_add('day', -89, p.period_end) and p.period_end
    group by 1, 2
)

select
    a.period_end,
    a.year_quarter,
    a.period_end <= (select max(order_date) from sales_orders) as is_complete,
    a.customer_id,
    c.region,
    c.loyalty_tier,
    a.orders_90d,
    a.orders_90d >= 2 as repurchased,
    coalesce(l.had_late_delivery, false) as had_late_delivery
from activity a
left join late_deliveries l
  on l.period_end = a.period_end and l.customer_id = a.customer_id
-- Região e loyalty_tier da versão do cliente válida no fechamento do trimestre (SCD tipo 2).
join {{ ref('dim_customer') }} c
  on c.customer_id = a.customer_id
 and cast(a.period_end as timestamp(6) with time zone) >= c.valid_from
 and cast(a.period_end as timestamp(6) with time zone) < c.valid_to
