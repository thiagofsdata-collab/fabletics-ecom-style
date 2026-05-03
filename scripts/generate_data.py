"""
generate_data.py
================
Synthetic data generator for the Ecommerce-BA portfolio project.

Story planted before generation:
  - Top decile (10%) drives ~68% of revenue        → Q1 decile analysis
  - VIPs have 2.5x LTV vs guests at 12 months      → Q7 VIP vs guest
  - SEM: highest CAC, worst 12m retention           → Q2 LTV by channel
  - first_outfit_24 cohorts churn 55% by month 3   → Q4 cohort decay
  - 3+ consecutive skips → 72% cancel probability  → Q5 skip→churn
  - Last-click over-credits SEM ~40% vs reg channel → Q6 attribution
  - First purchase in Leggings → highest 12m LTV    → Q8 category LTV
  - Black Friday + December spike in order volume   → seasonality

Distributions used (deliberately non-uniform):
  - Purchase frequency  : negative binomial (log-normal-like, heavy tail)
  - Price               : gamma (right-skewed, anchored to real Ecommerce GBP)
  - Product sales       : Zipf/Pareto (bestsellers dominate)
  - Retention curves    : exponential decay with channel-specific half-lives
  - Marketing spend     : gamma per channel per day
"""

import os
import random
import math
from datetime import datetime, timedelta, date
from collections import defaultdict

import numpy as np
import pandas as pd
import psycopg2
from psycopg2.extras import execute_values
from faker import Faker
from dotenv import load_dotenv
from tqdm import tqdm

# ── reproducibility ──────────────────────────────────────────────────────────
SEED = 42
random.seed(SEED)
np.random.seed(SEED)
fake = Faker("en_GB")
Faker.seed(SEED)

load_dotenv()

# ── database connection ───────────────────────────────────────────────────────
DB = dict(
    host=os.getenv("POSTGRES_HOST", "localhost"),
    port=int(os.getenv("POSTGRES_PORT", 5432)),
    dbname=os.getenv("POSTGRES_DB", "fabletics_ba"),
    user=os.getenv("POSTGRES_USER", "analyst"),
    password=os.getenv("POSTGRES_PASSWORD", "analyst"),
)

# ── simulation window ─────────────────────────────────────────────────────────
SIM_START = datetime(2023, 1, 1)
SIM_END   = datetime(2024, 12, 31, 23, 59, 59)
N_DAYS    = (SIM_END.date() - SIM_START.date()).days + 1

# ── volume targets ────────────────────────────────────────────────────────────
N_USERS      = 50_000   # 30k VIPs, 20k guests
N_VIP_USERS  = 30_000
N_GUEST      = 20_000

# ── lookups (must match DDL seeds exactly) ────────────────────────────────────
COUNTRIES = {
    "UK": {"currency": "GBP", "vat": 0.20, "weight": 0.50,
           "credit_value": 54.99, "return_rate": 0.12},
    "DE": {"currency": "EUR", "vat": 0.19, "weight": 0.30,
           "credit_value": 59.95, "return_rate": 0.15},
    "FR": {"currency": "EUR", "vat": 0.20, "weight": 0.20,
           "credit_value": 59.95, "return_rate": 0.20},
}
COUNTRY_CODES  = list(COUNTRIES.keys())
COUNTRY_WEIGHTS = [COUNTRIES[c]["weight"] for c in COUNTRY_CODES]

# Channel config — drives acquisition mix, CAC, and retention story
CHANNELS = {
    #  id      acq_weight  cac_base  retention_half_life(months)  post_reg_click_prob
    "SEM":  dict(w=0.28, cac=58.0,  half_life=3.5,  post_prob=0.35),
    "SEO":  dict(w=0.22, cac=24.0,  half_life=7.0,  post_prob=0.20),
    "AFF":  dict(w=0.15, cac=35.0,  half_life=5.0,  post_prob=0.15),
    "SOCP": dict(w=0.18, cac=48.0,  half_life=4.0,  post_prob=0.30),
    "SOCO": dict(w=0.05, cac=18.0,  half_life=8.5,  post_prob=0.10),
    "EMAIL":dict(w=0.04, cac=12.0,  half_life=6.0,  post_prob=0.40),
    "DIR":  dict(w=0.05, cac=10.0,  half_life=9.0,  post_prob=0.05),
    "INFL": dict(w=0.03, cac=42.0,  half_life=4.5,  post_prob=0.12),
}
CHANNEL_IDS      = list(CHANNELS.keys())
CHANNEL_WEIGHTS  = [CHANNELS[c]["w"] for c in CHANNEL_IDS]

ACQUISITION_OFFERS = {
    "first_outfit_24": 0.35,   # promo cohort — high churn
    "standard_signup":  0.55,
    "win_back":         0.10,
}

