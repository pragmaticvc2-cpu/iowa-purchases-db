CREATE VIEW iowa.v_operation AS
SELECT l.line_id, l.ordered_on, s.store_no, s.recorded_name, t.name AS city,
       t.county_fips, p.item_no, p.label, v.name AS vendor, c.name AS category,
       l.bottles, l.amount_usd, l.liters,
       CASE WHEN l.bottles < 0 THEN 'возврат'
            WHEN l.bottles > 0 THEN 'закупка' ELSE 'нулевая позиция' END AS kind
FROM iowa.purchase_line l
JOIN iowa.store_site s USING (site_id)
LEFT JOIN iowa.town t USING (town_id)
JOIN iowa.product p USING (product_id)
JOIN iowa.category c USING (category_code)
JOIN iowa.vendor v USING (vendor_no);

CREATE MATERIALIZED VIEW iowa.mv_store_month AS
SELECT s.store_no, date_trunc('month', l.ordered_on)::date AS month,
       count(*) AS lines,
       sum(CASE WHEN l.bottles >= 0 THEN l.amount_usd ELSE 0 END) AS purchases_usd,
       -sum(CASE WHEN l.bottles < 0 THEN l.amount_usd ELSE 0 END) AS returns_usd,
       sum(l.amount_usd) AS net_usd
FROM iowa.purchase_line l JOIN iowa.store_site s USING (site_id)
GROUP BY s.store_no, date_trunc('month', l.ordered_on)::date;

CREATE UNIQUE INDEX mv_store_month_key ON iowa.mv_store_month (store_no, month);
