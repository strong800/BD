\set ON_ERROR_STOP off
\timing off

\echo
\echo '=== 1. Контроль ввода: справочник категорий ==========================='
\echo '--- 1.1 точный дубль, ждем ak_product_category'
INSERT INTO product_category (name) VALUES ('Молочные продукты');

\echo '--- 1.2 другой регистр, ждем chk_pc_name_case'
INSERT INTO product_category (name) VALUES ('молочные продукты');
INSERT INTO product_category (name) VALUES ('МОЛОЧНЫЕ ПРОДУКТЫ');

\echo '--- 1.3 латинская M вместо русской, ждем chk_pc_name_case'
INSERT INTO product_category (name) VALUES ('Mолочные продукты');

\echo '--- 1.4 пробел в конце, ждем chk_pc_name_trim'
INSERT INTO product_category (name) VALUES ('Молочные продукты ');

\echo '--- 1.5 двойной пробел внутри, ждем chk_pc_name_spaces'
INSERT INTO product_category (name) VALUES ('Молочные  продукты');

\echo '--- 1.6 слишком короткое имя, ждем chk_pc_name_len'
INSERT INTO product_category (name) VALUES ('Ок');

\echo '--- 1.7 корректное новое значение проходит'
BEGIN;
INSERT INTO product_category (name) VALUES ('Бакалея и крупы') RETURNING id, name;
ROLLBACK;

\echo
\echo '=== 2. Ссылочная целостность =========================================='
\echo '--- 2.1 категория сама себе родитель, ждем chk_pc_parent'
UPDATE product_category SET id_parent = id WHERE name = 'Молочные продукты';

\echo '--- 2.2 удаление категории, на которую ссылается товар, ждем RESTRICT'
DELETE FROM product_category WHERE id = (SELECT id_category FROM product LIMIT 1);

\echo '--- 2.3 партия со ссылкой на несуществующую позицию поставки,'
\echo '        ждем fk_batch_supply_item (составной внешний ключ)'
INSERT INTO batch (id_product, batch_number, id_supply, production_date, receipt_date, qty_accepted)
VALUES ((SELECT id FROM product LIMIT 1), 'ДЕМО-001', 999999, CURRENT_DATE - 5, CURRENT_DATE, 10);

\echo
\echo '=== 3. Домены на текстовых полях ======================================'
\echo '--- 3.1 ФИО в неверном формате, ждем chk_emp_fio_fmt'
INSERT INTO employee (personnel_number, fio, position)
VALUES ('DEMO-1', 'иванов и.и.', 'кассир');

\echo '--- 3.2 табельный номер строчными буквами, ждем chk_emp_personnel_number_fmt'
INSERT INTO employee (personnel_number, fio, position)
VALUES ('demo-2', 'Иванов И. И.', 'кассир');

\echo '--- 3.3 ИНН не из 10 цифр, ждем chk_supplier_inn'
INSERT INTO supplier (inn, name, requisites, contacts)
VALUES ('123', 'Демо поставщик', 'р/с 40700000000000000001', 'demo@example.com');

\echo '--- 3.4 корректный сотрудник проходит'
BEGIN;
INSERT INTO employee (personnel_number, fio, position)
VALUES ('DEMO-3', 'Иванов И. И.', 'кассир') RETURNING id, personnel_number, fio;
ROLLBACK;

\echo
\echo '=== 4. Непересекающиеся периоды цен ==================================='
\echo '--- 4.1 повтор цены на ту же дату начала, ждем ak_price'
INSERT INTO price (id_product, id_store, start_date, end_date, value)
SELECT id_product, id_store, start_date, NULL, 99.99
  FROM price
 WHERE end_date IS NULL
 LIMIT 1;

\echo '--- 4.2 дата конца раньше начала, ждем chk_price_dates'
INSERT INTO price (id_product, id_store, start_date, end_date, value)
VALUES ((SELECT id FROM product LIMIT 1), (SELECT id FROM store LIMIT 1),
        CURRENT_DATE, CURRENT_DATE - 10, 50.00);

\echo
\echo '=== 5. Место хранения остатка: магазин ИЛИ склад ======================'
\echo '--- 5.1 заполнены оба, ждем chk_bs_place'
INSERT INTO batch_stock (id_batch, id_store, id_warehouse, qty)
VALUES ((SELECT id FROM batch LIMIT 1), (SELECT id FROM store LIMIT 1),
        (SELECT id FROM warehouse LIMIT 1), 5);

\echo '--- 5.2 не заполнено ни одно, ждем chk_bs_place'
INSERT INTO batch_stock (id_batch, qty) VALUES ((SELECT id FROM batch LIMIT 1), 5);