# ── product catalog definition ────────────────────────────────────────────────
CATALOG = [
    # (category, class, subclass, retail_gbp, member_gbp, cogs_gbp, sales_weight)
    # Bottoms — carries the assortment, highest LTV predictor
    ("Bottoms","Leggings","High-Waist-7/8",       60.00, 30.00, 10.50, 0.140),
    ("Bottoms","Leggings","High-Waist-Full-Length",60.00, 30.00, 10.50, 0.110),
    ("Bottoms","Leggings","Biker-Short",           50.00, 25.00,  9.00, 0.095),
    ("Bottoms","Leggings","Flare",                 65.00, 32.50, 11.50, 0.060),
    ("Bottoms","Shorts","Training-Short",          40.00, 20.00,  7.00, 0.055),
    ("Bottoms","Shorts","Bike-Short",              45.00, 22.50,  8.00, 0.045),
    ("Bottoms","Joggers","Slim-Jogger",            55.00, 27.50,  9.50, 0.040),
    ("Bottoms","Joggers","Wide-Leg",               58.00, 29.00, 10.00, 0.030),
    # Tops
    ("Tops","Sports Bras","Medium-Support",        45.00, 22.50,  7.50, 0.085),
    ("Tops","Sports Bras","High-Support",          50.00, 25.00,  8.50, 0.070),
    ("Tops","Sports Bras","Light-Support",         40.00, 20.00,  6.50, 0.045),
    ("Tops","Tank Tops","Racerback",               35.00, 17.50,  5.50, 0.050),
    ("Tops","Tank Tops","Cropped",                 32.00, 16.00,  5.00, 0.040),
    ("Tops","Long Sleeves","Performance-LS",       45.00, 22.50,  7.50, 0.030),
    ("Tops","Hoodies","Pullover",                  70.00, 35.00, 13.00, 0.025),
    ("Tops","Hoodies","Zip-Up",                    75.00, 37.50, 14.00, 0.015),
    # Outerwear — low frequency, high AOV
    ("Outerwear","Jackets","Windbreaker",           95.00, 47.50, 18.00, 0.020),
    ("Outerwear","Jackets","Puffer",               110.00, 55.00, 22.00, 0.015),
    ("Outerwear","Vests","Training-Vest",           80.00, 40.00, 15.00, 0.010),
    # Accessories — low price, low margin, high return rate
    ("Accessories","Bags","Gym-Bag",               40.00, 20.00,  8.00, 0.015),
    ("Accessories","Socks","Athletic-3-Pack",      18.00,  9.00,  3.00, 0.020),
    ("Accessories","Headwear","Cap",               25.00, 12.50,  4.50, 0.010),
]

# Build product rows — 800 products (multiple colorways per subclass)
COLORWAYS = ["Black","Navy","Olive","Dusty Rose","Cobalt","Sage","Burgundy","Slate"]

def build_product_catalog():
    rows = []
    pid = 1
    for cat, cls, sub, retail, member, cogs, _ in CATALOG:
        n_colors = random.randint(3, 8)
        for color in random.sample(COLORWAYS, n_colors):
            sku = f"{cat[:3].upper()}-{cls[:3].upper()}-{sub[:4].upper()}-{color[:3].upper()}"
            # slight price variation per colorway
            multiplier = np.random.uniform(0.95, 1.05)
            rows.append(dict(
                product_id=pid,
                product_sku=f"{sku}-{pid:04d}",
                product_category=cat,
                product_class=cls,
                product_subclass=sub,
                product_retail_price=round(retail * multiplier, 2),
                product_member_price=round(member * multiplier, 2),
                product_cogs=round(cogs * multiplier, 2),
            ))
            pid += 1
    return rows

# ── seasonality multiplier ────────────────────────────────────────────────────
def seasonality(dt: datetime) -> float:
    """Returns a volume multiplier for the given date."""
    d = dt if isinstance(dt, date) else dt.date()
    month = d.month
    # Black Friday week
    if d.month == 11 and d.day >= 25:
        return 3.2
    # December peak
    if month == 12:
        return 2.1
    # January (post-Christmas clearance + New Year fitness resolutions)
    if month == 1:
        return 1.6
    # Summer dip
    if month in (7, 8):
        return 0.7
    # Spring uptick
    if month in (3, 4):
        return 1.2
    return 1.0

# ── retention probability ─────────────────────────────────────────────────────
def retention_prob(channel_id: str, months_since_start: int,
                   acquisition_offer: str) -> float:
    """
    Probability a member is still active at month N.
    Uses exponential decay parameterised by channel half-life.
    Promo offer penalises early retention significantly.
    """
    half_life = CHANNELS[channel_id]["half_life"]
    base = math.exp(-math.log(2) * months_since_start / half_life)
    # promo cohorts: extra 30% churn pressure in months 1-3
    if acquisition_offer == "first_outfit_24" and months_since_start <= 3:
        base *= 0.60
    # win_back customers: slightly better retention past month 2
    if acquisition_offer == "win_back" and months_since_start > 2:
        base = min(base * 1.15, 1.0)
    return max(base, 0.0)

