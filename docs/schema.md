# Schema Briefing

## Layered design

```
raw schema          → source of truth (this DDL)
analytics schema    → dbt staging + marts (Phase 5)
```

## Tables in dependency order

1. `countries` — UK, DE, FR
2. `channels` — SEM, SEO, AFF, SOCP, SOCO, EMAIL, DIR, INFL
3. `users` — registered customers
4. `products` — catalog with category > class > subclass
5. `informations` — anonymous daily aggregates (impressions, clicks, spend)
6. `contacts` — per-user touchpoints (pre-reg + post-reg)
7. `subscriptions` — VIP membership records
8. `subscription_events` — monthly skip/charge/cancel events
9. `credit_ledger` — issued/redeemed/expired VIP credits
10. `sales` — order headers
11. `sale_items` — line items
12. `payments` — settlement records

## Why this shape

The first six tables (`countries`, `channels`, `users`, `informations`,
`contacts`, `sales`, `payments`) mirror the client's DWH structure exactly,
including their naming convention (`prefix_field`) and the
pre-reg/post-reg `contacts` materialization pattern.

The five subscription-specific tables (`subscriptions`, `subscription_events`,
`credit_ledger`, `products`, `sale_items`) are the extension layer that models
VIP mechanics: monthly skip-or-charge, credit issuance and redemption, and
the product hierarchy needed for category-driven LTV.

## Key design decisions

- **Event-sourced subscription state.** `subscription_events` records what
  happened each billing cycle rather than a single status flag. This is what
  enables the skip-rate-to-churn transition matrix in Q5.
- **Credit ledger as deferred-revenue model.** Every charged event issues
  a credit; redemption velocity (issued → redeemed) is a senior-coded metric.
- **`contact_is_pre_registration` flag.** Splits anonymous-aggregate clicks
  (retroactively attached at registration) from live post-registration
  clicks. Enables clean registration-channel attribution without ambiguity.
- **`info_spend` extension.** The client's `informations` table doesn't include
  spend; we add it because CAC analysis requires it. Documented as an extension
  rather than silently injected.
- **Item-level returns, not sale-level.** `sale_items.item_was_returned`
  preserves the realistic case of a customer returning 1 of 3 items.

## Cardinalities

| Table | Approximate rows |
|---|---|
| countries | 3 |
| channels | 8 |
| users | 50,000 |
| products | 800 |
| informations | ~26,000 |
| contacts | ~400,000 |
| subscriptions | 30,000 |
| subscription_events | ~360,000 |
| credit_ledger | ~120,000 |
| sales | 180,000 |
| sale_items | 450,000 |
| payments | 180,000 |

Total: ~1.8M rows. Runs fast on a laptop.
