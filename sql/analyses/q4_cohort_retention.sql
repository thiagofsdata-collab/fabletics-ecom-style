-- =============================================================================
-- Q4: COHORT RETENTION HEATMAP
--
-- Monthly retention by acquisition cohort.
-- Promo cohorts vs organic — where does decay happen fastest?
-- =============================================================================

WITH cohort_base AS (
    SELECT
        u.user_id,
        u.user_acquisition_type,
        sub.sub_acquisition_offer,
        -- Cohort = registration month
        DATE_TRUNC('month', u.user_registration_timestamp)::DATE AS cohort_month,
        sub.subscription_id
    FROM raw.users u
    JOIN raw.subscriptions sub ON sub.sub_user_id = u.user_id
),

-- For each subscription, determine which billing months had an active event
-- (skipped or charged = still active; cancelled = churned that month)
monthly_activity AS (
    SELECT
        cb.user_id,
        cb.cohort_month,
        cb.sub_acquisition_offer,
        cb.user_acquisition_type,
        se.event_billing_month,
        se.event_type,
        -- Month number relative to cohort start (0 = acquisition month)
        (EXTRACT(YEAR FROM se.event_billing_month) * 12
       + EXTRACT(MONTH FROM se.event_billing_month))
      - (EXTRACT(YEAR FROM cb.cohort_month) * 12
       + EXTRACT(MONTH FROM cb.cohort_month)) AS month_number
    FROM cohort_base cb
    JOIN raw.subscription_events se
        ON se.event_subscription_id = cb.subscription_id
),

cohort_size AS (
    SELECT
        cohort_month,
        sub_acquisition_offer,
        COUNT(DISTINCT user_id) AS cohort_users
    FROM cohort_base
    GROUP BY cohort_month, sub_acquisition_offer
),

-- Active = had a skipped or charged event that month (not cancelled)
cohort_retention AS (
    SELECT
        ma.cohort_month,
        ma.sub_acquisition_offer,
        ma.month_number,
        COUNT(DISTINCT ma.user_id)
            FILTER (WHERE ma.event_type IN ('skipped','charged')) AS active_users
    FROM monthly_activity ma
    WHERE ma.month_number BETWEEN 0 AND 12
    GROUP BY ma.cohort_month, ma.sub_acquisition_offer, ma.month_number
)

SELECT
    cr.cohort_month,
    cr.sub_acquisition_offer,
    cs.cohort_users,
    cr.month_number,
    cr.active_users,
    ROUND(100.0 * cr.active_users / NULLIF(cs.cohort_users, 0), 1) AS retention_rate
FROM cohort_retention cr
JOIN cohort_size cs
    ON cs.cohort_month = cr.cohort_month
    AND cs.sub_acquisition_offer = cr.sub_acquisition_offer
ORDER BY cr.cohort_month, cr.sub_acquisition_offer, cr.month_number;