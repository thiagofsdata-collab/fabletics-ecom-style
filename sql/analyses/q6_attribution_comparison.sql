-- =============================================================================
-- Q6: ATTRIBUTION COMPARISON — Last-click vs registration channel
--
-- How does attribution model choice change perceived channel ROI?
-- The gap between the two models IS the insight.
-- =============================================================================

WITH registration_channel AS (
    -- Registration channel = first pre-reg contact (what acquired them)
    SELECT DISTINCT ON (contact_user_id)
        contact_user_id AS user_id,
        contact_channel_id AS reg_channel
    FROM raw.contacts
    WHERE contact_is_pre_registration = TRUE
    ORDER BY contact_user_id, contact_timestamp ASC
),

last_click_channel AS (
    -- Last-click = most recent contact before first purchase
    SELECT DISTINCT ON (c.contact_user_id)
        c.contact_user_id AS user_id,
        c.contact_channel_id AS last_channel
    FROM raw.contacts c
    JOIN raw.sales first_sale ON first_sale.sale_user_id = c.contact_user_id
        AND first_sale.sale_type = 'first_purchase'
    WHERE c.contact_timestamp <= first_sale.sale_timestamp
    ORDER BY c.contact_user_id, c.contact_timestamp DESC
),

first_purchases AS (
    SELECT
        s.sale_user_id AS user_id,
        s.sale_net_amount,
        s.sale_id
    FROM raw.sales s
    WHERE s.sale_type = 'first_purchase'
),

-- Attribution by registration channel
reg_attribution AS (
    SELECT
        ch.channel_name,
        COUNT(fp.sale_id) AS conversions_reg,
        ROUND(SUM(fp.sale_net_amount), 0) AS revenue_reg
    FROM first_purchases fp
    JOIN registration_channel rc ON rc.user_id = fp.user_id
    JOIN raw.channels ch ON ch.channel_id = rc.reg_channel
    GROUP BY ch.channel_name
),

-- Attribution by last click
last_click_attribution AS (
    SELECT
        ch.channel_name,
        COUNT(fp.sale_id) AS conversions_lc,
        ROUND(SUM(fp.sale_net_amount), 0) AS revenue_lc
    FROM first_purchases fp
    JOIN last_click_channel lc ON lc.user_id = fp.user_id
    JOIN raw.channels ch ON ch.channel_id = lc.last_channel
    GROUP BY ch.channel_name
),

channel_spend AS (
    SELECT
        ch.channel_name,
        ROUND(SUM(i.info_spend), 0) AS total_spend
    FROM raw.informations i
    JOIN raw.channels ch ON ch.channel_id = i.info_channel_id
    GROUP BY ch.channel_name
)

SELECT
    COALESCE(ra.channel_name, la.channel_name) AS channel,
    -- Registration channel view
    COALESCE(ra.conversions_reg, 0) AS conversions_reg_channel,
    COALESCE(ra.revenue_reg, 0) AS revenue_reg_channel,
    -- Last-click view
    COALESCE(la.conversions_lc, 0) AS conversions_last_click,
    COALESCE(la.revenue_lc, 0) AS revenue_last_click,
    -- The gap: positive = last-click over-credits, negative = under-credits
    COALESCE(la.conversions_lc, 0)
        - COALESCE(ra.conversions_reg, 0) AS conversion_delta,
    ROUND(100.0 * (COALESCE(la.conversions_lc, 0)
        - COALESCE(ra.conversions_reg, 0))
        / NULLIF(ra.conversions_reg, 0), 1) AS delta_pct,
    -- ROI under each model
    cs.total_spend,
    ROUND(COALESCE(ra.revenue_reg, 0)::NUMERIC
        / NULLIF(cs.total_spend, 0), 2) AS roi_reg_channel,
    ROUND(COALESCE(la.revenue_lc, 0)::NUMERIC
        / NULLIF(cs.total_spend, 0), 2) AS roi_last_click
FROM reg_attribution ra
FULL OUTER JOIN last_click_attribution la USING (channel_name)
LEFT JOIN channel_spend cs USING (channel_name)
ORDER BY COALESCE(ra.revenue_reg, 0) DESC;