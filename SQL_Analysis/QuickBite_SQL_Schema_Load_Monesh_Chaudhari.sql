-- QuickBite Project 2 | PostgreSQL schema + import setup
-- Generated from the four supplied CSVs because p2_schema.sql was not included in the upload.
-- Run with psql from the project root directory. Review the paths before running.

BEGIN;

CREATE TABLE IF NOT EXISTS customers (
    customer_id VARCHAR(16) PRIMARY KEY,
    name TEXT NOT NULL,
    city TEXT NOT NULL,
    signup_date DATE NOT NULL,
    age_group VARCHAR(16) NOT NULL
);

CREATE TABLE IF NOT EXISTS restaurants (
    restaurant_id VARCHAR(16) PRIMARY KEY,
    restaurant_name TEXT NOT NULL,
    city TEXT NOT NULL,
    cuisine TEXT NOT NULL,
    price_band VARCHAR(8) NOT NULL,
    is_cloud_kitchen BOOLEAN NOT NULL
);

CREATE TABLE IF NOT EXISTS riders (
    rider_id VARCHAR(16) PRIMARY KEY,
    city TEXT NOT NULL,
    vehicle_type VARCHAR(32) NOT NULL,
    joined_date DATE NOT NULL
);

CREATE TABLE IF NOT EXISTS orders_clean (
    order_id VARCHAR(16) PRIMARY KEY,
    customer_id VARCHAR(16) NOT NULL REFERENCES customers(customer_id),
    restaurant_id VARCHAR(16) NOT NULL REFERENCES restaurants(restaurant_id),
    rider_id VARCHAR(16) NULL REFERENCES riders(rider_id),
    order_time TIMESTAMP NOT NULL,
    promised_minutes SMALLINT NOT NULL CHECK (promised_minutes > 0),
    delivered_time TIMESTAMP NULL,
    status VARCHAR(16) NOT NULL CHECK (status IN ('Delivered','Cancelled')),
    cancel_reason TEXT NULL,
    items_count SMALLINT NOT NULL CHECK (items_count > 0),
    order_value NUMERIC(12,2) NOT NULL,
    discount NUMERIC(12,2) NOT NULL,
    delivery_fee NUMERIC(12,2) NOT NULL,
    coupon_code VARCHAR(24) NULL,
    payment_mode VARCHAR(24) NOT NULL,
    rating NUMERIC(2,1) NULL CHECK (rating BETWEEN 1 AND 5),
    order_month CHAR(7) NOT NULL,
    order_hour SMALLINT NOT NULL CHECK (order_hour BETWEEN 0 AND 23),
    delivery_minutes NUMERIC(8,2) NULL,
    is_late SMALLINT NULL CHECK (is_late IN (0,1)),
    net_revenue NUMERIC(12,2) NOT NULL
);

-- Optional indexes for common joins and filters.
CREATE INDEX IF NOT EXISTS idx_orders_customer ON orders_clean(customer_id);
CREATE INDEX IF NOT EXISTS idx_orders_restaurant ON orders_clean(restaurant_id);
CREATE INDEX IF NOT EXISTS idx_orders_rider ON orders_clean(rider_id);
CREATE INDEX IF NOT EXISTS idx_orders_time ON orders_clean(order_time);
CREATE INDEX IF NOT EXISTS idx_orders_status ON orders_clean(status);

-- If re-running from scratch, truncate tables in FK-safe order before the COPY steps.
-- TRUNCATE TABLE orders_clean, customers, restaurants, riders RESTART IDENTITY;

-- psql client-side COPY commands. Run from the project root.
\copy customers(customer_id,name,city,signup_date,age_group) FROM 'data/p2_customers.csv' WITH (FORMAT csv, HEADER true, NULL '')
\copy restaurants(restaurant_id,restaurant_name,city,cuisine,price_band,is_cloud_kitchen) FROM 'data/p2_restaurants.csv' WITH (FORMAT csv, HEADER true, NULL '')
\copy riders(rider_id,city,vehicle_type,joined_date) FROM 'data/p2_riders.csv' WITH (FORMAT csv, HEADER true, NULL '')
\copy orders_clean(order_id,customer_id,restaurant_id,rider_id,order_time,promised_minutes,delivered_time,status,cancel_reason,items_count,order_value,discount,delivery_fee,coupon_code,payment_mode,rating,order_month,order_hour,delivery_minutes,is_late,net_revenue) FROM 'QuickBite_Orders_Clean_Mohit_Chaudhari.csv' WITH (FORMAT csv, HEADER true, NULL '')

COMMIT;

-- Post-load checks
SELECT 'customers' AS table_name, COUNT(*) AS row_count, COUNT(DISTINCT customer_id) AS distinct_keys FROM customers
UNION ALL
SELECT 'restaurants', COUNT(*), COUNT(DISTINCT restaurant_id) FROM restaurants
UNION ALL
SELECT 'riders', COUNT(*), COUNT(DISTINCT rider_id) FROM riders
UNION ALL
SELECT 'orders_clean', COUNT(*), COUNT(DISTINCT order_id) FROM orders_clean;

-- The rider_id foreign key is nullable. The supplied extract has 494 NULL rider IDs;
-- all are Cancelled with cancel_reason = 'Rider not found'. Use LEFT JOIN for rider analysis.
