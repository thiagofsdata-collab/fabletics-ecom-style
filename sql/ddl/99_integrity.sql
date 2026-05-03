-- =============================================================================
-- 99_integrity.sql
-- Cross-table integrity checks expressed as views and trigger-friendly checks.
-- These are sanity checks for the synthetic-data generator. They do NOT enforce
-- application logic in production; they're guardrails for the project.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- View: data_quality_summary
-- Returns one row of metrics. After loading data, SELECT * to spot anything broken.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.data_quality_summary AS
SELECT
    -- Volumes
    (SELECT COUNT(*) FROM raw.users) AS users_total,
    (SELECT COUNT(*) FROM raw.subscriptions) AS subs_total,
    (SELECT COUNT(*) FROM raw.subscription_events) AS sub_events_total,
    (SELECT COUNT(*) FROM raw.credit_ledger) AS credits_total,
    (SELECT COUNT(*) FROM raw.sales) AS sales_total,
    (SELECT COUNT(*) FROM raw.sale_items) AS sale_items_total,
    (SELECT COUNT(*) FROM raw.payments) AS payments_total,
    (SELECT COUNT(*) FROM raw.contacts) AS contacts_total,
    (SELECT COUNT(*) FROM raw.informations) AS informations_total,

    -- contact_is_last must be TRUE for exactly one row per user with contacts
    (
        SELECT COUNT(*) FROM (
            SELECT contact_user_id, COUNT(*) FILTER (WHERE contact_is_last) AS n_last
            FROM raw.contacts
            GROUP BY contact_user_id
            HAVING COUNT(*) FILTER (WHERE contact_is_last) <> 1
        ) bad
    ) AS users_with_bad_is_last,

    -- Pre-reg contacts must precede registration
    (
        SELECT COUNT(*)
        FROM raw.contacts c
        JOIN raw.users u ON u.user_id = c.contact_user_id
        WHERE c.contact_is_pre_registration = TRUE
          AND c.contact_timestamp > u.user_registration_timestamp
    ) AS prereg_contacts_after_registration,

    -- Post-reg contacts must follow registration
    (
        SELECT COUNT(*)
        FROM raw.contacts c
        JOIN raw.users u ON u.user_id = c.contact_user_id
        WHERE c.contact_is_pre_registration = FALSE
          AND c.contact_timestamp < u.user_registration_timestamp
    ) AS postreg_contacts_before_registration,

    -- Subscriptions must start at or after user registration
    (
        SELECT COUNT(*)
        FROM raw.subscriptions s
        JOIN raw.users u ON u.user_id = s.sub_user_id
        WHERE s.sub_started_at < u.user_registration_timestamp
    ) AS subs_starting_before_registration,

    -- Every charged event should have a corresponding credit issued
    (
        SELECT COUNT(*)
        FROM raw.subscription_events e
        WHERE e.event_type = 'charged'
          AND NOT EXISTS (
              SELECT 1 FROM raw.credit_ledger c
              WHERE c.credit_subscription_id = e.event_subscription_id
                AND date_trunc('day', c.credit_issued_at) = date_trunc('day', e.event_timestamp)
          )
    ) AS charged_events_without_credit,

    -- Sale net should equal gross minus discount (also enforced by CHECK, this is a redundant smoke test)
    (
        SELECT COUNT(*) FROM raw.sales
        WHERE sale_net_amount <> sale_gross_amount - sale_discount_amount
    ) AS sales_with_arithmetic_mismatch
;

COMMENT ON VIEW analytics.data_quality_summary IS
  'Smoke-test view for the synthetic-data generator. All "bad" counts should be zero.';