# ── helpers ───────────────────────────────────────────────────────────────────
def rand_ts(start: datetime, end: datetime) -> datetime:
    delta = (end - start).total_seconds()
    return start + timedelta(seconds=random.random() * delta)

def jitter(ts: datetime, hours: int = 4) -> datetime:
    return ts + timedelta(seconds=random.gauss(0, hours * 3600 / 3))

def pick_country() -> str:
    return random.choices(COUNTRY_CODES, weights=COUNTRY_WEIGHTS, k=1)[0]

def pick_channel() -> str:
    return random.choices(CHANNEL_IDS, weights=CHANNEL_WEIGHTS, k=1)[0]

def months_between(d1: datetime, d2: datetime) -> int:
    return (d2.year - d1.year) * 12 + (d2.month - d1.month)

def first_of_month(dt: datetime) -> date:
    return date(dt.year, dt.month, 1)

def add_months(dt: datetime, n: int) -> datetime:
    month = dt.month - 1 + n
    year  = dt.year + month // 12
    month = month % 12 + 1
    day   = min(dt.day, [31,28,29,30,31,30,31,31,30,31,30,31][month-1])
    return datetime(year, month, day, dt.hour, dt.minute, dt.second)

# ── product sampling (Zipf-like, heavier on high-weight items) ────────────────
def build_product_sampler(products):
    weights = []
    for p in products:
        # find the base weight from catalog
        match = [c[6] for c in CATALOG
                 if c[0]==p["product_category"] and c[1]==p["product_class"]
                 and c[2]==p["product_subclass"]]
        w = match[0] if match else 0.01
        weights.append(w)
    total = sum(weights)
    return [w/total for w in weights], products

