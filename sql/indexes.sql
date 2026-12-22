-- Каждый индекс ускоряет свой отбор. Первичные ключи сохраняются и в замерах «до».
CREATE INDEX ix_line_site_day ON iowa.purchase_line (site_id, ordered_on);
CREATE INDEX ix_line_day ON iowa.purchase_line (ordered_on);
CREATE INDEX ix_line_product_day ON iowa.purchase_line (product_id, ordered_on);
CREATE INDEX ix_line_returns ON iowa.purchase_line (product_id) INCLUDE (bottles, amount_usd)
WHERE bottles < 0;
