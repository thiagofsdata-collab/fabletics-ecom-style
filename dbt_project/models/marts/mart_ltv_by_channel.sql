-- mart_ltv_by_channel.sql
-- Powers Q2: LTV by acquisition channel at 3/6/12-month horizons.
-- Grain: one row per user with LTV buckets and registration channel.

WITH registration_channel AS (
    SELECT DISTINCT ON (user_id)
        user_id,
        channel_id  AS reg_channel_id
    FROM {{ ref('stg_contacts') }}
    WHERE is_pre_registration
    ORDER BY user_id, contacted_at ASC
),

reg_channel_with_fallback AS (
    SELECT
        u.user_id,
        COALESCE(rc.reg_channel_id, fallback.channel_id) AS reg_channel_id
    FROM {{ ref('stg_users') }} u
    LEFT JOIN registration_channel rc ON rc.user_id = u.user_id
    LEFT JOIN LATERAL (
        SELECT channel_id FROM {{ ref('stg_contacts') }}
        WHERE user_id = u.user_id
        ORDER BY contacted_at ASC LIMIT 1
    ) fallback ON TRUE
    WHERE u.is_vip
),

customer_orders AS (
    SELECT
        s.user_id,
        s.sale_id,
        s.ordered_at,
        si.line_contribution,
        u.registered_at,
        EXTRACT(EPOCH FROM (s.ordered_at - u.registered_at))
            / 86400.0 / 30.0                            AS months_since_reg
    FROM {{ ref('stg_sales') }} s
    JOIN {{ ref('stg_sale_items') }} si ON si.sale_id = s.sale_id
    JOIN {{ ref('stg_payments') }}   p  ON p.sale_id  = s.sale_id
    JOIN {{ ref('stg_users') }}      u  ON u.user_id  = s.user_id
    WHERE p.is_successful
)

SELECT
    rcf.user_id,
    rcf.reg_channel_id,
    SUM(co.line_contribution)
        FILTER (WHERE co.months_since_reg <= 3)     AS contribution_3m,
    SUM(co.line_contribution)
        FILTER (WHERE co.months_since_reg <= 6)     AS contribution_6m,
    SUM(co.line_contribution)
        FILTER (WHERE co.months_since_reg <= 12)    AS contribution_12m,
    COUNT(DISTINCT co.sale_id)
        FILTER (WHERE co.months_since_reg <= 12)    AS orders_12m
FROM reg_channel_with_fallback rcf
LEFT JOIN customer_orders co ON co.user_id = rcf.user_id
GROUP BY rcf.user_id, rcf.reg_channel_id
