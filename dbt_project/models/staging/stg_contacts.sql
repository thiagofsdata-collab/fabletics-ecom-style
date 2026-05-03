-- stg_contacts.sql
-- Types and enriches the contacts table.
-- Re-derives contact_is_last via window function (the "modern way") alongside
-- the denormalized flag from raw — both are exposed so downstream models
-- can choose. The window-function version is more scalable for incremental loads.

WITH source AS (
    SELECT * FROM {{ source('raw', 'contacts') }}
),

ranked AS (
    SELECT
        contact_id,
        contact_user_id             AS user_id,
        contact_channel_id          AS channel_id,
        contact_timestamp           AS contacted_at,
        contact_is_last             AS is_last_raw,          -- client's denormalized flag
        contact_is_pre_registration AS is_pre_registration,
        ROW_NUMBER() OVER (
            PARTITION BY contact_user_id
            ORDER BY contact_timestamp DESC
        )                           AS recency_rank          -- 1 = most recent contact
    FROM source
)

SELECT
    contact_id,
    user_id,
    channel_id,
    contacted_at,
    is_pre_registration,
    is_last_raw,
    -- Derived flag: TRUE only for the most recent contact per user
    recency_rank = 1                AS is_last_derived
FROM ranked
