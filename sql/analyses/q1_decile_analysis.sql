-- =============================================================================
-- Q1: DECILE ANALYSIS — Revenue concentration and customer value distribution
--
-- Business question: What % of revenue comes from the top 10% of customers?
-- What is their frequency, AOV, and category mix?
-- How does this inform retention investment priority?
-- =============================================================================

WITH customer_revenue AS (
    -- Net revenue per customer, excluding failed payments and returned items
    SELECT
        s.sale_user_id AS user_id,
        COUNT(DISTINCT s.sale_id) AS total_orders,
        SUM(
            si.item_quantity * si.item_unit_price
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END
        ) AS net_revenue,
        SUM(si.item_quantity * si.item_unit_cogs
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END) AS total_cogs,
        COUNT(DISTINCT DATE_TRUNC('month', s.sale_timestamp)) AS active_months
    FROM raw.sales s
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.payments p ON p.pay_sale_id = s.sale_id
    WHERE p.pay_status = 'success'
    GROUP BY s.sale_user_id
),

customer_deciles AS (
    SELECT
        user_id,
        total_orders,
        net_revenue,
        total_cogs,
        net_revenue - total_cogs AS gross_margin,
        ROUND(net_revenue / NULLIF(total_orders, 0), 2) AS aov,
        NTILE(10) OVER (ORDER BY net_revenue) AS decile
    FROM customer_revenue
),

-- Top category per customer (for the category mix insight)
customer_top_category AS (
    SELECT
        s.sale_user_id AS user_id,
        p.product_category,
        SUM(si.item_quantity * si.item_unit_price
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END) AS cat_revenue,
        ROW_NUMBER() OVER (
            PARTITION BY s.sale_user_id
            ORDER BY SUM(si.item_quantity * si.item_unit_price
                         * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END) DESC
        ) AS rn
    FROM raw.sales s
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.products p ON p.product_id = si.item_product_id
    GROUP BY s.sale_user_id, p.product_category
),

decile_summary AS (
    SELECT
        cd.decile,
        COUNT(*) AS customers,
        ROUND(SUM(cd.net_revenue), 0) AS decile_revenue,
        ROUND(AVG(cd.net_revenue), 2) AS avg_ltv,
        ROUND(AVG(cd.aov), 2) AS avg_aov,
        ROUND(AVG(cd.total_orders), 1) AS avg_orders,
        ROUND(AVG(cd.gross_margin), 2) AS avg_gross_margin,
        SUM(SUM(cd.net_revenue)) OVER () AS total_revenue,
        -- Running cumulative revenue from top decile down
        SUM(SUM(cd.net_revenue)) OVER (
            ORDER BY cd.decile DESC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_revenue_from_top
    FROM customer_deciles cd
    GROUP BY cd.decile
)

SELECT
    decile,
    customers,
    decile_revenue,
    avg_ltv,
    avg_aov,
    avg_orders,
    avg_gross_margin,
    -- % of total revenue this decile represents
    ROUND(100.0 * decile_revenue / total_revenue, 1) AS pct_of_revenue,
    -- Cumulative % from top decile down (decile 10 = top spenders)
    ROUND(100.0 * cumulative_revenue_from_top / total_revenue, 1) AS cumulative_pct_from_top
FROM decile_summary
ORDER BY decile DESC;