select * from (
    values
        ('app', 'App', 'digital'),
        ('web', 'Web', 'digital'),
        ('store', 'Store', 'physical')
) as t(channel, channel_name, channel_group)
