-- =============================================================================
-- 02_identity.sql
-- Users and products. Identity-style tables that other facts reference.
-- =============================================================================

SET search_path TO raw, public;

-- -----------------------------------------------------------------------------
-- users
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS users CASCADE;

CREATE TABLE users (
    user_id INTEGER PRIMARY KEY,
    user_city TEXT, -- nullable: not mandatory at registration
    user_country_code TEXT NOT NULL REFERENCES countries(country_code),
    user_gender TEXT CHECK (user_gender IN ('F','M','X') OR user_gender IS NULL),
    user_registration_timestamp TIMESTAMP NOT NULL,
    user_acquisition_type TEXT NOT NULL
        CHECK (user_acquisition_type IN ('vip_new','vip_promo','guest'))
);

CREATE INDEX idx_users_country ON users(user_country_code);
CREATE INDEX idx_users_registration ON users(user_registration_timestamp);
CREATE INDEX idx_users_acquisition ON users(user_acquisition_type);

COMMENT ON TABLE  users IS 'Registered customers. Mirrors client schema; nullable city/gender per spec.';
COMMENT ON COLUMN users.user_acquisition_type IS
  'Captures intent at registration. vip_promo = signed up via discounted first-outfit offer (deal seekers, '
  'higher M1-M3 churn). vip_new = standard VIP signup. guest = retail customer, no subscription.';

-- -----------------------------------------------------------------------------
-- products
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS products CASCADE;

CREATE TABLE products (
    product_id INTEGER PRIMARY KEY,
    product_sku TEXT NOT NULL UNIQUE,
    product_category TEXT NOT NULL,
    product_class TEXT NOT NULL,
    product_subclass TEXT NOT NULL,
    product_retail_price NUMERIC(8,2) NOT NULL CHECK (product_retail_price > 0),
    product_member_price NUMERIC(8,2) NOT NULL CHECK (product_member_price > 0),
    product_cogs NUMERIC(8,2) NOT NULL CHECK (product_cogs > 0),

    CONSTRAINT chk_member_le_retail CHECK (product_member_price <= product_retail_price),
    CONSTRAINT chk_cogs_le_member CHECK (product_cogs <= product_member_price)
);

CREATE INDEX idx_products_category ON products(product_category, product_class, product_subclass);

COMMENT ON TABLE  products IS 'Product catalog with category > class > subclass hierarchy.';
COMMENT ON COLUMN products.product_member_price IS 'VIP price; expected ~50% of retail per the ecom positioning.';
COMMENT ON COLUMN products.product_cogs IS 'Cost of goods sold per unit. Used for CM1/CM2 calculations.';
