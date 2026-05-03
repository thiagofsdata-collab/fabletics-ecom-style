-- stg_informations.sql
WITH source AS (SELECT * FROM {{ source('raw', 'informations') }})
SELECT
    info_id,
    info_channel_id     AS channel_id,
    info_country_code   AS country_code,
    info_timestamp::DATE AS info_date,
    info_impressions    AS impressions,
    info_clicks         AS clicks,
    info_spend          AS spend,
    -- Click-through rate (safe divide)
    CASE WHEN info_impressions > 0
        THEN ROUND(info_clicks::NUMERIC / info_impressions * 100, 3)
    END                 AS ctr_pct
FROM source
