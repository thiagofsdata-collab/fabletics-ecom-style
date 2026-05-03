-- stg_credit_ledger.sql
WITH source AS (SELECT * FROM {{ source('raw', 'credit_ledger') }})
SELECT
    credit_id,
    credit_subscription_id                  AS subscription_id,
    credit_redeemed_sale_id                 AS redeemed_sale_id,
    credit_issued_at                        AS issued_at,
    credit_redeemed_at                      AS redeemed_at,
    credit_expired_at                       AS expired_at,
    credit_value                            AS value,
    credit_status                           AS status,
    -- Redemption velocity in days (NULL if not redeemed)
    CASE WHEN credit_status = 'redeemed'
        THEN EXTRACT(EPOCH FROM (credit_redeemed_at - credit_issued_at)) / 86400.0
    END                                     AS days_to_redemption
FROM source
