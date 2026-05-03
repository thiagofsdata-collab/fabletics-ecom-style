-- =============================================================================
-- 04_subscription.sql
-- The subscription engine. Event-sourced, not status-flagged.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- subscriptions
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS subscriptions CASCADE;

CREATE TABLE subscriptions (
    subscription_id INTEGER PRIMARY KEY,
    sub_user_id INTEGER NOT NULL UNIQUE REFERENCES users(user_id),
    sub_started_at TIMESTAMP NOT NULL,
    sub_cancelled_at TIMESTAMP,
    sub_acquisition_offer TEXT NOT NULL
        CHECK (sub_acquisition_offer IN ('first_outfit_24','standard_signup','win_back')),

    CONSTRAINT chk_cancel_after_start
        CHECK (sub_cancelled_at IS NULL OR sub_cancelled_at >= sub_started_at)
);

CREATE INDEX idx_subs_user ON subscriptions(sub_user_id);
CREATE INDEX idx_subs_started ON subscriptions(sub_started_at);
CREATE INDEX idx_subs_cancelled ON subscriptions(sub_cancelled_at) WHERE sub_cancelled_at IS NOT NULL;

COMMENT ON TABLE  subscriptions IS
  'One row per subscribed user. UNIQUE on user_id assumes no reactivation history '
  '(simplification documented in README).';
COMMENT ON COLUMN subscriptions.sub_acquisition_offer IS
  'Which offer the user signed up under. first_outfit_24 = the discounted '
  'promo cohort that drives most retention pain.';

-- -----------------------------------------------------------------------------
-- subscription_events
--
-- One row per (subscription, billing_month). Event-sourced state: instead of
-- a status flag we record what happened each cycle. Q5's skip-rate-to-churn
-- transition matrix is a window function over event_type.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS subscription_events CASCADE;

CREATE TABLE subscription_events (
    event_id BIGINT PRIMARY KEY,
    event_subscription_id INTEGER NOT NULL REFERENCES subscriptions(subscription_id),
    event_billing_month DATE NOT NULL,
    event_type TEXT NOT NULL
        CHECK (event_type IN ('skipped','charged','cancelled','reactivated')),
    event_timestamp TIMESTAMP NOT NULL,

    -- One event per sub per billing month. This is the canonical grain.
    CONSTRAINT uq_sub_month UNIQUE (event_subscription_id, event_billing_month)
);

CREATE INDEX idx_sub_events_sub_month ON subscription_events(event_subscription_id, event_billing_month);
CREATE INDEX idx_sub_events_month ON subscription_events(event_billing_month);
CREATE INDEX idx_sub_events_type ON subscription_events(event_type);

COMMENT ON TABLE  subscription_events IS
  'Monthly subscription state. Grain = one row per subscription per billing month. '
  'Powers cohort retention, skip-rate analysis, and churn transition matrices.';
COMMENT ON COLUMN subscription_events.event_billing_month IS
  'First-of-month date, e.g. 2024-09-01 = the September billing cycle.';

-- -----------------------------------------------------------------------------
-- credit_ledger
--
-- Each "charged" subscription event issues a credit. Credits are banked,
-- redeemed against a sale, or expire after 12 months. Redemption velocity
-- (issued_at -> redeemed_at) is a senior-coded subscription metric.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS credit_ledger CASCADE;

CREATE TABLE credit_ledger (
    credit_id BIGINT PRIMARY KEY,
    credit_subscription_id INTEGER NOT NULL REFERENCES subscriptions(subscription_id),
    credit_redeemed_sale_id INTEGER,         -- FK added after sales table exists
    credit_issued_at TIMESTAMP NOT NULL,
    credit_redeemed_at TIMESTAMP,
    credit_expired_at TIMESTAMP,
    credit_value NUMERIC(8,2) NOT NULL CHECK (credit_value > 0),
    credit_status TEXT NOT NULL
        CHECK (credit_status IN ('banked','redeemed','expired')),

    -- Status integrity: redeemed/expired must have the corresponding timestamp.
    CONSTRAINT chk_redeemed_consistency
        CHECK ((credit_status = 'redeemed') = (credit_redeemed_at IS NOT NULL)),
    CONSTRAINT chk_expired_consistency
        CHECK ((credit_status = 'expired') = (credit_expired_at  IS NOT NULL)),
    CONSTRAINT chk_banked_consistency
        CHECK ((credit_status = 'banked') = (credit_redeemed_at IS NULL AND credit_expired_at IS NULL)),
    CONSTRAINT chk_redemption_has_sale
        CHECK ((credit_status = 'redeemed') = (credit_redeemed_sale_id IS NOT NULL)),
    CONSTRAINT chk_redeem_after_issue
        CHECK (credit_redeemed_at IS NULL OR credit_redeemed_at >= credit_issued_at)
);

CREATE INDEX idx_credit_subscription ON credit_ledger(credit_subscription_id);
CREATE INDEX idx_credit_status ON credit_ledger(credit_status);
CREATE INDEX idx_credit_issued ON credit_ledger(credit_issued_at);
CREATE INDEX idx_credit_redeemed ON credit_ledger(credit_redeemed_at) WHERE credit_redeemed_at IS NOT NULL;

COMMENT ON TABLE  credit_ledger IS
  'Lifecycle of every VIP credit. Issued on charged events, then either redeemed '
  'against a sale or expired after 12 months. Models the deferred-revenue liability.';
COMMENT ON COLUMN credit_ledger.credit_status IS
  'banked = sitting unused, redeemed = applied to a sale, expired = 12m elapsed without redemption.';
