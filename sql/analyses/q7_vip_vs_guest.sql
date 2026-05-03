-- =============================================================================
-- Q7: VIP VS GUEST CUSTOMER ECONOMICS
--
-- Frequency, AOV, basket composition, retention.
-- What is the incremental value of converting a guest to VIP?
-- =============================================================================

WITH customer_stats AS (
    SELECT
        u.user_id,
        u.user_acquisition_type,
        COUNT(DISTINCT s.sale_id) AS total_orders,
        COUNT(DISTINCT DATE_TRUNC('month', s.sale_timestamp)) AS active_months,
        SUM(si.item_quantity * si.item_unit_price
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END) AS gross_revenue,
        SUM(si.item_quantity * si.item_unit_cogs
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END) AS total_cogs,
        SUM(si.item_quantity
            * CASE WHEN si.item_was_returned THEN 1 ELSE 0 END) AS returned_units,
        SUM(si.item_quantity) AS total_units,
        -- Basket diversity: distinct categories bought
        COUNT(DISTINCT p.product_category) AS distinct_categories,
        -- Days active (last purchase - first purchase)
        EXTRACT(EPOCH FROM (
            MAX(s.sale_timestamp) - MIN(s.sale_timestamp)
        )) / 86400.0 AS customer_lifespan_days
    FROM raw.users u
    JOIN raw.sales s ON s.sale_user_id = u.user_id
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.products p ON p.product_id = si.item_product_id
    JOIN raw.payments pay ON pay.pay_sale_id = s.sale_id
    WHERE pay.pay_status = 'success'
    GROUP BY u.user_id, u.user_acquisition_type
),

segment_summary AS (
    SELECT
        -- Simplify acquisition type to VIP vs Guest for the headline comparison
        CASE
            WHEN user_acquisition_type IN ('vip_new','vip_promo') THEN 'VIP'
            ELSE 'Guest'
        END AS segment,
        COUNT(*) AS customers,
        ROUND(AVG(total_orders), 2) AS avg_orders,
        ROUND(AVG(gross_revenue / NULLIF(total_orders, 0)), 2) AS avg_aov,
        ROUND(AVG(gross_revenue), 2) AS avg_gross_ltv,
        ROUND(AVG(gross_revenue - total_cogs), 2) AS avg_contribution_ltv,
        ROUND(100.0 * AVG(returned_units::NUMERIC
            / NULLIF(total_units, 0)), 1) AS avg_return_rate_pct,
        ROUND(AVG(distinct_categories), 2) AS avg_categories_bought,
        ROUND(AVG(customer_lifespan_days), 0) AS avg_lifespan_days,
        -- Orders per month (purchase cadence)
        ROUND(AVG(total_orders::NUMERIC
            / NULLIF(active_months, 0)), 2) AS avg_orders_per_active_month
    FROM customer_stats
    GROUP BY 1
),

-- VIP sub-segmentation: promo vs standard
vip_breakdown AS (
    SELECT
        user_acquisition_type,
        COUNT(*) AS customers,
        ROUND(AVG(total_orders), 2) AS avg_orders,
        ROUND(AVG(gross_revenue - total_cogs), 2) AS avg_contribution_ltv,
        ROUND(AVG(customer_lifespan_days), 0) AS avg_lifespan_days
    FROM customer_stats
    WHERE user_acquisition_type IN ('vip_new','vip_promo')
    GROUP BY user_acquisition_type
),

-- Category mix comparison
category_mix AS (
    SELECT
        CASE
            WHEN u.user_acquisition_type IN ('vip_new','vip_promo') THEN 'VIP'
            ELSE 'Guest'
        END AS segment,
        p.product_category,
        ROUND(100.0 * SUM(si.item_quantity * si.item_unit_price
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END)
            / SUM(SUM(si.item_quantity * si.item_unit_price
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END))
            OVER (PARTITION BY
                CASE WHEN u.user_acquisition_type IN ('vip_new','vip_promo')
                     THEN 'VIP' ELSE 'Guest' END)
        , 1) AS revenue_share_pct
    FROM raw.users u
    JOIN raw.sales s ON s.sale_user_id = u.user_id
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.products p ON p.product_id = si.item_product_id
    JOIN raw.payments pay ON pay.pay_sale_id = s.sale_id
    WHERE pay.pay_status = 'success'
    GROUP BY 1, p.product_category
)

-- Main comparison
SELECT * FROM segment_summary
UNION ALL
-- Spacer to separate in output
SELECT 'VIP breakdown' AS segment, NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL

UNION ALL
SELECT
    user_acquisition_type AS segment,
    customers, avg_orders, NULL, avg_contribution_ltv, NULL, NULL, NULL,
    avg_lifespan_days, NULL
FROM vip_breakdown
ORDER BY segment;