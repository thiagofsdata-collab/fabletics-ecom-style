-- stg_sales.sql
-- Order headers. Adds date parts and a clean sale_month grain.

WITH source AS (
    SELECT * FROM {{ source('raw', 'sales') }}
)

SELECT
    sale_id,
    sale_user_id                            AS user_id,
    sale_timestamp                          AS ordered_at,
    DATE_TRUNC('month', sale_timestamp)::DATE AS sale_month,
    sale_type,
    sale_country_code                       AS country_code,
    sale_gross_amount                       AS gross_amount,
    sale_discount_amount                    AS discount_amount,
    sale_net_amount                         AS net_amount,
    sale_used_credit                        AS used_credit,
    -- Convenience: was this a VIP transaction?
    sale_type IN ('first_purchase','credit_redemption','member_purchase')
                                            AS is_vip_sale
FROM source
