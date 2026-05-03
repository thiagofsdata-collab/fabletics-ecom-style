-- mart_skip_churn.sql
-- Powers Q5: Skip rate as churn predictor.
-- Grain: one row per subscription per billing month with consecutive skip count.

WITH ordered_events AS (
    SELECT
        subscription_id,
        billing_month,
        event_type,
        LAG(event_type)    OVER (PARTITION BY subscription_id ORDER BY billing_month) AS prev_1,
        LAG(event_type, 2) OVER (PARTITION BY subscription_id ORDER BY billing_month) AS prev_2,
        LAG(event_type, 3) OVER (PARTITION BY subscription_id ORDER BY billing_month) AS prev_3,
        LEAD(event_type)   OVER (PARTITION BY subscription_id ORDER BY billing_month) AS next_event
    FROM {{ ref('stg_subscription_events') }}
)

SELECT
    subscription_id,
    billing_month,
    event_type,
    next_event,
    CASE
        WHEN event_type = 'skipped' AND (prev_1 IS NULL OR prev_1 != 'skipped') THEN 1
        WHEN event_type = 'skipped' AND prev_1 = 'skipped'
             AND (prev_2 IS NULL OR prev_2 != 'skipped')                         THEN 2
        WHEN event_type = 'skipped' AND prev_1 = 'skipped' AND prev_2 = 'skipped'
             AND (prev_3 IS NULL OR prev_3 != 'skipped')                         THEN 3
        WHEN event_type = 'skipped' AND prev_1 = 'skipped'
             AND prev_2 = 'skipped' AND prev_3 = 'skipped'                       THEN 4
        ELSE NULL
    END                                     AS consecutive_skips,
    next_event = 'cancelled'                AS followed_by_churn,
    next_event = 'charged'                  AS followed_by_charge
FROM ordered_events
WHERE event_type = 'skipped'
