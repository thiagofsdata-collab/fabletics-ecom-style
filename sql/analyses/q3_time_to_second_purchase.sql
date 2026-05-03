-- =============================================================================
-- Q3: TIME-TO-SECOND-PURCHASE
--
-- How long does a new customer take to make their second purchase?
-- How does this differ by first-purchase category?
-- What is the predictive power for 12-month LTV?
-- =============================================================================

WITH ranked_purchases AS (
    SELECT
        s.sale_user_id AS user_id,
        s.sale_id,
        s.sale_timestamp,
        s.sale_type,
        ROW_NUMBER() OVER (
            PARTITION BY s.sale_user_id
            ORDER BY s.sale_timestamp ASC
        ) AS purchase_rank
    FROM raw.sales s
    JOIN raw.payments p ON p.pay_sale_id = s.sale_id
    WHERE p.pay_status = 'success'
),

first_and_second AS (
    SELECT
        first_p.user_id,
        first_p.sale_id AS first_sale_id,
        first_p.sale_timestamp AS first_purchase_ts,
        second_p.sale_timestamp AS second_purchase_ts,
        EXTRACT(EPOCH FROM
            (second_p.sale_timestamp - first_p.sale_timestamp)
        ) / 86400.0 AS days_to_second_purchase
    FROM ranked_purchases first_p
    LEFT JOIN ranked_purchases second_p
        ON  second_p.user_id = first_p.user_id
        AND second_p.purchase_rank = 2
    WHERE first_p.purchase_rank = 1
),

first_purchase_category AS (
    -- The category of the first item purchased (by revenue weight)
    SELECT DISTINCT ON (si.item_sale_id)
        si.item_sale_id,
        p.product_category AS first_category,
        p.product_class AS first_class
    FROM raw.sale_items si
    JOIN raw.products p ON p.product_id = si.item_product_id
    ORDER BY si.item_sale_id, (si.item_quantity * si.item_unit_price) DESC
),

customer_12m_ltv AS (
    SELECT
        s.sale_user_id AS user_id,
        SUM(
            si.item_quantity
            * (si.item_unit_price - si.item_unit_cogs)
            * CASE WHEN si.item_was_returned THEN 0 ELSE 1 END
        )              AS ltv_12m_contribution
    FROM raw.sales s
    JOIN raw.sale_items si ON si.item_sale_id = s.sale_id
    JOIN raw.payments p ON p.pay_sale_id = s.sale_id
    JOIN ranked_purchases rp
        ON  rp.user_id = s.sale_user_id
        AND rp.purchase_rank = 1
    WHERE p.pay_status = 'success'
      AND s.sale_timestamp <= rp.sale_timestamp + INTERVAL '12 months'
    GROUP BY s.sale_user_id
)

SELECT
    fpc.first_category,
    COUNT(fas.user_id) AS customers,
    -- Conversion to second purchase
    ROUND(100.0 * COUNT(fas.second_purchase_ts)
        / NULLIF(COUNT(fas.user_id), 0), 1) AS pct_made_second_purchase,
    -- Speed buckets
    ROUND(100.0 * COUNT(*) FILTER (
        WHERE fas.days_to_second_purchase <= 30)
        / NULLIF(COUNT(fas.second_purchase_ts), 0), 1) AS pct_within_30d,
    ROUND(100.0 * COUNT(*) FILTER (
        WHERE fas.days_to_second_purchase BETWEEN 31 AND 90)
        / NULLIF(COUNT(fas.second_purchase_ts), 0), 1) AS pct_31_to_90d,
    ROUND(100.0 * COUNT(*) FILTER (
        WHERE fas.days_to_second_purchase > 90)
        / NULLIF(COUNT(fas.second_purchase_ts), 0), 1) AS pct_after_90d,
    -- Median and average days
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (
        ORDER BY fas.days_to_second_purchase), 0) AS median_days_to_second,
    ROUND(AVG(fas.days_to_second_purchase), 0) AS avg_days_to_second,
    -- LTV split: customers who returned fast vs slow vs never
    ROUND(AVG(ltv.ltv_12m_contribution)
        FILTER (WHERE fas.days_to_second_purchase <= 30), 2) AS avg_ltv_12m_fast_returners,
    ROUND(AVG(ltv.ltv_12m_contribution)
        FILTER (WHERE fas.days_to_second_purchase > 30
                  OR  fas.second_purchase_ts IS NULL), 2) AS avg_ltv_12m_slow_or_never,
    ROUND(AVG(ltv.ltv_12m_contribution), 2) AS avg_ltv_12m_all
FROM first_and_second fas
JOIN first_purchase_category fpc ON fpc.item_sale_id = fas.first_sale_id
LEFT JOIN customer_12m_ltv ltv ON ltv.user_id = fas.user_id
GROUP BY fpc.first_category
ORDER BY avg_ltv_12m_all DESC NULLS LAST;