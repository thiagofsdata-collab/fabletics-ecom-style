-- =============================================================================
-- 01_lookups.sql
-- Static lookup tables. Seeded inline because they are small and stable.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- countries
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS countries CASCADE;

CREATE TABLE countries (
    country_code TEXT PRIMARY KEY,
    country_name TEXT NOT NULL,
    currency_code TEXT NOT NULL,
    vat_rate NUMERIC(4,3) NOT NULL CHECK (vat_rate BETWEEN 0 AND 1)
);

COMMENT ON TABLE  countries IS 'EU markets in scope. UK kept despite Brexit because ecom treats it as part of EU operations.';
COMMENT ON COLUMN countries.vat_rate IS 'Standard VAT rate. Used for net-of-tax revenue calculations in finance views.';

INSERT INTO countries (country_code, country_name, currency_code, vat_rate) VALUES
    ('UK', 'United Kingdom', 'GBP', 0.200),
    ('DE', 'Germany', 'EUR', 0.190),
    ('FR', 'France', 'EUR', 0.200);

-- -----------------------------------------------------------------------------
-- channels
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS channels CASCADE;

CREATE TABLE channels (
    channel_id TEXT PRIMARY KEY,
    channel_name TEXT NOT NULL UNIQUE,
    channel_type TEXT NOT NULL,
    is_paid BOOLEAN NOT NULL
);

COMMENT ON TABLE  channels IS 'Marketing channel lookup. channel_id is alphanumeric per the client DWH convention.';
COMMENT ON COLUMN channels.is_paid IS 'Drives the blended-vs-paid CAC distinction. Direct/email/organic = false.';

INSERT INTO channels (channel_id, channel_name, channel_type, is_paid) VALUES
    ('SEM', 'SEM', 'paid_search', TRUE),
    ('SEO', 'SEO', 'organic_search', FALSE),
    ('AFF', 'AFF', 'affiliate', TRUE),
    ('SOCP', 'SOCIAL_PAID', 'paid_social', TRUE),
    ('SOCO', 'SOCIAL_ORG', 'organic_social', FALSE),
    ('EMAIL','EMAIL', 'email', FALSE),
    ('DIR', 'DIRECT', 'direct', FALSE),
    ('INFL', 'INFLUENCER', 'influencer', TRUE);
