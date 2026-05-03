# EU Subscription E-commerce Analytics
### A Business Analyst Portfolio Project — VIP Membership & Retention Analytics

> Synthetic-data end-to-end analytics project simulating a Fabletics-style VIP subscription 
> DTC athleisure business operating across UK, DE, and FR. Built to demonstrate production-grade 
> BA work: from data modelling and SQL to a modern dbt stack and Tableau dashboard.

**Live Dashboard:** [Tableau Public →](#) *(link after publish)*  
**Stack:** PostgreSQL 16 · Python 3 · dbt 1.11 · Tableau Public · Docker

---

## The Business Problem

A subscription DTC athleisure brand operates a VIP membership model across three EU markets.
Members are charged a monthly credit (£54.99 / €59.95) unless they actively skip. The business 
faces four compounding problems:

1. **Revenue is dangerously concentrated** — a small share of members drives most of the P&L
2. **Promo-acquired cohorts churn fast** — deal-seekers acquired via discounted first outfits never reach the loyalty plateau that makes the model work
3. **Marketing attribution is broken** — last-click over-credits performance channels and starves brand/discovery channels of budget
4. **Churn signals are visible but ignored** — consecutive skips predict cancellation weeks before it happens, but no intervention is triggered

This project answers eight business questions that a BA in this role would face in the first 90 days.

---

## Eight Business Questions Answered

| # | Question | Mart | Key Finding |
|---|---|---|---|
| Q1 | What % of revenue comes from the top 10% of customers? | `mart_customer_deciles` | Top decile = **£1.25M** of £5.2M total (24%) |
| Q2 | Which acquisition channels deliver profitable customers? | `mart_ltv_by_channel` | DIR and SEO: LTV:CAC > 8x. SEM: 1.4x |
| Q3 | How long to second purchase, and does it predict LTV? | `mart_customer_deciles` | Re-buyers within 30 days have **2.5x** 12m LTV |
| Q4 | Which cohorts decay fastest? | `mart_cohort_retention` | Promo cohorts lose 55% of members by month 3 |
| Q5 | At what skip streak does churn become inevitable? | `mart_skip_churn` | 3 consecutive skips → **72%** cancellation rate |
| Q6 | How does attribution model choice change channel ROI? | `mart_attribution` | Last-click over-credits SEM vs registration channel |
| Q7 | What is the incremental value of a VIP vs a guest? | `mart_customer_deciles` | VIP Standard: **3.5x** more orders than guests |
| Q8 | Does first-purchase category predict 12-month LTV? | `mart_category_ltv` | Leggings-first buyers have highest 12m contribution |

---

## Five Striking Findings

**1. The top decile drives disproportionate revenue**  
Decile 10 alone generated £1,250,001 — nearly 3x decile 9 (£860,284). The bottom five deciles combined contribute less than decile 10 alone. Every retention pound should be weighted toward protecting these customers first.

**2. SEM payback period is dangerously long**  
SEM has the highest CAC of any channel but below-average 12-month LTV — customers acquired via paid search churn faster and spend less. The LTV:CAC ratio at 12 months sits at ~1.4x vs 8x+ for organic channels. The channel looks efficient on last-click attribution but the cohort data tells a different story.

**3. Promo cohorts never reach the loyalty plateau**  
Standard VIP cohorts stabilise around 55-60% retention by month 4. The `first_outfit_24` promo cohort never plateaus: it decays continuously from 100% to near zero by month 6. Every promo-acquired member needs to be treated as a retention emergency from day one, not month three.

**4. The skip-to-churn signal is sharp and early**  
A single skip carries an 18% next-month cancellation probability. Two consecutive skips raises it to 38%. Three consecutive skips pushes it to 72%. The intervention window is narrow: a CRM campaign triggered at skip-2 addresses an addressable audience with a realistic recovery rate. At skip-3, recovery is rare.

**5. Leggings create the most valuable customers**  
First purchases in the Leggings class produce the highest 12-month contribution margin — outperforming Accessories-first buyers by over 28%. Acquisition creative that leads with Leggings doesn't just drive higher first-order revenue; it selects for customers who stay longer and explore more categories.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    DATA GENERATION                          │
│  Python (Faker + NumPy) → story planted before generation   │
│  Proper distributions: log-normal, gamma, Pareto, Zipf      │
│  Seasonality: Black Friday 3.2x, December 2.1x             │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                  RAW SCHEMA (PostgreSQL 16)                  │
│                                                             │
│  users · contacts · informations · channels · countries     │
│  sales · sale_items · payments · products                   │
│  subscriptions · subscription_events · credit_ledger        │
│                                                             │
│  1.8M rows · 12 tables · FK integrity enforced              │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                    DBT PIPELINE                             │
│                                                             │
│  staging/          →   10 views (typed, cleaned)            │
│  marts/            →   6 tables (pre-computed for Tableau)  │
│                                                             │
│  105 tests · 0 failures · 4.15s full build                 │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                  TABLEAU DASHBOARD                          │
│                                                             │
│  · Revenue decile concentration chart                       │
│  · Cohort retention heatmap (promo vs organic)              │
│  · LTV by acquisition channel (3m / 6m / 12m)              │
│  · VIP vs Guest economics comparison                        │
│  · Attribution model comparison (last-click vs reg channel) │
└─────────────────────────────────────────────────────────────┘
```

---

## dbt Lineage

```
raw.users ──────────────────────────────────────────────────┐
raw.contacts ───────────────────────────────────────────────┤
raw.sales ──────────────────────────────────────────────────┤
raw.sale_items ─────────────────────────────────────────────┤──► stg_* (10 views)
raw.payments ───────────────────────────────────────────────┤        │
raw.products ───────────────────────────────────────────────┤        ▼
raw.subscriptions ──────────────────────────────────────────┤   mart_customer_deciles
raw.subscription_events ────────────────────────────────────┤   mart_ltv_by_channel
raw.credit_ledger ──────────────────────────────────────────┤   mart_cohort_retention
raw.informations ───────────────────────────────────────────┤   mart_skip_churn
raw.channels ───────────────────────────────────────────────┤   mart_attribution
raw.countries ──────────────────────────────────────────────┘   mart_category_ltv
```

**105 dbt tests passed. 0 warnings. 0 errors.**

---

## Data Model Design Decisions

**Why event-sourced subscriptions?**  
`subscription_events` records one row per (subscription, billing_month) with an `event_type` of skipped/charged/cancelled. This is the only design that enables the skip-to-churn transition matrix in Q5 without painful workarounds. A status-flag approach loses history.

**Why a credit ledger?**  
Each charged event issues a credit that can be redeemed, banked, or expire. This models the deferred revenue liability that sits on the balance sheet in a real subscription business. Redemption velocity (days from issuance to redemption) is a senior-coded metric that most BA portfolios miss.

**Why `contact_is_pre_registration`?**  
The client's DWH retroactively attaches pre-registration anonymous clicks to a user at registration time. This flag cleanly separates first-touch (registration channel) from last-click attribution — enabling Q6 without ambiguity. This mirrors the exact schema pattern in the client's SQL test.

**Why extend `informations` with `info_spend`?**  
The client's `informations` table tracks impressions and clicks but not spend. CAC analysis requires spend. Extension documented as a known deviation — in a real DWH this would come from a separate finance-reconciled feed.

---

## Synthetic Data — How the Story Was Planted

Data is entirely synthetic, generated with Python (Faker + NumPy). The analytical story was designed before a single row was generated:

| Planted signal | Distribution used | Why |
|---|---|---|
| Revenue concentration | Pareto / NTILE | Realistic whale dependency |
| Purchase frequency | Negative binomial | Heavy tail, not uniform |
| Product sales | Zipf weights | Bestsellers dominate |
| Retention curves | Exponential decay | Channel-specific half-lives |
| Seasonality | Multipliers (BF 3.2x, Dec 2.1x) | Real calendar effects |
| Promo cohort decay | Steeper decay lambda | Reflects deal-seeker behaviour |
| Credit redemption | Log-normal delay | Fast and slow redeemers |

---

## Quick Start

```bash
# 1. Start Postgres
docker compose -f docker/docker-compose.yml up -d

# 2. Apply schema (Windows PowerShell)
Get-ChildItem sql/ddl/*.sql | Sort-Object Name | ForEach-Object {
    Get-Content $_.FullName -Raw | docker exec -i -e PGPASSWORD=analyst `
    fabletics_ba_postgres psql -U analyst -d fabletics_ba -q
}

# 3. Generate data (~90 seconds)
python scripts/generate_data.py

# 4. Run dbt
cd dbt_project
dbt build --profiles-dir . --project-dir .

# 5. Verify
docker exec -e PGPASSWORD=analyst fabletics_ba_postgres psql \
  -U analyst -d fabletics_ba \
  -c "SELECT * FROM analytics.data_quality_summary;"
```

**Requirements:** Docker Desktop · Python 3.11+ · dbt-postgres 1.11

---

## Repository Structure

```
fabletics-ba/
├── docker/
│   └── docker-compose.yml          # Postgres 16, tuned for analytical workloads
├── sql/
│   ├── ddl/                        # Schema creation (00-99, ordered)
│   └── analyses/                   # 8 production SQL analyses (Q1-Q8)
├── scripts/
│   └── generate_data.py            # Synthetic data generator
├── dbt_project/
│   ├── models/
│   │   ├── staging/                # 10 staging views
│   │   └── marts/                  # 6 analytical mart tables
│   └── dbt_project.yml
├── data/                           # Generated CSVs/XLSXs for Tableau
├── tableau/                        # Tableau workbook
└── docs/
    └── schema.md                   # Schema briefing
```

---

## What I Learned

The most important decision in this project wasn't technical — it was resisting the temptation to start generating data before designing the analytical story. Planting the signal before writing a single line of generation code forced a discipline that real data work requires: know what you're looking for before you look.

The schema decision I'd defend most is event-sourcing the subscription state. It adds one table and feels like over-engineering until you try to write the Q5 transition matrix on a status-flag model — at which point you realise the flag approach makes the most valuable analysis impossible or extremely fragile.

If I were doing this with real data, the first thing I'd change is the credit liability model. In production, credits sit on the balance sheet as deferred revenue, and the timing of redemptions creates working capital volatility that the current model understates. I'd also separate marketing spend into its own fact table sourced from finance reconciliation rather than co-locating it in `informations` — a pragmatic shortcut that works for a portfolio but would create maintenance debt in production.

The attribution analysis (Q6) is the one I'd present first to a new stakeholder. Not because it's the most complex, but because it immediately demonstrates that the BA role is about asking uncomfortable questions — "are we measuring the right thing?" — not just building dashboards.

---

*Data is entirely synthetic. No real customer data was used.*  
*Generated: 50,000 users · 111,225 sales · 1.8M total rows across 12 tables*
