-- mart_customer_deciles.sql
-- Powers Q1: Decile analysis and Q7: VIP vs Guest.
-- Grain: one row per customer with lifetime metrics and decile assignment.

WITH customer_revenue AS (
    SELECT
        s.user_id,
        COUNT(DISTINCT s.sale_id)                                   AS total_orders,
        SUM(si.line_revenue)                                        AS net_revenue,
        SUM(si.line_contribution)                                   AS gross_contribution,
        COUNT(DISTINCT s.sale_month)                                AS active_months,
        MIN(s.ordered_at)                                           AS first_purchase_at,
        MAX(s.ordered_at)                                           AS last_purchase_at
    FROM {{ ref('stg_sales') }} s
    JOIN {{ ref('stg_sale_items') }} si ON si.sale_id  = s.sale_id
    JOIN {{ ref('stg_payments') }}   p  ON p.sale_id   = s.sale_id
    WHERE p.is_successful
    GROUP BY s.user_id
)

SELECT
    cr.user_id,
    u.customer_segment,
    u.acquisition_type,
    u.country_code,
    u.cohort_month,
    u.is_vip,
    cr.total_orders,
    cr.net_revenue,
    cr.gross_contribution,
    cr.active_months,
    cr.first_purchase_at,
    cr.last_purchase_at,
    ROUND(cr.net_revenue / NULLIF(cr.total_orders, 0), 2)           AS aov,
    ROUND(cr.gross_contribution / NULLIF(cr.total_orders, 0), 2)    AS contribution_per_order,
    -- Decile over ALL customers (1 = lowest spenders, 10 = highest)
    NTILE(10) OVER (ORDER BY cr.net_revenue)                        AS revenue_decile,
    -- Separate decile within VIPs only
    NTILE(10) OVER (
        PARTITION BY u.is_vip
        ORDER BY cr.net_revenue
    )                                                               AS segment_decile
FROM customer_revenue cr
JOIN {{ ref('stg_users') }} u ON u.user_id = cr.user_id
