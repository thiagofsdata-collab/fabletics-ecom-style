-- stg_payments.sql
WITH source AS (SELECT * FROM {{ source('raw', 'payments') }})
SELECT
    payment_id,
    pay_sale_id     AS sale_id,
    pay_timestamp   AS paid_at,
    pay_amount      AS amount,
    pay_method      AS method,
    pay_status      AS status,
    pay_status = 'success' AS is_successful
FROM source
