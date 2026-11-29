-- Vendas por dia e canal (app, web, loja física): a visão omnichannel.
select
    s.order_date,
    s.channel,
    ch.channel_name,
    ch.channel_group,
    count(distinct s.order_key) as orders,
    sum(s.quantity) as items,
    cast(sum(s.net_amount) as decimal(14, 2)) as revenue
from {{ ref('fct_sales') }} s
join {{ ref('dim_channel') }} ch on ch.channel = s.channel
where not s.is_canceled
group by 1, 2, 3, 4
