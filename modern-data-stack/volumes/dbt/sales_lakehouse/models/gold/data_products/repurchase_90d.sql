-- Métrica repurchase_90d, definida uma vez (regra, exclusões e dono em _data_products.yml):
-- entre os clientes ativos nos 90 dias até o fechamento do trimestre, a fração com 2 ou mais
-- pedidos nesse período. Pedidos cancelados não contam.
select
    period_end,
    year_quarter,
    is_complete,
    region,
    loyalty_tier,
    count(*) as active_customers,
    count_if(repurchased) as repurchasing_customers,
    round(cast(count_if(repurchased) as double) / count(*), 4) as repurchase_rate
from {{ ref('customer_quarter_activity') }}
group by 1, 2, 3, 4, 5
