-- Запрос 2
-- Получить информацию о работе магазинов за 1й квартал 2025 года.
-- Чеки и возвраты - с датой документа в квартале; поставки - проведённые, с размещением товара в данном магазине;
-- списания и инвентаризации - с датой в квартале, инвентаризация только утверждённая.
-- Отчёт представить в виде:
-- номер или название магазина; адрес; формат; статус;
-- число кассовых смен (закрытых); число чеков; выручка;
-- число возвратов; сумма возвратов;
-- число проведённых поставок; количество принятого товара;
-- число актов списания; количество списанного товара;
-- число инвентаризаций; суммарное расхождение по инвентаризациям;
-- число позиций чека, проданных с акцией;
-- поставщик, с которым было больше всего поставок в квартале;
-- дата и время последнего чека;
-- место магазина по выручке в квартале.
-- Упорядочить по выручке по убыванию.

WITH shifts AS (
    -- магазин -> касса -> смена
    SELECT cr.id_store,
           count(*) AS cnt
    FROM cash_shift sh
    JOIN cash_register cr ON cr.id = sh.id_register
    WHERE sh.status = 'закрыта'
      AND sh.opened_at >= DATE '2025-04-01'
      AND sh.opened_at < DATE '2025-07-01'
    GROUP BY cr.id_store
),
sales AS (
    -- магазин -> касса -> смена -> чек -> позиция чека
    SELECT st.id                     AS id_store,
           count(DISTINCT r.id)      AS receipts,
           sum(ri.line_total)        AS amount,
           max(r.issued_at)          AS last_receipt
    FROM store st
    JOIN cash_register cr ON cr.id_store = st.id
    JOIN cash_shift sh ON sh.id_register = cr.id
    JOIN receipt r ON r.id_shift = sh.id
    JOIN receipt_item ri ON ri.id_receipt = r.id
    WHERE sh.status = 'закрыта'
      AND ri.status = 'продана'
      AND r.issued_at >= DATE '2025-04-01'
      AND r.issued_at < DATE '2025-07-01'
    GROUP BY st.id
    HAVING sum(ri.line_total) > 0
),
refunds AS (
    -- магазин -> касса -> смена -> возврат
    SELECT cr.id_store,
           count(*)       AS docs,
           sum(rf.amount) AS amount
    FROM refund rf
    JOIN cash_shift sh ON sh.id = rf.id_shift
    JOIN cash_register cr ON cr.id = sh.id_register
    WHERE rf.status = 'проведен'
      AND rf.refunded_at >= DATE '2025-04-01'
      AND rf.refunded_at < DATE '2025-07-01'
    GROUP BY cr.id_store
),
supplies AS (
    -- магазин -> поставка -> позиция поставки
    SELECT sp.id_store,
           count(DISTINCT sp.id) AS docs,
           sum(si.qty_fact)      AS qty
    FROM supply sp
    JOIN supply_item si ON si.id_supply = sp.id
    WHERE sp.status = 'проведен'
      AND sp.receipt_date >= DATE '2025-04-01'
      AND sp.receipt_date <= DATE '2025-07-31'
    GROUP BY sp.id_store
),
written_off AS (
    -- магазин -> остаток партии -> движение -> акт списания
    SELECT bs.id_store,
           count(DISTINCT w.id) AS docs,
           -sum(bm.qty_signed)  AS qty
    FROM write_off w
    JOIN batch_movement bm ON bm.id_write_off = w.id
    JOIN batch_stock bs ON bs.id = bm.id_stock
    WHERE w.status = 'проведен'
      AND w.written_at >= DATE '2025-04-01'
      AND w.written_at < DATE '2025-07-01'
    GROUP BY bs.id_store
),
inventories AS (
    -- магазин -> инвентаризация -> позиция инвентаризации
    SELECT i.id_store,
           count(DISTINCT i.id) AS docs,
           sum(ii.diff)         AS diff
    FROM inventory i
    JOIN inventory_item ii ON ii.id_inventory = i.id
    WHERE i.status = 'утверждена'
      AND i.inv_date >= DATE '2025-04-01'
      AND i.inv_date <= DATE '2025-07-31'
    GROUP BY i.id_store
),
promo_lines AS (
    -- магазин -> касса -> смена -> чек -> позиция чека -> скидка по позиции
    SELECT cr.id_store,
           count(*) AS cnt
    FROM receipt_item_discount rid
    JOIN receipt_item ri ON ri.id = rid.id_receipt_item
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    JOIN cash_register cr ON cr.id = sh.id_register
    WHERE sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-04-01'
      AND r.issued_at < DATE '2025-07-01'
    GROUP BY cr.id_store
),
supplier_rank AS (
    -- магазин -> поставка -> поставщик, нумеруем поставщиков внутри магазина
    SELECT sp.id_store,
           sup.name,
           row_number() OVER (PARTITION BY sp.id_store
                              ORDER BY count(*) DESC, sup.name) AS rn
    FROM supply sp
    JOIN supplier sup ON sup.id = sp.id_supplier
    WHERE sp.status = 'проведен'
      AND sp.receipt_date >= DATE '2025-04-01'
      AND sp.receipt_date <= DATE '2025-07-31'
    GROUP BY sp.id_store, sup.name
)
SELECT
    st.name                         AS магазин,
    st.address                      AS адрес,
    st.format                       AS формат,
    st.status                       AS статус,
    sh.cnt                          AS смен,
    s.receipts                      AS чеков,
    s.amount                        AS выручка,
    coalesce(rf.docs, 0)            AS возвратов,
    coalesce(rf.amount, 0)          AS сумма_возвратов,
    coalesce(sp.docs, 0)            AS поставок,
    coalesce(sp.qty, 0)             AS принято,
    coalesce(wo.docs, 0)            AS актов_списания,
    coalesce(wo.qty, 0)             AS списано,
    coalesce(inv.docs, 0)           AS инвентаризаций,
    coalesce(inv.diff, 0)           AS расхождение,
    coalesce(pl.cnt, 0)             AS позиций_с_акцией,
    sr.name                         AS главный_поставщик,
    s.last_receipt                  AS последний_чек,
    rank() OVER (ORDER BY s.amount DESC) AS место_по_выручке
FROM sales s
JOIN store st ON st.id = s.id_store
LEFT JOIN shifts sh      ON sh.id_store = s.id_store
LEFT JOIN refunds rf     ON rf.id_store = s.id_store
LEFT JOIN supplies sp    ON sp.id_store = s.id_store
LEFT JOIN written_off wo ON wo.id_store = s.id_store
LEFT JOIN inventories inv ON inv.id_store = s.id_store
LEFT JOIN promo_lines pl ON pl.id_store = s.id_store
LEFT JOIN supplier_rank sr ON sr.id_store = s.id_store AND sr.rn = 1
ORDER BY s.amount DESC;