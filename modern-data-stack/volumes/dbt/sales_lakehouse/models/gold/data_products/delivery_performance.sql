-- Atraso de entrega por trimestre, região e transportadora: onde agir.
select
    d.year_quarter,
    -- Falso para o trimestre em andamento, que ainda não tem todas as entregas.
    max(date_add('day', -1, date_add('quarter', 1, date_trunc('quarter', s.delivered_date))))
        <= (select max(order_date) from {{ ref('fct_sales') }} where channel in ('app', 'web')) as is_complete,
    s.region,
    s.carrier,
    count(*) as delivered_shipments,
    count_if(s.is_late) as late_shipments,
    round(cast(count_if(s.is_late) as double) / count(*), 4) as late_rate,
    round(avg(case when s.is_late then s.delay_days end), 1) as avg_delay_days_when_late
from {{ ref('fct_shipments') }} s
join {{ ref('dim_date') }} d on d.date_day = s.delivered_date
where s.is_delivered
group by d.year_quarter, s.region, s.carrier
