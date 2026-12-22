-- Запрос 5
-- Получить отчёт о том, какие категории товаров в каких форматах магазинов продавались лучше
-- за первое полугодие 2025 года.
-- Категорию брать из товара, формат - из магазина кассы чека; учитывать продажи по чекам закрытых смен
-- с учётом возвратов.
-- Отчёт оформить матрицей: в строках - названия категорий, в столбцах - форматы магазинов,
-- на пересечении - выручка за полугодие; где продаж не было - 0.

WITH sold AS (
    -- категория -> товар -> позиция чека -> чек -> смена -> касса -> магазин
    SELECT p.id_category,
           st.format,
           sum(ri.line_total) AS amount
    FROM receipt_item ri
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    JOIN cash_register cr ON cr.id = sh.id_register
    JOIN store st ON st.id = cr.id_store
    JOIN product p ON p.id = ri.id_product
    WHERE ri.status = 'продана'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-01-01'
      AND r.issued_at < DATE '2025-07-01'
    GROUP BY p.id_category, st.format
),
returned AS (
    -- категория -> товар -> позиция чека -> позиция возврата -> возврат, магазин через кассу исходного чека
    SELECT p.id_category,
           st.format,
           sum(rfi.amount) AS amount
    FROM refund rf
    JOIN refund_item rfi ON rfi.id_refund = rf.id
    JOIN receipt_item ri ON ri.id = rfi.id_receipt_item
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    JOIN cash_register cr ON cr.id = sh.id_register
    JOIN store st ON st.id = cr.id_store
    JOIN product p ON p.id = ri.id_product
    WHERE rf.status = 'проведен'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-01-01'
      AND r.issued_at < DATE '2025-07-01'
    GROUP BY p.id_category, st.format
),
net AS (
    SELECT s.id_category,
           s.format,
           s.amount - coalesce(ret.amount, 0) AS amount
    FROM sold s
    LEFT JOIN returned ret ON ret.id_category = s.id_category
                          AND ret.format = s.format
)
SELECT
    c.name AS категория,
    coalesce(sum(CASE WHEN n.format = 'магазин у дома' THEN n.amount END), 0) AS "Магазин у дома",
    coalesce(sum(CASE WHEN n.format = 'супермаркет'    THEN n.amount END), 0) AS "Супермаркет",
    coalesce(sum(CASE WHEN n.format = 'гипермаркет'    THEN n.amount END), 0) AS "Гипермаркет"
FROM product_category c
LEFT JOIN net n ON n.id_category = c.id
GROUP BY c.name
ORDER BY c.name;