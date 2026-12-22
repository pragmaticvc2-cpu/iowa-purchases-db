-- Целевая схема создаётся один раз внутри транзакции установки.
CREATE SCHEMA iowa;
SET LOCAL search_path = iowa, public;

CREATE TABLE import_batch (
    batch_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    snapshot_key text NOT NULL UNIQUE,
    first_day date NOT NULL,
    last_day date NOT NULL CHECK (last_day >= first_day),
    source_rows integer NOT NULL CHECK (source_rows > 0),
    loaded_at timestamptz NOT NULL DEFAULT current_timestamp
);

CREATE TABLE county (
    fips text PRIMARY KEY,
    name text NOT NULL
);
CREATE TABLE town (
    town_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    county_fips text NOT NULL REFERENCES county,
    name text NOT NULL,
    UNIQUE (county_fips, name)
);
CREATE TABLE store (
    store_no text PRIMARY KEY,
    latest_name text NOT NULL
);
-- Одинаковый код магазина может встретиться с разными именами и адресами.
CREATE TABLE store_site (
    site_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    store_no text NOT NULL REFERENCES store,
    recorded_name text NOT NULL,
    street text,
    zip_code text,
    town_id integer REFERENCES town,
    UNIQUE NULLS NOT DISTINCT (store_no, recorded_name, street, zip_code, town_id)
);
CREATE TABLE vendor (
    vendor_no text PRIMARY KEY,
    name text NOT NULL
);
CREATE TABLE category (
    category_code text PRIMARY KEY,
    name text NOT NULL
);
CREATE TABLE product (
    product_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_no text NOT NULL,
    label text NOT NULL,
    vendor_no text NOT NULL REFERENCES vendor,
    category_code text NOT NULL REFERENCES category,
    pack integer NOT NULL CHECK (pack >= 0),
    bottle_ml numeric NOT NULL CHECK (bottle_ml >= 0),
    UNIQUE (item_no, label, vendor_no, category_code, pack, bottle_ml)
);

CREATE TABLE purchase_line (
    line_id text PRIMARY KEY,
    ordered_on date NOT NULL,
    batch_id integer NOT NULL,
    site_id integer NOT NULL,
    product_id integer NOT NULL,
    bottles integer NOT NULL,
    amount_usd numeric NOT NULL,
    liters numeric NOT NULL,
    CHECK (bottles::numeric * amount_usd >= 0)
);
-- Три внешних ключа для большой таблицы проверяются разом в конце normalize.sql.

CREATE TABLE audit_log (
    event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    happened_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    login_name text NOT NULL,
    acting_role text NOT NULL,
    operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    line_id text NOT NULL,
    old_row jsonb,
    new_row jsonb
);
