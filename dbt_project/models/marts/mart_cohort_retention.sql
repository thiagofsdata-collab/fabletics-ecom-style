-- mart_cohort_retention.sql
-- Powers Q4: Cohort retention heatmap.
-- Grain: one row per (cohort_month, acquisition_offer, month_number).
-- Tableau reads this directly to build the heatmap.

WITH cohort_base AS (
    SELECT
        u.user_id,
        u.cohort_month,
        s.acquisition_offer,
        s.subscription_id
    FROM {{ ref('stg_users') }} u
    JOIN {{ ref('stg_subscriptions') }} s ON s.user_id = u.user_id
),

cohort_size AS (
    SELECT
        cohort_month,
        acquisition_offer,
        COUNT(DISTINCT user_id) AS cohort_users
    FROM cohort_base
    GROUP BY cohort_month, acquisition_offer
),

monthly_activity AS (
    SELECT
        cb.user_id,
        cb.cohort_month,
        cb.acquisition_offer,
        se.billing_month,
        se.event_type,
        (EXTRACT(YEAR  FROM se.billing_month) * 12
       + EXTRACT(MONTH FROM se.billing_month))
      - (EXTRACT(YEAR  FROM cb.cohort_month) * 12
       + EXTRACT(MONTH FROM cb.cohort_month))           AS month_number
    FROM cohort_base cb
    JOIN {{ ref('stg_subscription_events') }} se
        ON se.subscription_id = cb.subscription_id
),

active_per_month AS (
    SELECT
        cohort_month,
        acquisition_offer,
        month_number,
        COUNT(DISTINCT user_id)
            FILTER (WHERE event_type IN ('skipped','charged')) AS active_users
    FROM monthly_activity
    WHERE month_number BETWEEN 0 AND 12
    GROUP BY cohort_month, acquisition_offer, month_number
)

SELECT
    a.cohort_month,
    a.acquisition_offer,
    cs.cohort_users,
    a.month_number,
    a.active_users,
    ROUND(100.0 * a.active_users / NULLIF(cs.cohort_users, 0), 1) AS retention_rate
FROM active_per_month a
JOIN cohort_size cs
    ON  cs.cohort_month       = a.cohort_month
    AND cs.acquisition_offer  = a.acquisition_offer
ORDER BY a.cohort_month, a.acquisition_offer, a.month_number
