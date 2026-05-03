-- =============================================================================
-- Q8: CATEGORY-DRIVEN LTV
--
-- Does first-purchase category predict 12-month contribution margin?
-- Which entry product creates the most valuable customer?
-- =============================================================================

WITH first_purchase AS (
    -- Identify each customer's first sale
    SELECT DISTINCT ON (sale_user_id)
        sale_user_id AS user_id,
        sale_id AS first_sale_id,
        sale_timestamp AS first_purchase_ts
    FROM raw.sales
    ORDER BY sale_user_id, sale_timestamp ASC
),

first_purchase_product AS (
    -- Dominant category of the first order (by revenue weight)
    SELECT DISTINCT ON (si.item_sale_id)
        si.item_sale_id,
        p.product_category AS first_category,
        p.product_class AS first_class,
        p.product_subclass AS first_subclass
    FROM raw.sale_items si
    JOIN raw.products p ON p.product_id = si.item_product_id
    ORDER BY si.item_sale_id,
             (si.item_quantity * si.item_unit_price) DESC
),

customer_12m_contribution AS (
    -- All revenue within 12 months of first purchase
    SELECT
        fp.user_id,
        fpp.first_category,
        fpp.first_class,
        COUNT(DISTINCT s.sale_id) AS orders_12m,
        SUM(
            si.item_quantity
            * (si.item_unit_price - si.item_unit_cogs)
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END
        ) AS contribution_12m,
        -- Second purchase category (cross-sell signal)
        COUNT(DISTINCT p.product_category)
            FILTER (WHERE s.sale_id != fp.first_sale_id) AS distinct_categories_post_first,
        -- Did they subscribe? (VIP upsell conversion)
        MAX(CASE WHEN u.user_acquisition_type != 'guest'
                 THEN 1 ELSE 0 END) AS is_vip
    FROM first_purchase fp
    JOIN first_purchase_product fpp ON fpp.item_sale_id = fp.first_sale_id
    JOIN raw.users u ON u.user_id = fp.user_id
    LEFT JOIN raw.sales s ON s.sale_user_id = fp.user_id
        AND s.sale_timestamp <= fp.first_purchase_ts + INTERVAL '12 months'
    LEFT JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    LEFT JOIN raw.products p ON p.product_id = si.item_product_id
    LEFT JOIN raw.payments pay ON pay.pay_sale_id = s.sale_id
        AND pay.pay_status = 'success'
    GROUP BY fp.user_id, fpp.first_category, fpp.first_class, fp.first_sale_id
)

SELECT
    first_category,
    first_class,
    COUNT(*) AS customers,
    -- LTV metrics
    ROUND(AVG(contribution_12m), 2) AS avg_ltv_12m,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP
        (ORDER BY contribution_12m), 2) AS median_ltv_12m,
    ROUND(AVG(orders_12m), 1) AS avg_orders_12m,
    -- Engagement signals
    ROUND(AVG(distinct_categories_post_first), 2) AS avg_categories_explored,
    ROUND(100.0 * AVG(is_vip), 1) AS pct_vip,
    -- LTV percentile bands
    ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP
        (ORDER BY contribution_12m), 2) AS ltv_p25,
    ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP
        (ORDER BY contribution_12m), 2) AS ltv_p75
FROM customer_12m_contribution
GROUP BY first_category, first_class
HAVING COUNT(*) >= 50   -- exclude thin slices
ORDER BY avg_ltv_12m DESC;