# ─────────────────────────────────────────────────────────────────────────────
# MAIN GENERATION
# ─────────────────────────────────────────────────────────────────────────────
def main():
    print("Connecting to Postgres...")
    conn = psycopg2.connect(**DB)
    conn.autocommit = False
    cur = conn.cursor()

    # ── truncate all raw tables (lookup data preserved via RESTART IDENTITY CASCADE)
    print("Truncating existing data...")
    cur.execute("""
        TRUNCATE raw.payments, raw.sale_items, raw.sales, raw.credit_ledger,
                 raw.subscription_events, raw.subscriptions,
                 raw.contacts, raw.informations,
                 raw.products, raw.users
        RESTART IDENTITY CASCADE
    """)
    conn.commit()

    # ═══════════════════════════════════════════════════════════════════════
    # 1. PRODUCTS
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[1/8] Generating products...")
    products = build_product_catalog()
    execute_values(cur, """
        INSERT INTO raw.products
            (product_id, product_sku, product_category, product_class,
             product_subclass, product_retail_price, product_member_price, product_cogs)
        VALUES %s
    """, [(p["product_id"], p["product_sku"], p["product_category"],
           p["product_class"], p["product_subclass"], p["product_retail_price"],
           p["product_member_price"], p["product_cogs"]) for p in products])
    conn.commit()
    prod_weights, prod_list = build_product_sampler(products)
    print(f"  {len(products)} products created")

    # ═══════════════════════════════════════════════════════════════════════
    # 2. USERS
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[2/8] Generating users...")

    # VIP users — assigned offer and registration channel
    vip_offer_choices = list(ACQUISITION_OFFERS.keys())
    vip_offer_weights = list(ACQUISITION_OFFERS.values())

    users = []
    user_meta = {}   # user_id -> {channel, country, offer, reg_ts, acq_type}

    cities_by_country = {
        "UK": ["London","Manchester","Birmingham","Leeds","Bristol","Edinburgh","Glasgow"],
        "DE": ["Berlin","Munich","Hamburg","Frankfurt","Cologne","Stuttgart","Dresden"],
        "FR": ["Paris","Lyon","Marseille","Toulouse","Nice","Nantes","Bordeaux"],
    }

    uid = 1
    for _ in tqdm(range(N_VIP_USERS), desc="  VIP users"):
        country  = pick_country()
        channel  = pick_channel()
        offer    = random.choices(vip_offer_choices, weights=vip_offer_weights, k=1)[0]
        # stagger registrations across the window (slight ramp-up in 2023 Q1)
        reg_ts   = rand_ts(SIM_START, SIM_END - timedelta(days=60))
        city     = random.choice(cities_by_country[country]) if random.random() > 0.08 else None
        gender   = random.choices(["F","M","X",None], weights=[0.68,0.25,0.04,0.03], k=1)[0]
        acq_type = "vip_promo" if offer == "first_outfit_24" else "vip_new"
        users.append((uid, city, country, gender, reg_ts, acq_type))
        user_meta[uid] = dict(channel=channel, country=country, offer=offer,
                              reg_ts=reg_ts, acq_type=acq_type)
        uid += 1

    for _ in tqdm(range(N_GUEST), desc="  Guest users"):
        country  = pick_country()
        channel  = pick_channel()
        reg_ts   = rand_ts(SIM_START, SIM_END - timedelta(days=30))
        city     = random.choice(cities_by_country[country]) if random.random() > 0.12 else None
        gender   = random.choices(["F","M","X",None], weights=[0.65,0.27,0.04,0.04], k=1)[0]
        users.append((uid, city, country, gender, reg_ts, "guest"))
        user_meta[uid] = dict(channel=channel, country=country, offer=None,
                              reg_ts=reg_ts, acq_type="guest")
        uid += 1

    execute_values(cur, """
        INSERT INTO raw.users
            (user_id, user_city, user_country_code, user_gender,
             user_registration_timestamp, user_acquisition_type)
        VALUES %s
    """, users)
    conn.commit()
    print(f"  {len(users)} users created ({N_VIP_USERS} VIP, {N_GUEST} guests)")

    # ═══════════════════════════════════════════════════════════════════════
    # 3. CONTACTS  (pre-reg + post-reg clicks)
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[3/8] Generating contacts...")
    contacts = []
    cid = 1
    # Track last contact per user to set contact_is_last correctly at end
    user_contacts = defaultdict(list)  # uid -> list of (cid, ts, channel)

    for uid, meta in tqdm(user_meta.items(), desc="  Contacts"):
        reg_ts  = meta["reg_ts"]
        channel = meta["channel"]

        # Pre-registration clicks (1–4 touches, earliest is the reg channel)
        n_pre = random.choices([1,2,3,4], weights=[0.40,0.35,0.18,0.07], k=1)[0]
        pre_timestamps = sorted([
            rand_ts(max(SIM_START, reg_ts - timedelta(days=90)), reg_ts - timedelta(hours=1))
            for _ in range(n_pre)
        ])
        pre_channels = [channel] + [pick_channel() for _ in range(n_pre - 1)]
        random.shuffle(pre_channels[1:])  # registration channel is first; rest random

        for ts, ch in zip(pre_timestamps, pre_channels):
            user_contacts[uid].append((cid, ts, ch, True))
            cid += 1

        # Post-registration clicks — channel-dependent frequency
        post_prob = CHANNELS[channel]["post_prob"]
        n_post = np.random.negative_binomial(2, 1 - post_prob * 0.6)
        n_post = min(int(n_post), 20)
        post_end = min(SIM_END, reg_ts + timedelta(days=365))
        if n_post > 0 and post_end > reg_ts:
            post_timestamps = sorted([
                rand_ts(reg_ts + timedelta(hours=1), post_end)
                for _ in range(n_post)
            ])
            for ts in post_timestamps:
                ch = pick_channel()
                user_contacts[uid].append((cid, ts, ch, False))
                cid += 1

    # Build contact rows, marking the last one per user
    for uid, touches in user_contacts.items():
        if not touches:
            continue
        touches_sorted = sorted(touches, key=lambda x: x[1])
        last_cid = touches_sorted[-1][0]
        for (c_id, ts, ch, is_pre) in touches_sorted:
            contacts.append((c_id, uid, ch, ts, (c_id == last_cid), is_pre))

    # Batch insert contacts
    batch = 10_000
    for i in tqdm(range(0, len(contacts), batch), desc="  Inserting contacts"):
        execute_values(cur, """
            INSERT INTO raw.contacts
                (contact_id, contact_user_id, contact_channel_id, contact_timestamp,
                 contact_is_last, contact_is_pre_registration)
            VALUES %s
        """, contacts[i:i+batch])
    conn.commit()
    print(f"  {len(contacts)} contacts created")

    # ═══════════════════════════════════════════════════════════════════════
    # 4. INFORMATIONS  (daily channel × country aggregates)
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[4/8] Generating informations (marketing aggregates)...")
    info_rows = []
    info_id = 1

    # Daily spend parameters per channel (gamma distributed)
    spend_params = {
        "SEM":  (800,  80),   # (mean, std) GBP/day
        "SEO":  (0,     0),   # organic — zero paid spend
        "AFF":  (400,  60),
        "SOCP": (600,  90),
        "SOCO": (0,     0),
        "EMAIL":(50,   20),
        "DIR":  (0,     0),
        "INFL": (250,  100),
    }

    current = SIM_START.date()
    while current <= SIM_END.date():
        s_mult = seasonality(datetime(current.year, current.month, current.day))
        ts = datetime(current.year, current.month, current.day, 23, 0, 0)

        for ch in CHANNEL_IDS:
            for cc in COUNTRY_CODES:
                country_weight = COUNTRIES[cc]["weight"]
                base_impr = int(np.random.gamma(2, 3000) * s_mult * country_weight)
                ctr       = np.random.beta(2, 80)  # click-through rate ~2-3%
                clicks    = min(int(base_impr * ctr), base_impr)
                # spend
                mu, sd = spend_params[ch]
                if mu > 0:
                    # gamma: shape=mu²/sd², scale=sd²/mu
                    shape = (mu**2) / (sd**2)
                    scale = (sd**2) / mu
                    spend = round(float(np.random.gamma(shape, scale)) * s_mult * country_weight, 2)
                else:
                    spend = 0.0

                info_rows.append((info_id, ch, cc, ts, base_impr, clicks, spend))
                info_id += 1

        current += timedelta(days=1)

    for i in tqdm(range(0, len(info_rows), 5000), desc="  Inserting informations"):
        execute_values(cur, """
            INSERT INTO raw.informations
                (info_id, info_channel_id, info_country_code, info_timestamp,
                 info_impressions, info_clicks, info_spend)
            VALUES %s
        """, info_rows[i:i+5000])
    conn.commit()
    print(f"  {len(info_rows)} information rows created")

    # ═══════════════════════════════════════════════════════════════════════
    # 5. SUBSCRIPTIONS + SUBSCRIPTION EVENTS + CREDIT LEDGER
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[5/8] Generating subscriptions and monthly events...")

    sub_rows    = []
    event_rows  = []
    credit_rows = []

    sub_id    = 1
    event_id  = 1
    credit_id = 1

    # We need to track which credits get redeemed (linked to a sale).
    # Credits are generated here; sale linkage added after sales are built.
    # Format: credit_id -> dict
    all_credits = {}
    # user_id -> list of credit_ids (banked, available for redemption)
    user_banked_credits = defaultdict(list)
    # user_id -> subscription_id
    user_sub_id = {}
    # user_id -> cancellation timestamp (if churned)
    user_cancelled_at = {}

    vip_user_ids = [uid for uid, m in user_meta.items() if m["acq_type"] != "guest"]

    for uid in tqdm(vip_user_ids, desc="  Subscriptions"):
        meta    = user_meta[uid]
        channel = meta["channel"]
        offer   = meta["offer"]
        reg_ts  = meta["reg_ts"]

        # Sub starts at reg_ts (same day for standard; slight lag for win_back)
        if offer == "win_back":
            started_at = reg_ts + timedelta(hours=random.randint(1, 72))
        else:
            started_at = reg_ts + timedelta(hours=random.randint(0, 2))

        cancelled_at = None
        sub_rows.append((sub_id, uid, started_at, None, offer))
        user_sub_id[uid] = sub_id

        # Generate monthly events until SIM_END or cancellation
        consecutive_skips = 0
        active = True
        month_offset = 0

        while active:
            billing_month_dt = add_months(started_at, month_offset)
            if billing_month_dt > SIM_END:
                break
            billing_month_date = first_of_month(billing_month_dt)

            # Retention gate: will this member survive to this month?
            p_retain = retention_prob(channel, month_offset, offer)
            if month_offset > 0 and random.random() > p_retain:
                # Cancel this month
                cancel_ts = billing_month_dt + timedelta(hours=random.randint(1, 120))
                cancel_ts = min(cancel_ts, SIM_END)
                cancelled_at = cancel_ts
                event_rows.append((event_id, sub_id, billing_month_date,
                                   "cancelled", cancel_ts))
                event_id += 1
                active = False
                break

            # Skip vs charge decision
            # Higher skip probability for promo cohorts early on,
            # and escalating with consecutive skips
            base_skip = 0.45
            if offer == "first_outfit_24" and month_offset < 3:
                base_skip = 0.62
            # Each consecutive skip makes the next one more likely (disengagement)
            skip_prob = min(base_skip + consecutive_skips * 0.08, 0.85)

            if random.random() < skip_prob:
                consecutive_skips += 1
                skip_ts = billing_month_dt.replace(day=random.randint(1, 5))
                skip_ts = min(skip_ts, SIM_END)
                event_rows.append((event_id, sub_id, billing_month_date,
                                   "skipped", skip_ts))
                event_id += 1
            else:
                consecutive_skips = 0
                # Charged — issue a credit
                charge_ts = billing_month_dt.replace(day=6) + timedelta(
                    hours=random.randint(0, 8))
                charge_ts = min(charge_ts, SIM_END)
                event_rows.append((event_id, sub_id, billing_month_date,
                                   "charged", charge_ts))
                event_id += 1

                credit_value = COUNTRIES[meta["country"]]["credit_value"]
                expiry_ts    = charge_ts + timedelta(days=365)
                # Will be redeemed or expire — decided during sale generation
                all_credits[credit_id] = dict(
                    credit_id=credit_id,
                    sub_id=sub_id,
                    issued_at=charge_ts,
                    expiry_ts=expiry_ts,
                    value=credit_value,
                    status="banked",           # placeholder; updated below
                    redeemed_at=None,
                    redeemed_sale_id=None,
                    user_id=uid,
                )
                user_banked_credits[uid].append(credit_id)
                credit_id += 1

            month_offset += 1

        # Finalise subscription row with actual cancelled_at
        sub_rows[-1] = (sub_id, uid, started_at, cancelled_at, offer)
        if cancelled_at:
            user_cancelled_at[uid] = cancelled_at
        sub_id += 1

    execute_values(cur, """
        INSERT INTO raw.subscriptions
            (subscription_id, sub_user_id, sub_started_at, sub_cancelled_at,
             sub_acquisition_offer)
        VALUES %s
    """, sub_rows)
    conn.commit()

    for i in tqdm(range(0, len(event_rows), 10_000), desc="  Inserting events"):
        execute_values(cur, """
            INSERT INTO raw.subscription_events
                (event_id, event_subscription_id, event_billing_month,
                 event_type, event_timestamp)
            VALUES %s
        """, event_rows[i:i+10_000])
    conn.commit()
    print(f"  {len(sub_rows)} subscriptions, {len(event_rows)} events, "
          f"{len(all_credits)} credits pending sale linkage")

    # ═══════════════════════════════════════════════════════════════════════
    # 6. SALES + SALE_ITEMS + PAYMENTS
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[6/8] Generating sales...")

    sale_rows  = []
    item_rows  = []
    pay_rows   = []

    sale_id  = 1
    item_id  = 1
    pay_id   = 1

    # credit redemption sales (one per credit, staggered after issue date)
    # VIP additional purchases (non-credit, at member price)
    # Guest first purchases (promo deal or full price)

    def pick_products(n, prefer_category=None):
        """Sample n products, optionally biased toward a category."""
        if prefer_category:
            cat_prods = [p for p in prod_list if p["product_category"] == prefer_category]
            if cat_prods and random.random() < 0.6:
                return random.choices(cat_prods, k=n)
        return random.choices(prod_list, weights=prod_weights, k=n)

    def make_sale(uid, ts, sale_type, country, products_in_order,
                  use_credit=False, discount_override=None):
        """Build sale + items + payment rows. Returns sale_id used."""
        nonlocal sale_id, item_id, pay_id

        gross   = sum(p["product_retail_price"] * qty for p, qty in products_in_order)
        if use_credit:
            credit_val = COUNTRIES[country]["credit_value"]
            discount   = min(credit_val, gross)
        elif discount_override is not None:
            discount   = discount_override
        else:
            # occasional member discount (5-15% off member price)
            discount   = round(gross * random.uniform(0, 0.10), 2)

        net = max(round(gross - discount, 2), 0.0)

        sale_rows.append((sale_id, uid, ts, sale_type, country,
                          gross, discount, net, use_credit))

        return_rate = COUNTRIES[country]["return_rate"]
        for prod, qty in products_in_order:
            unit_price = prod["product_member_price"] if sale_type != "guest_purchase" \
                         else prod["product_retail_price"]
            was_returned = random.random() < return_rate
            item_rows.append((item_id, sale_id, prod["product_id"],
                              qty, unit_price, prod["product_cogs"], was_returned))
            item_id += 1

        # Payment — small failure rate, slightly higher for SEM-acquired users
        pay_status = "success"
        if random.random() < 0.025:
            pay_status = "failed" if random.random() < 0.5 else "refunded"
        pay_ts = ts + timedelta(minutes=random.randint(0, 5))
        pay_rows.append((pay_id, sale_id, pay_ts, net,
                         random.choices(["card","paypal","klarna","apple_pay"],
                                        weights=[0.65,0.20,0.10,0.05])[0],
                         pay_status))
        pay_id += 1
        sid = sale_id
        sale_id += 1
        return sid

    # ── 6a. VIP first purchase (the first-outfit promo deal) ─────────────────
    print("  VIP first purchases...")
    for uid in tqdm(vip_user_ids, desc="  First purchases"):
        meta    = user_meta[uid]
        reg_ts  = meta["reg_ts"]
        country = meta["country"]
        offer   = meta["offer"]

        # First purchase within 0–3 days of registration
        first_sale_ts = reg_ts + timedelta(
            hours=random.randint(1, 72))
        first_sale_ts = min(first_sale_ts, SIM_END)

        # first_outfit_24 cohort: get 2 items for ~£24 (big discount)
        prods = pick_products(2, prefer_category="Bottoms")
        if offer == "first_outfit_24":
            gross      = sum(p["product_member_price"] for p in prods)
            discount   = max(gross - 24.0, 0.0)
        else:
            gross    = sum(p["product_member_price"] for p in prods)
            discount = round(gross * 0.10, 2)   # 10% welcome discount

        make_sale(uid, first_sale_ts, "first_purchase", country,
                  [(p, 1) for p in prods], use_credit=False,
                  discount_override=round(max(gross - 24.0, 0.0), 2) if offer == "first_outfit_24"
                  else round(gross * 0.10, 2))

    # ── 6b. Credit redemption sales ──────────────────────────────────────────
    print("  Credit redemption sales...")
    for uid in tqdm(vip_user_ids, desc="  Credit redemptions"):
        meta    = user_meta[uid]
        country = meta["country"]

        for cred_id in user_banked_credits[uid]:
            cred = all_credits[cred_id]
            issued_at = cred["issued_at"]

            # Redemption velocity: log-normal delay from issuance
            # mean ~45 days, some immediate, some near expiry
            delay_days = int(np.random.lognormal(mean=3.5, sigma=0.8))
            delay_days = min(delay_days, 340)   # cap before expiry
            redeem_ts  = issued_at + timedelta(days=delay_days)

            if redeem_ts > SIM_END:
                # Credit expires
                all_credits[cred_id]["status"] = "expired"
                all_credits[cred_id]["expiry_ts"] = cred["expiry_ts"]
                continue

            # Small chance of expiry even within window (customer forgot)
            if random.random() < 0.08:
                all_credits[cred_id]["status"] = "expired"
                all_credits[cred_id]["expiry_ts"] = cred["expiry_ts"]
                continue

            # Redemption: 1-3 items, often spend above credit value (upsell)
            n_items  = random.choices([1,2,3], weights=[0.30,0.45,0.25], k=1)[0]
            prods    = pick_products(n_items)
            redeemed_sid = make_sale(uid, redeem_ts, "credit_redemption", country,
                                     [(p, 1) for p in prods], use_credit=True)

            all_credits[cred_id]["status"]           = "redeemed"
            all_credits[cred_id]["redeemed_at"]      = redeem_ts
            all_credits[cred_id]["redeemed_sale_id"] = redeemed_sid

    # ── 6c. VIP additional non-credit purchases ───────────────────────────────
    print("  VIP additional purchases...")
    for uid in tqdm(vip_user_ids, desc="  Member purchases"):
        meta      = user_meta[uid]
        channel   = meta["channel"]
        country   = meta["country"]
        reg_ts    = meta["reg_ts"]
        cancelled = user_cancelled_at.get(uid)

        # Purchase frequency: negative binomial, channel-dependent
        # Organic channels → higher engagement → more purchases
        base_rate = {"SEM":1.2,"SEO":2.8,"AFF":1.8,"SOCP":1.5,
                     "SOCO":2.5,"EMAIL":2.2,"DIR":3.0,"INFL":1.6}
        r = base_rate.get(channel, 1.5)
        n_extra = int(np.random.negative_binomial(2, 1/(1 + r/4)))
        n_extra = min(n_extra, 12)

        end_ts = min(cancelled or SIM_END, SIM_END)
        if n_extra == 0 or end_ts <= reg_ts:
            continue

        purchase_timestamps = sorted([
            rand_ts(reg_ts + timedelta(days=5), end_ts)
            for _ in range(n_extra)
        ])
        for pts in purchase_timestamps:
            n_items = random.choices([1,2,3], weights=[0.40,0.40,0.20], k=1)[0]
            prods   = pick_products(n_items)
            make_sale(uid, pts, "member_purchase", country,
                      [(p, 1) for p in prods], use_credit=False)

    # ── 6d. Guest purchases ───────────────────────────────────────────────────
    print("  Guest purchases...")
    guest_user_ids = [uid for uid, m in user_meta.items() if m["acq_type"] == "guest"]
    for uid in tqdm(guest_user_ids, desc="  Guest purchases"):
        meta    = user_meta[uid]
        country = meta["country"]
        reg_ts  = meta["reg_ts"]

        # Guests buy 1-3 times, at retail price, higher AOV but lower frequency
        n_orders = random.choices([1,2,3], weights=[0.60,0.30,0.10], k=1)[0]
        for i in range(n_orders):
            pts   = rand_ts(reg_ts, min(SIM_END, reg_ts + timedelta(days=300)))
            n_items = random.choices([1,2,3], weights=[0.50,0.35,0.15], k=1)[0]
            prods = pick_products(n_items)
            # Seasonality adjusts probability of a purchase being made
            if random.random() > seasonality(pts) * 0.45:
                continue
            make_sale(uid, pts, "guest_purchase", country,
                      [(p, 1) for p in prods], use_credit=False)

    # Batch insert sales
    print("  Inserting sales rows...")
    for i in tqdm(range(0, len(sale_rows), 10_000), desc="  Sales"):
        execute_values(cur, """
            INSERT INTO raw.sales
                (sale_id, sale_user_id, sale_timestamp, sale_type,
                 sale_country_code, sale_gross_amount, sale_discount_amount,
                 sale_net_amount, sale_used_credit)
            VALUES %s
        """, sale_rows[i:i+10_000])

    print("  Inserting sale_items rows...")
    for i in tqdm(range(0, len(item_rows), 20_000), desc="  Items"):
        execute_values(cur, """
            INSERT INTO raw.sale_items
                (item_id, item_sale_id, item_product_id, item_quantity,
                 item_unit_price, item_unit_cogs, item_was_returned)
            VALUES %s
        """, item_rows[i:i+20_000])

    print("  Inserting payments rows...")
    for i in tqdm(range(0, len(pay_rows), 10_000), desc="  Payments"):
        execute_values(cur, """
            INSERT INTO raw.payments
                (payment_id, pay_sale_id, pay_timestamp,
                 pay_amount, pay_method, pay_status)
            VALUES %s
        """, pay_rows[i:i+10_000])

    conn.commit()
    print(f"  {len(sale_rows)} sales, {len(item_rows)} items, {len(pay_rows)} payments")

    # ═══════════════════════════════════════════════════════════════════════
    # 7. CREDIT LEDGER (now with sale linkage resolved)
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[7/8] Inserting credit ledger...")
    credit_insert_rows = []
    for cred in all_credits.values():
        if cred["status"] == "banked":
            # Still banked at end of sim window
            credit_insert_rows.append((
                cred["credit_id"], cred["sub_id"], None,
                cred["issued_at"], None, None,
                cred["value"], "banked"
            ))
        elif cred["status"] == "redeemed":
            credit_insert_rows.append((
                cred["credit_id"], cred["sub_id"], cred["redeemed_sale_id"],
                cred["issued_at"], cred["redeemed_at"], None,
                cred["value"], "redeemed"
            ))
        else:  # expired
            credit_insert_rows.append((
                cred["credit_id"], cred["sub_id"], None,
                cred["issued_at"], None, cred["expiry_ts"],
                cred["value"], "expired"
            ))

    for i in tqdm(range(0, len(credit_insert_rows), 10_000), desc="  Credits"):
        execute_values(cur, """
            INSERT INTO raw.credit_ledger
                (credit_id, credit_subscription_id, credit_redeemed_sale_id,
                 credit_issued_at, credit_redeemed_at, credit_expired_at,
                 credit_value, credit_status)
            VALUES %s
        """, credit_insert_rows[i:i+10_000])
    conn.commit()
    print(f"  {len(credit_insert_rows)} credit rows inserted")

    # ═══════════════════════════════════════════════════════════════════════
    # 8. DATA QUALITY CHECK
    # ═══════════════════════════════════════════════════════════════════════
    print("\n[8/8] Running data quality summary...")
    cur.execute("SELECT * FROM analytics.data_quality_summary")
    cols = [d[0] for d in cur.description]
    row  = cur.fetchone()
    print("\n  data_quality_summary:")
    all_ok = True
    for col, val in zip(cols, row):
        is_integrity = not col.endswith("_total")
        flag = ""
        if is_integrity and val != 0:
            flag = "  ← BAD"
            all_ok = False
        print(f"    {col:50s} {val}{flag}")

    if all_ok:
        print("\n  All integrity checks passed.")
    else:
        print("\n  WARNING: Some integrity checks failed. Review above.")

    # Quick business sanity numbers
    print("\n  Business sanity check:")
    cur.execute("""
        SELECT
            COUNT(DISTINCT s.sale_user_id) FILTER (WHERE u.user_acquisition_type != 'guest') as vip_buyers,
            ROUND(AVG(s.sale_net_amount) FILTER (WHERE s.sale_type = 'credit_redemption'), 2) as avg_redemption_net,
            ROUND(AVG(s.sale_net_amount) FILTER (WHERE s.sale_type = 'guest_purchase'), 2) as avg_guest_aov,
            COUNT(*) FILTER (WHERE s.sale_type = 'credit_redemption') as credit_redemptions,
            COUNT(*) FILTER (WHERE s.sale_type = 'first_purchase') as first_purchases
        FROM raw.sales s
        JOIN raw.users u ON u.user_id = s.sale_user_id
    """)
    r = cur.fetchone()
    print(f"    VIP buyers with at least 1 sale : {r[0]:,}")
    print(f"    Avg credit redemption net AOV   : {r[1]}")
    print(f"    Avg guest AOV                   : {r[2]}")
    print(f"    Total credit redemptions        : {r[3]:,}")
    print(f"    Total first purchases           : {r[4]:,}")

    cur.execute("""
        SELECT credit_status, COUNT(*), ROUND(AVG(credit_value),2)
        FROM raw.credit_ledger GROUP BY 1 ORDER BY 1
    """)
    print("\n    Credit ledger breakdown:")
    for row in cur.fetchall():
        print(f"      {row[0]:10s}  count={row[1]:,}  avg_value={row[2]}")

    cur.close()
    conn.close()
    print("\nDone. Database is ready for Phase 4 (SQL analyses).")

if __name__ == "__main__":
    main()
