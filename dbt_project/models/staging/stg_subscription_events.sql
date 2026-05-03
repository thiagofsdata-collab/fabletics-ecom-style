-- stg_subscription_events.sql
WITH source AS (SELECT * FROM {{ source('raw', 'subscription_events') }})
SELECT
    event_id,
    event_subscription_id   AS subscription_id,
    event_billing_month     AS billing_month,
    event_type,
    event_timestamp         AS event_at,
    -- Convenience booleans for mart aggregations
    event_type = 'skipped'      AS is_skip,
    event_type = 'charged'      AS is_charge,
    event_type = 'cancelled'    AS is_cancellation
FROM source
