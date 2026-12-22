-- Q1. Пять магазинов с наибольшей чистой суммой закупок за год
WITH totals AS (
    SELECT store_no, sum(purchases_usd) AS purchases_usd,
           sum(returns_usd) AS returns_usd, sum(net_usd) AS net_usd
    FROM iowa.mv_store_month GROUP BY store_no
)
SELECT s.store_no, s.latest_name, t.purchases_usd, t.returns_usd, t.net_usd
FROM totals t JOIN iowa.store s USING (store_no)
ORDER BY net_usd DESC, store_no LIMIT 5;

-- Q2. Месяцы со снижением чистых закупок более чем на 20% относительно предыдущего
WITH calendar AS (
    SELECT s.store_no, d.month::date, coalesce(m.net_usd,0) AS net_usd
    FROM iowa.store s
    CROSS JOIN generate_series(timestamp '2024-01-01', timestamp '2024-12-01', interval '1 month') d(month)
    LEFT JOIN iowa.mv_store_month m ON m.store_no=s.store_no AND m.month=d.month::date
), pairs AS (
    SELECT *, lag(net_usd) OVER (PARTITION BY store_no ORDER BY month) AS prev_usd FROM calendar
)
SELECT store_no, month, prev_usd, net_usd, round(100*(prev_usd-net_usd)/prev_usd,2) AS fall_pct
FROM pairs WHERE prev_usd > 0 AND net_usd < prev_usd*0.8
ORDER BY store_no, month;

-- Q3. Какие категории дали больше всего литров магазину 2191 за I квартал
SELECT c.name, sum(l.liters) AS net_liters, sum(l.amount_usd) AS net_usd
FROM iowa.purchase_line l JOIN iowa.store_site s USING (site_id)
JOIN iowa.product p USING (product_id) JOIN iowa.category c USING (category_code)
WHERE s.store_no='2191' AND l.ordered_on >= DATE '2024-01-01' AND l.ordered_on < DATE '2024-04-01'
GROUP BY c.category_code, c.name ORDER BY net_liters DESC, c.category_code;

-- Q4. Сколько магазинов и позиций было в реестре за 1 июля
SELECT count(DISTINCT s.store_no) AS stores, count(*) AS lines, sum(l.amount_usd) AS net_usd
FROM iowa.purchase_line l JOIN iowa.store_site s USING (site_id)
WHERE l.ordered_on=DATE '2024-07-01';

-- Q5. Пять товаров с наибольшей суммой возвратов
SELECT p.item_no, -sum(l.bottles) AS bottles_returned, -sum(l.amount_usd) AS returns_usd
FROM iowa.purchase_line l JOIN iowa.product p USING (product_id)
WHERE l.bottles < 0
GROUP BY p.item_no ORDER BY returns_usd DESC, p.item_no LIMIT 5;

-- Q6. Закупки и возвраты артикула 89470 по месяцам
SELECT date_trunc('month',l.ordered_on)::date AS month, sum(l.bottles) AS net_bottles,
       sum(l.amount_usd) AS net_usd
FROM iowa.purchase_line l JOIN iowa.product p USING (product_id)
WHERE p.item_no='89470'
GROUP BY month ORDER BY month;

-- Q7. Что закупали магазины округа Lee в первую неделю июля
SELECT p.category_code, c.name, sum(l.amount_usd) AS net_usd
FROM iowa.town t JOIN iowa.store_site s USING (town_id)
JOIN iowa.purchase_line l USING (site_id) JOIN iowa.product p USING (product_id)
JOIN iowa.category c USING (category_code)
WHERE t.county_fips='19111' AND l.ordered_on >= DATE '2024-07-01' AND l.ordered_on < DATE '2024-07-08'
GROUP BY p.category_code, c.name ORDER BY net_usd DESC, p.category_code;

-- Q8. Доля трёх крупнейших поставщиков в положительных закупках
WITH vendors AS (
    SELECT p.vendor_no, sum(l.amount_usd) AS purchases_usd
    FROM iowa.purchase_line l JOIN iowa.product p USING (product_id)
    WHERE l.bottles > 0 GROUP BY p.vendor_no
)
SELECT v.vendor_no, v.name, a.purchases_usd,
       round(100*a.purchases_usd / nullif(sum(a.purchases_usd) OVER (),0),2) AS share_pct
FROM vendors a JOIN iowa.vendor v USING (vendor_no)
ORDER BY purchases_usd DESC, v.vendor_no LIMIT 3;
