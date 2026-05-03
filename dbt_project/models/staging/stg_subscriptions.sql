-- stg_subscriptions.sql
WITH source AS (SELECT * FROM {{ source('raw', 'subscriptions') }})
SELECT
    subscription_id,
    sub_user_id             AS user_id,
    sub_started_at          AS started_at,
    sub_cancelled_at        AS cancelled_at,
    sub_acquisition_offer   AS acquisition_offer,
    sub_cancelled_at IS NULL AS is_active,
    CASE
        WHEN sub_cancelled_at IS NOT NULL
        THEN EXTRACT(EPOCH FROM (sub_cancelled_at - sub_started_at)) / 86400.0
    END                     AS days_active
FROM source
