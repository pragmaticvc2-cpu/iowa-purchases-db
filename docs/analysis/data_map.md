# Карта данных

Источник полей CSV — годовой реестр Iowa Liquor Sales, 2024. В примерах используются значения позиции `INV-65833400018` и её справочников. Для технических ключей приведены условные номера: при построении справочников PostgreSQL может присвоить им иные значения. Обязательность относится к целевой таблице. PK означает первичный ключ, FK — внешний ключ, U — самостоятельную уникальность, U* — участие в составном уникальном ключе, «—» — уникальность не требуется. [Паспорт и контрольные суммы CSV](../../data/source.json) · [Физические типы и ограничения](../../sql/schema.sql)

## География и магазины

| Источник | Таблица.Поле | Тип | Пример | Обязательно | Уникальность | Назначение |
|---|---|---|---|---|---|---|
| county_fips_code | county.fips | text | 19111 | да | PK | Код округа |
| county_name | county.name | text | LEE | да | — | Название округа |
| PostgreSQL | town.town_id | integer | 1 | да | PK | Ключ города в округе |
| county_fips_code | town.county_fips | text | 19111 | да | U* | FK на округ |
| store_city | town.name | text | KEOKUK | да | U* | Название города |
| store_no | store.store_no | text | 2191 | да | PK | Код магазина, сохраняет ведущие нули |
| store_name | store.latest_name | text | KEOKUK SPIRITS | да | — | Последнее встреченное имя по дате, затем по номеру позиции |
| PostgreSQL | store_site.site_id | integer | 1 | да | PK | Вариант реквизитов магазина |
| store_no | store_site.store_no | text | 2191 | да | U* | FK на магазин |
| store_name | store_site.recorded_name | text | KEOKUK SPIRITS | да | U* | Имя именно в исходной позиции |
| store_address | store_site.street | text | 1013 MAIN | нет | U* | Улица, открытый адрес точки |
| store_zip_code | store_site.zip_code | text | 52632 | нет | U* | Почтовый индекс как текст |
| store_city + county_fips_code | store_site.town_id | integer | 1 | нет | U* | FK на пару «город, округ» |

Восемь предметных таблиц содержат открытую информацию о хозяйственных операциях. Для адресного снимка составной ключ сравнивает два пропуска как одинаковые значения (`NULLS NOT DISTINCT`). Позиции без адреса сохраняют связь с магазином.

## Товары и операции

| Источник | Таблица.Поле | Тип | Пример | Обязательно | Уникальность | Назначение |
|---|---|---|---|---|---|---|
| vendor_number | vendor.vendor_no | text | 259 | да | PK | Код поставщика |
| vendor_name | vendor.name | text | HEAVEN HILL BRANDS | да | — | Имя поставщика |
| category_code | category.category_code | text | 1022200 | да | PK | Код категории |
| category_name | category.name | text | 100% AGAVE TEQUILA | да | — | Название категории |
| PostgreSQL | product.product_id | integer | 1 | да | PK | Ключ варианта товара |
| item_no | product.item_no | text | 89470 | да | U* | Артикул исходного реестра |
| im_desc | product.label | text | LUNAZUL REPOSADO | да | U* | Опубликованное название |
| vendor_number | product.vendor_no | text | 259 | да | U* | FK на поставщика |
| category_code | product.category_code | text | 1022200 | да | U* | FK на категорию |
| pack | product.pack | integer | 6 | да | U* | Бутылок в коробке |
| bottle_volume_ml | product.bottle_ml | numeric | 1750 | да | U* | Объём одной бутылки, мл |
| invoice_id | purchase_line.line_id | text | INV-65833400018 | да | PK | Полный номер позиции |
| ordered_on | purchase_line.ordered_on | date | 2024-01-01 | да | — | Дата заказа |
| Манифест снимка | purchase_line.batch_id | integer | 1 | да | — | FK на партию загрузки |
| Реквизиты точки | purchase_line.site_id | integer | 1 | да | — | FK на вариант адреса и имени |
| Реквизиты товара | purchase_line.product_id | integer | 1 | да | — | FK на вариант товара |
| sales_bottles | purchase_line.bottles | integer | 12 | да | — | Штуки со знаком |
| sales_dollars | purchase_line.amount_usd | numeric | 432 | да | — | Сумма всей позиции в USD |
| sales_liters | purchase_line.liters | numeric | 21 | да | — | Объём всей позиции со знаком в литрах |

Коды сохраняются текстом, чтобы сохранить начальные нули. Деньги хранятся точным десятичным типом `numeric`. Исходные столбцы `state_bottle_cost` и `state_bottle_retail` состоят из пропусков. Столбец `sales_gallons` остаётся в CSV: в модели выбран один показатель объёма — опубликованные литры. Преобразования единиц при загрузке не требуется.

## Происхождение и аудит

| Источник | Таблица.Поле | Тип | Пример | Обязательно | Уникальность | Назначение |
|---|---|---|---|---|---|---|
| PostgreSQL | import_batch.batch_id | integer | 1 | да | PK | Номер партии |
| Пять SHA-256 по манифесту | import_batch.snapshot_key | text | 64 шестнадцатеричные цифры | да | U | SHA-256 объединённых контрольных сумм в порядке файлов |
| Паспорт набора | import_batch.first_day | date | 2024-01-01 | да | — | Начало периода |
| Паспорт набора | import_batch.last_day | date | 2024-12-31 | да | — | Конец периода включительно |
| Манифест | import_batch.source_rows | integer | 2590975 | да | — | Контрольное число позиций |
| Сервер | import_batch.loaded_at | timestamptz | время загрузки | да | — | Время регистрации снимка |
| PostgreSQL | audit_log.event_id | bigint | 1 | да | PK | Номер события |
| Часы сервера | audit_log.happened_at | timestamptz | время правки | да | — | Время события с часовым поясом |
| session_user | audit_log.login_name | text | iowa_owner | да | — | Логин соединения |
| Активная роль | audit_log.acting_role | text | iowa_operator | да | — | Права, с которыми выполнена правка |
| TG_OP | audit_log.operation | text | UPDATE | да | — | INSERT, UPDATE или DELETE |
| OLD или NEW | audit_log.line_id | text | INV-65833400018 | да | — | Номер изменённой позиции |
| OLD | audit_log.old_row | jsonb | снимок с суммой 432 | нет | — | Пусто при вставке |
| NEW | audit_log.new_row | jsonb | снимок с суммой 432.01 | нет | — | Пусто при удалении |

Время и ключи загрузки — служебные данные. Логин, роль и снимки правок доступны ограниченному кругу. Классификация данных и конкретные разрешения приведены в [матрице доступа](access_matrix.md).

## Выходная витрина

Одна запись `mv_store_month` соответствует магазину `store_no` и первому дню месяца `month`. Пара уникальна. `lines` — количество исходных позиций. `purchases_usd` и `returns_usd` — положительные суммы закупок и вычетов. `net_usd` — сумма всех подписанных денежных значений. Отсутствующий месяц появляется с нулём только при анализе календарной динамики или при вызове функции для известного магазина.
