-- mart_category_ltv.sql
-- Powers Q8: Category-driven LTV.
-- Grain: one row per customer with first-purchase category and 12m contribution.

WITH first_purchase AS (
    SELECT DISTINCT ON (user_id)
        sale_id     AS first_sale_id,
        user_id,
        ordered_at  AS first_purchase_at
    FROM {{ ref('stg_sales') }}
    ORDER BY user_id, ordered_at ASC
),

first_category AS (
    SELECT DISTINCT ON (si.sale_id)
        si.sale_id,
        p.category  AS first_category,
        p.class     AS first_class,
        p.subclass  AS first_subclass
    FROM {{ ref('stg_sale_items') }} si
    JOIN {{ ref('stg_products') }}   p ON p.product_id = si.product_id
    ORDER BY si.sale_id, si.line_revenue DESC
),

contribution_12m AS (
    SELECT
        s.user_id,
        SUM(si.line_contribution)   AS contribution_12m,
        COUNT(DISTINCT s.sale_id)   AS orders_12m,
        COUNT(DISTINCT p.category)  AS distinct_categories
    FROM {{ ref('stg_sales') }} s
    JOIN {{ ref('stg_sale_items') }}  si ON si.sale_id   = s.sale_id
    JOIN {{ ref('stg_products') }}    p  ON p.product_id = si.product_id
    JOIN {{ ref('stg_payments') }}    pay ON pay.sale_id  = s.sale_id
    JOIN first_purchase fp ON fp.user_id = s.user_id
    WHERE pay.is_successful
      AND s.ordered_at <= fp.first_purchase_at + INTERVAL '12 months'
    GROUP BY s.user_id
)

SELECT
    fp.user_id,
    u.customer_segment,
    u.is_vip,
    fc.first_category,
    fc.first_class,
    fc.first_subclass,
    c12.contribution_12m,
    c12.orders_12m,
    c12.distinct_categories
FROM first_purchase fp
JOIN first_category      fc  ON fc.sale_id = fp.first_sale_id
JOIN contribution_12m    c12 ON c12.user_id = fp.user_id
JOIN {{ ref('stg_users') }} u ON u.user_id  = fp.user_id
