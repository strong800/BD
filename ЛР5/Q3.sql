-- Запрос 3
-- Получить информацию о товарах, по которым за второе полугодие 2025 года число оформленных возвратов
-- не меньше трёх или суммарное списание не меньше десяти единиц.
-- Продажи и возвраты - по чекам и возвратам закрытых смен, списания - по актам с датой во втором полугодии.
-- Отчёт представить в виде:
-- артикул; наименование; категория;
-- текущий остаток по партиям в сети на 31 декабря 2025 года;
-- количество проданного товара; выручка; число чеков с товаром;
-- число документов возврата; количество возвращённого товара;
-- число актов списания; количество списанного товара;
-- ближайшая дата окончания срока годности среди партий с остатком;
-- поставщик последней поставки товара в 2025 году;
-- место товара по количеству возвратов.
-- Упорядочить по количеству возвращённого товара по убыванию, затем по количеству списанного.

WITH returns AS (
    -- товар -> позиция чека -> позиция возврата -> возврат -> смена
    SELECT ri.id_product,
           count(DISTINCT rf.id) AS docs,
           sum(rfi.qty)          AS qty
    FROM refund rf
    JOIN refund_item rfi ON rfi.id_refund = rf.id
    JOIN receipt_item ri ON ri.id = rfi.id_receipt_item
    JOIN cash_shift sh ON sh.id = rf.id_shift
    WHERE rf.status = 'проведен'
      AND sh.status = 'закрыта'
      AND rf.refunded_at >= DATE '2025-07-01'
      AND rf.refunded_at < DATE '2026-01-01'
    GROUP BY ri.id_product
),
write_offs AS (
    -- товар -> партия -> остаток -> движение -> акт списания
    SELECT b.id_product,
           count(DISTINCT w.id) AS docs,
           -sum(bm.qty_signed)  AS qty
    FROM write_off w
    JOIN batch_movement bm ON bm.id_write_off = w.id
    JOIN batch_stock bs ON bs.id = bm.id_stock
    JOIN batch b ON b.id = bs.id_batch
    WHERE w.status = 'проведен'
      AND w.written_at >= DATE '2025-07-01'
      AND w.written_at < DATE '2026-01-01'
    GROUP BY b.id_product
),
problem_products AS (
    SELECT id_product
    FROM returns
    GROUP BY id_product
    HAVING sum(docs) >= 3
    UNION
    SELECT id_product
    FROM write_offs
    GROUP BY id_product
    HAVING sum(qty) >= 10
),
sales AS (
    -- товар -> позиция чека -> чек -> смена
    SELECT ri.id_product,
           sum(ri.qty)          AS qty,
           sum(ri.line_total)   AS amount,
           count(DISTINCT r.id) AS receipts
    FROM receipt_item ri
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    WHERE ri.status = 'продана'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-07-01'
      AND r.issued_at < DATE '2026-01-01'
    GROUP BY ri.id_product
),
stock_at_year_end AS (
    -- товар -> партия -> остаток -> движение
    SELECT b.id_product,
           sum(bm.qty_signed) AS qty
    FROM batch_movement bm
    JOIN batch_stock bs ON bs.id = bm.id_stock
    JOIN batch b ON b.id = bs.id_batch
    WHERE bm.moved_at < DATE '2026-01-01'
    GROUP BY b.id_product
),
nearest_expiry AS (
    -- товар -> партия -> остаток
    SELECT b.id_product,
           min(b.expiry_date) AS expiry_date
    FROM batch b
    JOIN batch_stock bs ON bs.id_batch = b.id
    WHERE bs.qty > 0
      AND b.expiry_date IS NOT NULL
    GROUP BY b.id_product
),
last_supply AS (
    -- товар -> позиция поставки -> поставка -> поставщик, нумеруем поставки от поздних к ранним
    SELECT si.id_product,
           sup.name,
           row_number() OVER (PARTITION BY si.id_product
                              ORDER BY sp.receipt_date DESC, sp.id DESC) AS rn
    FROM supply sp
    JOIN supply_item si ON si.id_supply = sp.id
    JOIN supplier sup ON sup.id = sp.id_supplier
    WHERE sp.status = 'проведен'
      AND sp.receipt_date >= DATE '2025-01-01'
      AND sp.receipt_date <= DATE '2025-12-31'
)
SELECT
    p.article                                       AS артикул,
    p.name                                          AS наименование,
    c.name                                          AS категория,
    coalesce(st.qty, 0)                             AS остаток_на_31_12_2025,
    coalesce(s.qty, 0)                              AS продано,
    coalesce(s.amount, 0)                           AS выручка,
    coalesce(s.receipts, 0)                         AS чеков,
    coalesce(ret.docs, 0)                           AS документов_возврата,
    coalesce(ret.qty, 0)                            AS возвращено,
    coalesce(wo.docs, 0)                            AS актов_списания,
    coalesce(wo.qty, 0)                             AS списано,
    ne.expiry_date                                  AS ближайший_срок_годности,
    ls.name                                         AS последний_поставщик,
    dense_rank() OVER (ORDER BY coalesce(ret.qty, 0) DESC) AS место_по_возвратам
FROM problem_products pp
JOIN product p ON p.id = pp.id_product
JOIN product_category c ON c.id = p.id_category
LEFT JOIN sales s             ON s.id_product = pp.id_product
LEFT JOIN returns ret         ON ret.id_product = pp.id_product
LEFT JOIN write_offs wo       ON wo.id_product = pp.id_product
LEFT JOIN stock_at_year_end st ON st.id_product = pp.id_product
LEFT JOIN nearest_expiry ne   ON ne.id_product = pp.id_product
LEFT JOIN last_supply ls      ON ls.id_product = pp.id_product AND ls.rn = 1
ORDER BY coalesce(ret.qty, 0) DESC, coalesce(wo.qty, 0) DESC;