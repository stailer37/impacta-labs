select
    d as date_day,
    year(d) as year,
    quarter(d) as quarter,
    cast(year(d) as varchar) || '-Q' || cast(quarter(d) as varchar) as year_quarter,
    month(d) as month,
    date_trunc('week', d) as week_start,
    day_of_week(d) as day_of_week,
    d = date_add('day', -1, date_add('quarter', 1, date_trunc('quarter', d))) as is_quarter_end
from unnest(sequence(date '2024-10-01', date '2027-12-31', interval '1' day)) as t(d)
