-- Запрос 1
-- Получить информацию о движении товаров по категориям за 2025 год (с 1 января по 31 декабря).
-- Продажи считать по позициям чеков закрытых кассовых смен; возвраты уменьшают проданное количество и выручку.
-- Поступление - по проведённым поставкам, списание - по проведённым актам, инвентаризацию учитывать только в статусе утверждён.
-- Отчёт представить в виде:
-- название категории; число товаров в категории;
-- число проведённых поставок с товарами категории; количество поступившего товара;
-- количество зарегистрированных партий; количество проданного товара; выручка от продаж;
-- число оформленных возвратов; количество возвращённого товара;
-- число актов списания; количество списанного товара;
-- число утверждённых инвентаризаций с участием товаров категории;
-- суммарное расхождение инвентаризации (факт минус учёт);
-- число акций, действовавших по товарам категории в 2025 году;
-- число партий с ненулевым остатком, срок годности которых истекает до 15 января 2026 года;
-- число товаров категории, не проданных ни разу за 2025 год.
-- Упорядочить по выручке по убыванию.

WITH sold AS (
    -- категория -> товар -> позиция чека -> чек -> смена
    SELECT p.id_category,
           sum(ri.qty)        AS qty,
           sum(ri.line_total) AS amount
    FROM receipt_item ri
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    JOIN product p ON p.id = ri.id_product
    WHERE ri.status = 'продана'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-01-01'
      AND r.issued_at < DATE '2026-01-01'
    GROUP BY p.id_category
),
sold_products AS (
    -- список товаров, у которых была хотя бы одна продажа в 2025 году
    SELECT DISTINCT ri.id_product
    FROM receipt_item ri
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    WHERE ri.status = 'продана'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2025-01-01'
      AND r.issued_at < DATE '2026-01-01'
),
never_sold AS (
    -- товар -> список проданных товаров, остаются только непопавшие в него
    SELECT p.id_category,
           count(*) AS cnt
    FROM product p
    LEFT JOIN sold_products sp ON sp.id_product = p.id
    WHERE sp.id_product IS NULL
    GROUP BY p.id_category
),
returned AS (
    -- категория -> товар -> позиция чека -> позиция возврата -> возврат -> смена
    SELECT p.id_category,
           count(DISTINCT rf.id) AS docs,
           sum(rfi.qty)          AS qty,
           sum(rfi.amount)       AS amount
    FROM refund rf
    JOIN refund_item rfi ON rfi.id_refund = rf.id
    JOIN receipt_item ri ON ri.id = rfi.id_receipt_item
    JOIN cash_shift sh ON sh.id = rf.id_shift
    JOIN product p ON p.id = ri.id_product
    WHERE rf.status = 'проведен'
      AND sh.status = 'закрыта'
      AND rf.refunded_at >= DATE '2025-01-01'
      AND rf.refunded_at < DATE '2026-01-01'
    GROUP BY p.id_category
),
supplied AS (
    -- категория -> товар -> позиция поставки -> поставка
    SELECT p.id_category,
           count(DISTINCT s.id) AS docs,
           sum(si.qty_fact)     AS qty
    FROM supply s
    JOIN supply_item si ON si.id_supply = s.id
    JOIN product p ON p.id = si.id_product
    WHERE s.status = 'проведен'
      AND s.receipt_date >= DATE '2025-01-01'
      AND s.receipt_date <= DATE '2025-12-31'
    GROUP BY p.id_category
),
batches AS (
    -- категория -> товар -> партия
    SELECT p.id_category,
           count(*) AS cnt
    FROM batch b
    JOIN product p ON p.id = b.id_product
    WHERE b.receipt_date >= DATE '2025-01-01'
      AND b.receipt_date <= DATE '2025-12-31'
    GROUP BY p.id_category
),
written_off AS (
    -- категория -> товар -> партия -> остаток -> движение -> акт списания
    SELECT p.id_category,
           count(DISTINCT w.id)  AS docs,
           -sum(bm.qty_signed)   AS qty
    FROM write_off w
    JOIN batch_movement bm ON bm.id_write_off = w.id
    JOIN batch_stock bs ON bs.id = bm.id_stock
    JOIN batch b ON b.id = bs.id_batch
    JOIN product p ON p.id = b.id_product
    WHERE w.status = 'проведен'
      AND w.written_at >= DATE '2025-01-01'
      AND w.written_at < DATE '2026-01-01'
    GROUP BY p.id_category
),
inventoried AS (
    -- категория -> товар -> партия -> остаток -> позиция инвентаризации -> инвентаризация
    SELECT p.id_category,
           count(DISTINCT i.id) AS docs,
           sum(ii.diff)         AS diff
    FROM inventory i
    JOIN inventory_item ii ON ii.id_inventory = i.id
    JOIN batch_stock bs ON bs.id = ii.id_stock
    JOIN batch b ON b.id = bs.id_batch
    JOIN product p ON p.id = b.id_product
    WHERE i.status = 'утверждена'
      AND i.inv_date >= DATE '2025-01-01'
      AND i.inv_date <= DATE '2025-12-31'
    GROUP BY p.id_category
),
promos AS (
    -- категория -> товар -> товар в акции -> акция
    SELECT p.id_category,
           count(DISTINCT pr.id) AS cnt
    FROM promo pr
    JOIN promo_product pp ON pp.id_promo = pr.id
    JOIN product p ON p.id = pp.id_product
    WHERE pr.start_date <= DATE '2025-12-31'
      AND (pr.end_date IS NULL OR pr.end_date >= DATE '2025-01-01')
    GROUP BY p.id_category
),
expiring AS (
    -- категория -> товар -> партия -> остаток
    SELECT p.id_category,
           count(DISTINCT b.id) AS cnt
    FROM batch b
    JOIN batch_stock bs ON bs.id_batch = b.id
    JOIN product p ON p.id = b.id_product
    WHERE bs.qty > 0
      AND b.expiry_date IS NOT NULL
      AND b.expiry_date < DATE '2026-01-15'
    GROUP BY p.id_category
),
goods AS (
    -- категория -> товар
    SELECT p.id_category,
           count(*) AS cnt
    FROM product p
    GROUP BY p.id_category
)
SELECT
    c.name                                                      AS категория,
    coalesce(g.cnt, 0)                                          AS товаров,
    coalesce(sup.docs, 0)                                       AS поставок,
    coalesce(sup.qty, 0)                                        AS поступило,
    coalesce(b.cnt, 0)                                          AS партий,
    coalesce(s.qty, 0) - coalesce(ret.qty, 0)                   AS продано,
    coalesce(s.amount, 0) - coalesce(ret.amount, 0)             AS выручка,
    coalesce(ret.docs, 0)                                       AS возвратов,
    coalesce(ret.qty, 0)                                        AS возвращено_штук,
    coalesce(wo.docs, 0)                                        AS актов_списания,
    coalesce(wo.qty, 0)                                         AS списано,
    coalesce(inv.docs, 0)                                       AS инвентаризаций,
    coalesce(inv.diff, 0)                                       AS расхождение,
    coalesce(pm.cnt, 0)                                         AS акций,
    coalesce(exp.cnt, 0)                                        AS партий_истекает,
    coalesce(ns.cnt, 0)                                         AS товаров_без_продаж
FROM product_category c
LEFT JOIN goods g        ON g.id_category = c.id
LEFT JOIN supplied sup   ON sup.id_category = c.id
LEFT JOIN batches b      ON b.id_category = c.id
LEFT JOIN sold s         ON s.id_category = c.id
LEFT JOIN returned ret   ON ret.id_category = c.id
LEFT JOIN written_off wo ON wo.id_category = c.id
LEFT JOIN inventoried inv ON inv.id_category = c.id
LEFT JOIN promos pm      ON pm.id_category = c.id
LEFT JOIN expiring exp   ON exp.id_category = c.id
LEFT JOIN never_sold ns  ON ns.id_category = c.id
ORDER BY coalesce(s.amount, 0) - coalesce(ret.amount, 0) DESC;