\echo '--- 5.3 повтор пары партия + магазин, ждем ak_batch_stock'
\echo '        (UNIQUE NULLS NOT DISTINCT, поэтому NULL тоже сравнивается)'
INSERT INTO batch_stock (id_batch, id_store, id_warehouse, qty)
SELECT id_batch, id_store, id_warehouse, 1 FROM batch_stock WHERE id_store IS NOT NULL LIMIT 1;

\echo '--- 5.4 резерв больше остатка, ждем chk_bs_reserved'
UPDATE batch_stock SET reserved = qty + 1 WHERE id = (SELECT id FROM batch_stock LIMIT 1);

\echo
\echo '=== 6. Одна открытая смена на кассе ==================================='
\echo '--- 6.1 открываем смену, затем вторую на той же кассе,'
\echo '        ждем exc_cash_shift_open на второй'
BEGIN;
INSERT INTO cash_shift (id_register, opened_at, id_cashier, status)
VALUES ((SELECT id FROM cash_register LIMIT 1), now() - interval '2 hours',
        (SELECT id FROM employee WHERE position = 'кассир' LIMIT 1), 'открыта');
INSERT INTO cash_shift (id_register, opened_at, id_cashier, status)
VALUES ((SELECT id FROM cash_register LIMIT 1), now(),
        (SELECT id FROM employee WHERE position = 'кассир' LIMIT 1), 'открыта');
ROLLBACK;

\echo '--- 6.2 статус открыта вместе с датой закрытия, ждем chk_cs_state'
INSERT INTO cash_shift (id_register, opened_at, closed_at, id_cashier, status)
VALUES ((SELECT id FROM cash_register LIMIT 1), now() - interval '5 hours',
        now(), (SELECT id FROM employee WHERE position = 'кассир' LIMIT 1), 'открыта');

\echo
\echo '=== 7. Журнал движений: одно основание и согласованный знак ==========='
\echo '--- 7.1 движение без основания, ждем chk_bm_op либо chk_bm_source'
INSERT INTO batch_movement (id_stock, op_type, qty_signed)
VALUES ((SELECT id FROM batch_stock LIMIT 1), 'приход', 10);

\echo '--- 7.2 продажа с положительным количеством, ждем chk_bm_op'
INSERT INTO batch_movement (id_stock, op_type, qty_signed, id_receipt_item)
VALUES ((SELECT id FROM batch_stock LIMIT 1), 'продажа', 5,
        (SELECT id FROM receipt_item LIMIT 1));

\echo '--- 7.3 два основания сразу, ждем chk_bm_source'
INSERT INTO batch_movement (id_stock, op_type, qty_signed, id_receipt_item, id_refund)
VALUES ((SELECT id FROM batch_stock LIMIT 1), 'продажа', -5,
        (SELECT id FROM receipt_item LIMIT 1), (SELECT id FROM refund LIMIT 1));

\echo '--- 7.4 нулевое количество, ждем chk_bm_qty'
INSERT INTO batch_movement (id_stock, op_type, qty_signed, id_adjustment)
VALUES ((SELECT id FROM batch_stock LIMIT 1), 'корректировка', 0,
        (SELECT id FROM stock_adjustment LIMIT 1));

\echo
\echo '=== 8. Прочие правила предметной области =============================='
\echo '--- 8.1 срок годности раньше даты производства, ждем chk_batch_expiry'
UPDATE batch SET expiry_date = production_date - 1 WHERE id = (SELECT id FROM batch LIMIT 1);

\echo '--- 8.2 цена со скидкой выше базовой, ждем chk_ri_prices'
UPDATE receipt_item SET applied_price = base_price + 10 WHERE id = (SELECT id FROM receipt_item LIMIT 1);

\echo '--- 8.3 инвентаризацию утверждает тот, кто ее проводил, ждем chk_inv_approver'
UPDATE inventory SET id_approver = id_responsible WHERE id = (SELECT id FROM inventory LIMIT 1);

\echo '--- 8.4 неизвестное значение перечислимого типа, ждем ошибку tp_unit'
INSERT INTO product (article, name, id_category, unit)
VALUES ('DEMO-9', 'Демо товар', (SELECT id FROM product_category LIMIT 1), 'ящик');

\echo
\echo '=== Демонстрация завершена. Данные не изменились ======================'
SELECT 'категорий' AS таблица, count(*) FROM product_category
UNION ALL SELECT 'товаров', count(*) FROM product
UNION ALL SELECT 'движений', count(*) FROM batch_movement;
