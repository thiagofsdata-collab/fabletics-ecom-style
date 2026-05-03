-- =============================================================================
-- Q2: LTV BY ACQUISITION CHANNEL — at 3, 6, and 12-month horizons
--
-- Registration channel = first pre-registration contact (what brought them in).
-- This is the industry-preferred lens over last-click for LTV attribution.
-- =============================================================================

WITH registration_channel AS (
    -- First pre-registration contact per user = registration channel
    -- Mirrors the client's DWH pattern exactly
    SELECT DISTINCT ON (contact_user_id)
        contact_user_id AS user_id,
        contact_channel_id AS reg_channel
    FROM raw.contacts
    WHERE contact_is_pre_registration = TRUE
    ORDER BY contact_user_id, contact_timestamp ASC
),

-- For users with no pre-reg contact, fall back to their earliest post-reg contact
registration_channel_with_fallback AS (
    SELECT
        u.user_id,
        COALESCE(rc.reg_channel, first_post.contact_channel_id) AS reg_channel
    FROM raw.users u
    LEFT JOIN registration_channel rc ON rc.user_id = u.user_id
    LEFT JOIN LATERAL (
        SELECT contact_channel_id
        FROM raw.contacts
        WHERE contact_user_id = u.user_id
        ORDER BY contact_timestamp ASC
        LIMIT 1
    ) first_post ON TRUE
    WHERE u.user_acquisition_type != 'guest'   -- VIPs only for LTV story
),

channel_spend AS (
    -- Total spend per channel over the simulation window (for CAC)
    SELECT
        info_channel_id AS channel_id,
        SUM(info_spend) AS total_spend
    FROM raw.informations
    GROUP BY info_channel_id
),

new_vips_per_channel AS (
    -- Denominator for CAC: new VIPs attributed to each channel
    SELECT
        rc.reg_channel AS channel_id,
        COUNT(*) AS new_vips
    FROM registration_channel_with_fallback rc
    GROUP BY rc.reg_channel
),

customer_ltv AS (
    -- Net revenue per customer per month-since-acquisition
    SELECT
        rc.user_id,
        rc.reg_channel,
        u.user_registration_timestamp AS reg_ts,
        s.sale_id,
        s.sale_timestamp,
        EXTRACT(EPOCH FROM (s.sale_timestamp - u.user_registration_timestamp))
            / 86400.0 / 30.0 AS months_since_reg,
        -- Contribution: net revenue minus COGS on non-returned items
        SUM(
            si.item_quantity
            * (si.item_unit_price - si.item_unit_cogs)
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END
        ) AS order_contribution
    FROM registration_channel_with_fallback rc
    JOIN raw.users u ON u.user_id = rc.user_id
    JOIN raw.sales s ON s.sale_user_id = rc.user_id
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.payments p ON p.pay_sale_id = s.sale_id
    WHERE p.pay_status = 'success'
    GROUP BY rc.user_id, rc.reg_channel, u.user_registration_timestamp,
             s.sale_id, s.sale_timestamp
)

SELECT
    ch.channel_name,
    ch.is_paid,
    nv.new_vips,
    -- CAC = channel spend / new VIPs attributed to that channel
    ROUND(cs.total_spend / NULLIF(nv.new_vips, 0), 2) AS cac,

    -- LTV at 3 months: contribution from orders within first 90 days
    ROUND(SUM(cl.order_contribution)
        FILTER (WHERE cl.months_since_reg <= 3)
        / NULLIF(nv.new_vips, 0), 2) AS ltv_3m,

    ROUND(SUM(cl.order_contribution)
        FILTER (WHERE cl.months_since_reg <= 6)
        / NULLIF(nv.new_vips, 0), 2) AS ltv_6m,

    ROUND(SUM(cl.order_contribution)
        FILTER (WHERE cl.months_since_reg <= 12)
        / NULLIF(nv.new_vips, 0), 2) AS ltv_12m,

    -- LTV:CAC ratio at 12 months — the headline efficiency metric
    ROUND(
        (SUM(cl.order_contribution)
            FILTER (WHERE cl.months_since_reg <= 12)
            / NULLIF(nv.new_vips, 0))
        / NULLIF(cs.total_spend / NULLIF(nv.new_vips, 0), 0)
    , 2) AS ltv_cac_ratio_12m,

    -- Payback period in months (CAC / monthly contribution rate)
    ROUND(
        (cs.total_spend / NULLIF(nv.new_vips, 0))
        / NULLIF(
            SUM(cl.order_contribution)
                FILTER (WHERE cl.months_since_reg <= 12)
            / NULLIF(nv.new_vips, 0) / 12.0
        , 0)
    , 1) AS payback_months

FROM customer_ltv cl
JOIN raw.channels ch ON ch.channel_id = cl.reg_channel
JOIN new_vips_per_channel nv ON nv.channel_id  = cl.reg_channel
JOIN channel_spend cs ON cs.channel_id = cl.reg_channel
GROUP BY ch.channel_name, ch.is_paid, nv.new_vips, cs.total_spend
ORDER BY ltv_cac_ratio_12m DESC NULLS LAST;