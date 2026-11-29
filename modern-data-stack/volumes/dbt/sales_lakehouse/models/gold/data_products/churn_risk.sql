-- Risco de churn por cliente: quem está prestes a parar de comprar, para a campanha de recompra.
-- Quem não compra há mais de 180 dias já é churn (churned): a campanha mira quem ainda dá
-- para reter. Para os demais, uma regra simples e explicável, com quatro sinais e pesos:
--   0.35  sem pedido há mais de 60 dias;
--   0.35  última entrega atrasada;
--   0.15  nenhuma sessão no app nos últimos 30 dias de eventos;
--   0.15  avaliação ruim no app (nota 1 ou 2) nesse período.
with reference as (
    select
        (select max(order_date) from {{ ref('fct_sales') }} where channel in ('app', 'web')) as orders_as_of,
        (select max(event_timestamp) from {{ ref('stg_app_events') }}) as events_as_of
),

last_order as (
    select customer_id, max(order_date) as last_order_date
    from {{ ref('fct_sales') }}
    where customer_id is not null and not is_canceled
    group by 1
),

last_delivery as (
    select customer_id, max_by(is_late, delivered_date) as last_delivery_late
    from {{ ref('fct_shipments') }}
    where is_delivered
    group by 1
),

app_usage as (
    select
        e.customer_id,
        count(distinct e.session_id) as app_sessions_30d,
        min(e.rating) as worst_rating_30d
    from {{ ref('stg_app_events') }} e
    cross join reference r
    where e.event_timestamp >= r.events_as_of - interval '30' day
    group by 1
),

signals as (
    select
        c.customer_id,
        c.customer_code,
        c.region,
        c.loyalty_tier,
        lo.last_order_date,
        date_diff('day', lo.last_order_date, r.orders_as_of) as days_since_last_order,
        coalesce(ld.last_delivery_late, false) as last_delivery_late,
        coalesce(u.app_sessions_30d, 0) as app_sessions_30d,
        u.worst_rating_30d
    from {{ ref('stg_customers') }} c
    cross join reference r
    left join last_order lo on lo.customer_id = c.customer_id
    left join last_delivery ld on ld.customer_id = c.customer_id
    left join app_usage u on u.customer_id = c.customer_id
),

scored as (
    select
        *,
        0.35 * if(days_since_last_order > 60, 1, 0)
      + 0.35 * if(last_delivery_late, 1, 0)
      + 0.15 * if(app_sessions_30d = 0, 1, 0)
      + 0.15 * if(coalesce(worst_rating_30d, 5) <= 2, 1, 0) as churn_score
    from signals
)

select
    *,
    case
        when days_since_last_order is null or days_since_last_order > 180 then 'churned'
        when churn_score >= 0.65 then 'high'
        when churn_score >= 0.35 then 'medium'
        else 'low'
    end as churn_risk
from scored
