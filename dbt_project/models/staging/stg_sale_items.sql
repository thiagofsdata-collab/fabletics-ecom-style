-- stg_sale_items.sql
-- Line items with pre-computed contribution margin per line.

WITH source AS (
    SELECT * FROM {{ source('raw', 'sale_items') }}
)

SELECT
    item_id,
    item_sale_id                                            AS sale_id,
    item_product_id                                         AS product_id,
    item_quantity                                           AS quantity,
    item_unit_price                                         AS unit_price,
    item_unit_cogs                                          AS unit_cogs,
    item_was_returned                                       AS was_returned,
    -- Revenue and margin, zeroed out for returned items
    CASE WHEN item_was_returned THEN 0
         ELSE item_quantity * item_unit_price END           AS line_revenue,
    CASE WHEN item_was_returned THEN 0
         ELSE item_quantity * (item_unit_price - item_unit_cogs) END
                                                            AS line_contribution
FROM source
