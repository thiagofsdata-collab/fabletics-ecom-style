-- stg_products.sql
WITH source AS (SELECT * FROM {{ source('raw', 'products') }})
SELECT
    product_id,
    product_sku                                             AS sku,
    product_category                                        AS category,
    product_class                                           AS class,
    product_subclass                                        AS subclass,
    product_retail_price                                    AS retail_price,
    product_member_price                                    AS member_price,
    product_cogs                                            AS cogs,
    -- Margin % at member price (the relevant price for VIP transactions)
    ROUND((product_member_price - product_cogs)
        / NULLIF(product_member_price, 0) * 100, 1)        AS member_margin_pct
FROM source
