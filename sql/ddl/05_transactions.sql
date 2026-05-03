-- =============================================================================
-- 05_transactions.sql
-- Sales, line items, payments. Closes the loop with credit_ledger -> sales.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- sales
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS sales CASCADE;

CREATE TABLE sales (
    sale_id INTEGER PRIMARY KEY,
    sale_user_id INTEGER NOT NULL REFERENCES users(user_id),
    sale_timestamp TIMESTAMP NOT NULL,
    sale_type TEXT NOT NULL
        CHECK (sale_type IN ('first_purchase','credit_redemption','member_purchase','guest_purchase')),
    sale_country_code TEXT NOT NULL REFERENCES countries(country_code),
    sale_gross_amount NUMERIC(10,2) NOT NULL CHECK (sale_gross_amount >= 0),
    sale_discount_amount NUMERIC(10,2) NOT NULL CHECK (sale_discount_amount >= 0),
    sale_net_amount NUMERIC(10,2) NOT NULL CHECK (sale_net_amount >= 0),
    sale_used_credit BOOLEAN NOT NULL,

    CONSTRAINT chk_net_eq_gross_minus_disc
        CHECK (sale_net_amount = sale_gross_amount - sale_discount_amount)
);

CREATE INDEX idx_sales_user ON sales(sale_user_id);
CREATE INDEX idx_sales_timestamp ON sales(sale_timestamp);
CREATE INDEX idx_sales_user_timestamp ON sales(sale_user_id, sale_timestamp);
CREATE INDEX idx_sales_type ON sales(sale_type);
CREATE INDEX idx_sales_country ON sales(sale_country_code);

COMMENT ON TABLE  sales IS
  'Order header. sale_type denormalizes the credit/member/guest distinction so '
  'analyses do not need to re-derive it.';
COMMENT ON COLUMN sales.sale_type IS
  'first_purchase = customer''s first ever order (typically the £24 promo). '
  'credit_redemption = VIP order applying a banked credit. '
  'member_purchase = VIP order at member price without credit. '
  'guest_purchase = retail customer order, no membership.';

-- Now that sales exists, close the credit_ledger -> sales FK.
ALTER TABLE credit_ledger
    ADD CONSTRAINT fk_credit_redeemed_sale
    FOREIGN KEY (credit_redeemed_sale_id) REFERENCES sales(sale_id);

-- -----------------------------------------------------------------------------
-- sale_items
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS sale_items CASCADE;

CREATE TABLE sale_items (
    item_id BIGINT PRIMARY KEY,
    item_sale_id INTEGER NOT NULL REFERENCES sales(sale_id),
    item_product_id INTEGER NOT NULL REFERENCES products(product_id),
    item_quantity INTEGER NOT NULL CHECK (item_quantity > 0),
    item_unit_price NUMERIC(8,2) NOT NULL CHECK (item_unit_price >= 0),
    item_unit_cogs NUMERIC(8,2) NOT NULL CHECK (item_unit_cogs  >= 0),
    item_was_returned BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE INDEX idx_items_sale ON sale_items(item_sale_id);
CREATE INDEX idx_items_product ON sale_items(item_product_id);
CREATE INDEX idx_items_returned ON sale_items(item_was_returned) WHERE item_was_returned = TRUE;

COMMENT ON TABLE sale_items IS
  'Order line items. Returns are item-level: a customer can return 1 of 3 items '
  'in an order. Snapshotted price/cogs preserves historical CM accuracy.';

-- -----------------------------------------------------------------------------
-- payments
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS payments CASCADE;

CREATE TABLE payments (
    payment_id INTEGER PRIMARY KEY,
    pay_sale_id INTEGER NOT NULL UNIQUE REFERENCES sales(sale_id),
    pay_timestamp TIMESTAMP NOT NULL,
    pay_amount NUMERIC(10,2) NOT NULL CHECK (pay_amount >= 0),
    pay_method TEXT NOT NULL
        CHECK (pay_method IN ('card','paypal','klarna','apple_pay')),
    pay_status TEXT NOT NULL
        CHECK (pay_status IN ('success','failed','refunded'))
);

CREATE INDEX idx_payments_sale ON payments(pay_sale_id);
CREATE INDEX idx_payments_timestamp ON payments(pay_timestamp);
CREATE INDEX idx_payments_status ON payments(pay_status);

COMMENT ON TABLE  payments IS
  'One per sale. Failed and refunded states model involuntary churn (card declines) '
  'and post-purchase refunds — both real subscription pain points.';
