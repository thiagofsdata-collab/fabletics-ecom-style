-- =============================================================================
-- Q5: SKIP-RATE TO CHURN TRANSITION MATRIX
--
-- Probability of cancellation given N consecutive skipped months.
-- Where is the danger zone that should trigger retention campaigns?
-- Bonus: credit redemption velocity as an engagement signal.
-- =============================================================================

WITH ordered_events AS (
    SELECT
        se.event_subscription_id,
        se.event_billing_month,
        se.event_type,
        LAG(se.event_type) OVER (
            PARTITION BY se.event_subscription_id
            ORDER BY se.event_billing_month
        ) AS prev_event_type,
        LAG(se.event_type, 2) OVER (
            PARTITION BY se.event_subscription_id
            ORDER BY se.event_billing_month
        ) AS prev2_event_type,
        LAG(se.event_type, 3) OVER (
            PARTITION BY se.event_subscription_id
            ORDER BY se.event_billing_month
        ) AS prev3_event_type,
        LEAD(se.event_type) OVER (
            PARTITION BY se.event_subscription_id
            ORDER BY se.event_billing_month
        ) AS next_event_type
    FROM raw.subscription_events se
),

-- Count consecutive skips leading into each event
consecutive_skip_states AS (
    SELECT
        event_subscription_id,
        event_billing_month,
        event_type,
        next_event_type,
        CASE
            WHEN event_type = 'skipped'
             AND (prev_event_type  IS NULL OR prev_event_type  != 'skipped') THEN 1
            WHEN event_type = 'skipped'
             AND prev_event_type = 'skipped'
             AND (prev2_event_type IS NULL OR prev2_event_type != 'skipped') THEN 2
            WHEN event_type = 'skipped'
             AND prev_event_type = 'skipped'
             AND prev2_event_type = 'skipped'
             AND (prev3_event_type IS NULL OR prev3_event_type != 'skipped') THEN 3
            WHEN event_type = 'skipped'
             AND prev_event_type = 'skipped'
             AND prev2_event_type = 'skipped'
             AND prev3_event_type = 'skipped' THEN 4
            ELSE NULL
        END AS consecutive_skips_at_this_point
    FROM ordered_events
    WHERE event_type = 'skipped'
),

skip_churn_matrix AS (
    SELECT
        consecutive_skips_at_this_point AS consecutive_skips,
        COUNT(*) AS total_observations,
        COUNT(*) FILTER (
            WHERE next_event_type = 'cancelled'
        ) AS followed_by_cancellation,
        COUNT(*) FILTER (
            WHERE next_event_type = 'charged'
        ) AS followed_by_charge,
        COUNT(*) FILTER (
            WHERE next_event_type = 'skipped'
        ) AS followed_by_another_skip
    FROM consecutive_skip_states
    WHERE consecutive_skips_at_this_point IS NOT NULL
    GROUP BY consecutive_skips_at_this_point
),

-- Credit redemption velocity: do fast redeemers stay longer?
redemption_velocity AS (
    SELECT
        CASE
            WHEN EXTRACT(EPOCH FROM (cl.credit_redeemed_at - cl.credit_issued_at))
                 / 86400 <= 30  THEN 'within_30d'
            WHEN EXTRACT(EPOCH FROM (cl.credit_redeemed_at - cl.credit_issued_at))
                 / 86400 <= 90  THEN '31_to_90d'
            ELSE 'after_90d'
        END AS redemption_speed,
        COUNT(DISTINCT cl.credit_subscription_id) AS subscribers,
        ROUND(AVG(
            EXTRACT(EPOCH FROM (cl.credit_redeemed_at - cl.credit_issued_at)) / 86400
        ), 0) AS avg_days_to_redeem,
        -- Did they cancel within 3 months of redemption?
        COUNT(*) FILTER (
            WHERE sub.sub_cancelled_at IS NOT NULL
              AND sub.sub_cancelled_at <= cl.credit_redeemed_at + INTERVAL '90 days'
        ) AS cancelled_within_90d_of_redemption
    FROM raw.credit_ledger cl
    JOIN raw.subscriptions sub ON sub.subscription_id = cl.credit_subscription_id
    WHERE cl.credit_status = 'redeemed'
    GROUP BY 1
)

-- Primary result: skip-to-churn transition matrix
SELECT
    consecutive_skips,
    total_observations,
    followed_by_cancellation,
    followed_by_charge,
    followed_by_another_skip,
    ROUND(100.0 * followed_by_cancellation
        / NULLIF(total_observations, 0), 1) AS churn_probability_pct,
    ROUND(100.0 * followed_by_charge
        / NULLIF(total_observations, 0), 1) AS re_engage_probability_pct
FROM skip_churn_matrix
ORDER BY consecutive_skips;