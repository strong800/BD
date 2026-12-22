BEGIN;

--Число чеков и сумма продаж по магазинам за последний день продаж
CREATE TEMP VIEW lr7_sales AS
SELECT s.id, s.name, count(*) AS checks, sum(r.total_amount) AS revenue
FROM receipt r
JOIN cash_shift sh ON sh.id = r.id_shift
JOIN cash_register cr ON cr.id = sh.id_register
JOIN store s ON s.id = cr.id_store
WHERE r.receipt_kind = 'продажа'
  AND r.issued_at >= (SELECT max(issued_at)::date FROM receipt WHERE receipt_kind = 'продажа')
GROUP BY s.id, s.name
ORDER BY revenue DESC, s.id;

--Движения партий в магазинах по видам операций за последний день
CREATE TEMP VIEW lr7_moves AS
SELECT s.id, s.name, m.op_type, count(*) AS operations, sum(m.qty_signed) AS change_qty
FROM batch_movement m
JOIN batch_stock bs ON bs.id = m.id_stock
JOIN store s ON s.id = bs.id_store
WHERE m.moved_at >= (SELECT max(moved_at)::date FROM batch_movement)
GROUP BY s.id, s.name, m.op_type
ORDER BY s.id, m.op_type;

ANALYZE;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM lr7_sales;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM lr7_moves;

CREATE INDEX lr7_receipt_date ON receipt (issued_at);
CREATE INDEX lr7_movement_date ON batch_movement (moved_at);
ANALYZE;

EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM lr7_sales;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM lr7_moves;

ROLLBACK;
