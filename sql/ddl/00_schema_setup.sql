-- =============================================================================
-- 00_schema_setup.sql
-- Database initialization. Idempotent.
-- =============================================================================

-- Two schemas: raw (synthetic source data, mirrors the client's DWH shape)
-- and analytics (where dbt marts will land). The dbt project uses both.
CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS analytics;

-- Optional extensions. pgcrypto and btree_gist are present in standard Postgres 16
-- distributions but absent from some minimal builds (e.g. embedded test instances).
-- We attempt to load them silently; the project doesn't strictly require either.
DO $$
BEGIN
    BEGIN
        CREATE EXTENSION IF NOT EXISTS pgcrypto;
    EXCEPTION WHEN feature_not_supported OR undefined_file THEN
        RAISE NOTICE 'pgcrypto extension not available — skipping (not required).';
    END;
    BEGIN
        CREATE EXTENSION IF NOT EXISTS btree_gist;
    EXCEPTION WHEN feature_not_supported OR undefined_file THEN
        RAISE NOTICE 'btree_gist extension not available — skipping (not required).';
    END;
END $$;

-- Set search path for the session
SET search_path TO raw, public;

COMMENT ON SCHEMA raw IS
  'Source-system mirror. Mimics the client DWH shape (users, contacts, '
  'informations, sales, payments, channels) plus subscription extensions.';

COMMENT ON SCHEMA analytics IS
  'dbt-managed. Staging and marts models built on top of raw.';
