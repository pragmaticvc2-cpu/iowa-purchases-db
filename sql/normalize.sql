-- incoming принадлежит соединению загрузчика и исчезает после фиксации.
ANALYZE incoming;
INSERT INTO county SELECT DISTINCT county_fips_code, county_name
FROM incoming WHERE county_fips_code IS NOT NULL;
INSERT INTO town (county_fips, name)
SELECT DISTINCT county_fips_code, store_city FROM incoming WHERE store_city IS NOT NULL;
INSERT INTO store
SELECT DISTINCT ON (store_no) store_no, store_name
FROM incoming ORDER BY store_no, ordered_on DESC, invoice_id DESC;

INSERT INTO store_site (store_no, recorded_name, street, zip_code, town_id)
SELECT DISTINCT s.store_no, s.store_name, s.store_address, s.store_zip_code, t.town_id
FROM incoming s
LEFT JOIN town t ON t.county_fips = s.county_fips_code AND t.name = s.store_city;

INSERT INTO category SELECT DISTINCT category_code, category_name FROM incoming;
INSERT INTO vendor SELECT DISTINCT vendor_number, vendor_name FROM incoming;
INSERT INTO product (item_no, label, vendor_no, category_code, pack, bottle_ml)
SELECT DISTINCT item_no, im_desc, vendor_number, category_code, pack, bottle_volume_ml
FROM incoming;

ANALYZE store_site;
ANALYZE product;
-- Пустая строка в CSV читается как NULL. COALESCE служит только ключом сопоставления.
-- Неизвестные реквизиты адреса в самой БД сохраняют исходные NULL.
WITH sites AS (
    SELECT a.*, t.county_fips, t.name AS city
    FROM store_site a LEFT JOIN town t USING (town_id)
)
INSERT INTO purchase_line (line_id, ordered_on, batch_id, site_id, product_id, bottles, amount_usd, liters)
SELECT s.invoice_id, s.ordered_on, b.batch_id, a.site_id, p.product_id,
       s.sales_bottles, s.sales_dollars, s.sales_liters
FROM incoming s
JOIN import_batch b ON s.ordered_on BETWEEN b.first_day AND b.last_day
JOIN sites a ON a.store_no = s.store_no AND a.recorded_name = s.store_name
    AND coalesce(a.street,'') = coalesce(s.store_address,'')
    AND coalesce(a.zip_code,'') = coalesce(s.store_zip_code,'')
    AND coalesce(a.county_fips,'') = coalesce(s.county_fips_code,'')
    AND coalesce(a.city,'') = coalesce(s.store_city,'')
JOIN product p ON p.item_no = s.item_no AND p.label = s.im_desc
    AND p.vendor_no = s.vendor_number AND p.category_code = s.category_code
    AND p.pack = s.pack AND p.bottle_ml = s.bottle_volume_ml;

ALTER TABLE purchase_line
    ADD FOREIGN KEY (batch_id) REFERENCES import_batch,
    ADD FOREIGN KEY (site_id) REFERENCES store_site,
    ADD FOREIGN KEY (product_id) REFERENCES product;
