-- Временная копия 23 полей источника. PostgreSQL сам разбирает CSV и типы.
CREATE TEMP TABLE incoming (
    invoice_id text, ordered_on date, store_no text, store_name text,
    store_address text, store_city text, store_zip_code text,
    county_fips_code text, county_name text, category_code text, category_name text,
    vendor_number text, vendor_name text, item_no text, im_desc text,
    pack integer, bottle_volume_ml numeric, state_bottle_cost numeric,
    state_bottle_retail numeric, sales_bottles integer, sales_dollars numeric,
    sales_liters numeric, sales_gallons numeric
) ON COMMIT DROP;
