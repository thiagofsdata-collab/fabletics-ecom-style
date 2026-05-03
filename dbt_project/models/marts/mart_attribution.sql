-- mart_attribution.sql
-- Powers Q6: Last-click vs registration channel attribution comparison.
-- Grain: one row per first-purchase sale with both attribution models attached.

WITH first_purchases AS (
    SELECT DISTINCT ON (user_id)
        sale_id,
        user_id,
        net_amount,
        ordered_at
    FROM {{ ref('stg_sales') }}
    WHERE sale_type = 'first_purchase'
    ORDER BY user_id, ordered_at ASC
),

registration_channel AS (
    SELECT DISTINCT ON (user_id)
        user_id,
        channel_id AS reg_channel_id
    FROM {{ ref('stg_contacts') }}
    WHERE is_pre_registration
    ORDER BY user_id, contacted_at ASC
),

last_click_channel AS (
    SELECT DISTINCT ON (c.user_id)
        c.user_id,
        c.channel_id AS last_click_channel_id
    FROM {{ ref('stg_contacts') }} c
    JOIN first_purchases fp ON fp.user_id = c.user_id
    WHERE c.contacted_at <= fp.ordered_at
    ORDER BY c.user_id, c.contacted_at DESC
)

SELECT
    fp.sale_id,
    fp.user_id,
    fp.net_amount,
    fp.ordered_at,
    rc.reg_channel_id,
    lc.last_click_channel_id,
    -- Flag where the two models disagree
    rc.reg_channel_id != lc.last_click_channel_id AS attribution_differs
FROM first_purchases fp
LEFT JOIN registration_channel rc ON rc.user_id = fp.user_id
LEFT JOIN last_click_channel   lc ON lc.user_id = fp.user_id
