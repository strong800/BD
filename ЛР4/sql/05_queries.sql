\pset border 1

\echo '=== 1. Остатки по магазинам: что и сколько лежит в торговых точках'
SELECT s.name AS магазин, p.name AS товар, sum(bs.qty) AS остаток, p.unit AS ед
FROM batch_stock bs
JOIN batch b   ON b.id = bs.id_batch
JOIN product p ON p.id = b.id_product
JOIN store s   ON s.id = bs.id_store
WHERE bs.id_store IS NOT NULL AND bs.qty > 0
GROUP BY s.name, p.name, p.unit
ORDER BY s.name, остаток DESC
LIMIT 10;

\echo '=== 2. Топ товаров по проданному количеству'
SELECT p.name AS товар, sum(ri.qty) AS продано, p.unit AS ед,
       sum(ri.line_total) AS выручка
FROM receipt_item ri
JOIN product p ON p.id = ri.id_product
GROUP BY p.name, p.unit
ORDER BY выручка DESC
LIMIT 5;

\echo '=== 3. Выручка по магазинам'
SELECT s.name AS магазин, count(DISTINCT r.id) AS чеков, sum(r.total_amount) AS выручка
FROM receipt r
JOIN cash_shift cs   ON cs.id = r.id_shift
JOIN cash_register cr ON cr.id = cs.id_register
JOIN store s          ON s.id = cr.id_store
GROUP BY s.name
ORDER BY выручка DESC;

\echo '=== 4. Партии, у которых срок годности истекает в ближайшие 7 дней'
SELECT p.name AS товар, b.batch_number AS партия, b.expiry_date AS годен_до,
       sum(bs.qty) AS остаток
FROM batch b
JOIN product p     ON p.id = b.id_product
JOIN batch_stock bs ON bs.id_batch = b.id
WHERE b.expiry_date IS NOT NULL
  AND b.expiry_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 7
  AND bs.qty > 0
GROUP BY p.name, b.batch_number, b.expiry_date
ORDER BY b.expiry_date
LIMIT 10;

\echo '=== 5. Журнал движений одной партии: как набирался и расходовался остаток'
SELECT bm.moved_at::date AS дата, bm.op_type AS операция, bm.qty_signed AS количество,
       sum(bm.qty_signed) OVER (ORDER BY bm.moved_at, bm.id) AS остаток_после
FROM batch_movement bm
WHERE bm.id_stock = (SELECT id_stock FROM batch_movement
                      GROUP BY id_stock ORDER BY count(*) DESC LIMIT 1)
ORDER BY bm.moved_at, bm.id
LIMIT 12;

\echo '=== 6. Состав одного чека'
SELECT r.receipt_number AS чек, p.name AS товар, ri.qty AS кол_во,
       ri.base_price AS цена, ri.applied_price AS со_скидкой, ri.line_total AS сумма
FROM receipt r
JOIN receipt_item ri ON ri.id_receipt = r.id
JOIN product p       ON p.id = ri.id_product
WHERE r.id = (SELECT id_receipt FROM receipt_item GROUP BY id_receipt
              ORDER BY count(*) DESC LIMIT 1)
ORDER BY ri.id;
