-- =============================================================================
-- 03_marketing.sql
-- Marketing activity. informations = anonymous aggregates, contacts = per-user.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- informations
--
-- Aggregates of impressions, clicks and (extended) spend per channel × country
-- × day. Anonymous — no user_id. Pre-registration touchpoints get attributed
-- to specific users in the contacts table at registration time.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS informations CASCADE;

CREATE TABLE informations (
    info_id BIGINT PRIMARY KEY,
    info_channel_id TEXT NOT NULL REFERENCES channels(channel_id),
    info_country_code TEXT NOT NULL REFERENCES countries(country_code),
    info_timestamp TIMESTAMP NOT NULL,
    info_impressions INTEGER NOT NULL CHECK (info_impressions >= 0),
    info_clicks INTEGER NOT NULL CHECK (info_clicks >= 0),
    info_spend NUMERIC(10,2) NOT NULL CHECK (info_spend >= 0),

    CONSTRAINT chk_clicks_le_impr CHECK (info_clicks <= info_impressions)
);

CREATE INDEX idx_info_channel_time ON informations(info_channel_id, info_timestamp);
CREATE INDEX idx_info_country ON informations(info_country_code);
CREATE INDEX idx_info_timestamp ON informations(info_timestamp);

COMMENT ON TABLE  informations IS
  'Daily aggregates of marketing impressions/clicks/spend by channel × country. '
  'Mirrors client DWH; spend is added (not in client schema) to enable CAC analysis.';
COMMENT ON COLUMN informations.info_spend IS
  'Marketing spend in country currency. Extension over client schema. In a real DWH this '
  'would come from a separate finance-reconciled feed; co-located here for query simplicity.';

-- -----------------------------------------------------------------------------
-- contacts
--
-- Per-user marketing touchpoints. Two types:
--   1. Pre-registration: created retroactively at registration from prior
--      anonymous clicks (contact_is_pre_registration = TRUE).
--   2. Post-registration: each tracked click after registration.
-- contact_is_last is denormalized for query convenience and is true for
-- exactly one contact per user at any point in time.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS contacts CASCADE;

CREATE TABLE contacts (
    contact_id BIGINT PRIMARY KEY,
    contact_user_id INTEGER NOT NULL REFERENCES users(user_id),
    contact_channel_id TEXT NOT NULL REFERENCES channels(channel_id),
    contact_timestamp TIMESTAMP NOT NULL,
    contact_is_last BOOLEAN NOT NULL,
    contact_is_pre_registration BOOLEAN NOT NULL
);

CREATE INDEX idx_contacts_user ON contacts(contact_user_id);
CREATE INDEX idx_contacts_channel ON contacts(contact_channel_id);
CREATE INDEX idx_contacts_timestamp ON contacts(contact_timestamp);
-- Partial index makes "find the latest contact per user" trivial.
CREATE INDEX idx_contacts_user_last ON contacts(contact_user_id) WHERE contact_is_last = TRUE;
-- Partial index for registration-channel attribution joins.
CREATE INDEX idx_contacts_user_prereg ON contacts(contact_user_id, contact_timestamp)
    WHERE contact_is_pre_registration = TRUE;

COMMENT ON TABLE  contacts IS
  'Per-user marketing touchpoints. Pre-reg rows are retroactively materialized '
  'from informations at registration time; post-reg rows are appended live.';
COMMENT ON COLUMN contacts.contact_is_last IS
  'Denormalized "latest contact" flag per client convention. Exactly one TRUE per user. '
  'A modern dbt approach would derive this with ROW_NUMBER() in staging — both are shown in the project.';
COMMENT ON COLUMN contacts.contact_is_pre_registration IS
  'TRUE if this click happened before the user registered. Enables clean separation '
  'between first-touch (registration channel) and last-click attribution.';
