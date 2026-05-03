-- stg_users.sql
-- Cleans and types the raw users table.
-- Adds a human-readable segment label used across all downstream marts.

WITH source AS (
    SELECT * FROM {{ source('raw', 'users') }}
)

SELECT
    user_id,
    user_city,
    user_country_code                               AS country_code,
    user_gender                                     AS gender,
    user_registration_timestamp                     AS registered_at,
    DATE_TRUNC('month', user_registration_timestamp)::DATE
                                                    AS cohort_month,
    user_acquisition_type                           AS acquisition_type,
    -- Simplified segment label for dashboard filters
    CASE
        WHEN user_acquisition_type = 'vip_promo' THEN 'VIP — Promo'
        WHEN user_acquisition_type = 'vip_new'   THEN 'VIP — Standard'
        ELSE 'Guest'
    END                                             AS customer_segment,
    -- Is this user a VIP? Convenience boolean.
    user_acquisition_type != 'guest'                AS is_vip
FROM source
