-- Запрос 4
-- Получить статистику по продажам сети за 2025 год в разрезе по месяцам. Отчёт должен содержать 12 строк.
-- Чек относить к месяцу по дате чека закрытой смены, поставку - по дате проведённой поставки,
-- списание - по дате акта, возврат - по дате возврата.
-- Отчёт представить в виде:
-- название месяца; номер месяца;
-- количество проданного товара; сумма продаж;
-- название, количество и сумма продаж товара, проданного наибольшее число раз в месяце;
-- название, количество и сумма продаж товара с наибольшей выручкой в месяце;
-- число разных проданных товаров; число проведённых поставок; количество списанного товара;
-- сумма продаж нарастающим итогом с начала года;
-- сумма продаж предыдущего месяца; изменение суммы продаж относительно предыдущего месяца, %.
-- Для января предыдущим месяцем считается декабрь 2024 года.
-- Упорядочить по номеру месяца.

WITH months AS (
    SELECT * FROM (VALUES
        (2024, 12, 'Декабрь 2024'),
        (2025,  1, 'Январь'),   (2025,  2, 'Февраль'), (2025,  3, 'Март'),
        (2025,  4, 'Апрель'),   (2025,  5, 'Май'),     (2025,  6, 'Июнь'),
        (2025,  7, 'Июль'),     (2025,  8, 'Август'),  (2025,  9, 'Сентябрь'),
        (2025, 10, 'Октябрь'),  (2025, 11, 'Ноябрь'),  (2025, 12, 'Декабрь')
    ) AS t(yr, num, name)
),
sold_lines AS (
    -- позиция чека -> чек -> смена, к каждой позиции приписаны год и месяц
    SELECT extract(year from r.issued_at)::int  AS year_num,
           extract(month from r.issued_at)::int AS month_num,
           ri.id_product,
           ri.qty,
           ri.line_total
    FROM receipt_item ri
    JOIN receipt r ON r.id = ri.id_receipt
    JOIN cash_shift sh ON sh.id = r.id_shift
    WHERE ri.status = 'продана'
      AND sh.status = 'закрыта'
      AND r.issued_at >= DATE '2024-12-01'
      AND r.issued_at < DATE '2026-01-01'
),
monthly AS (
    SELECT year_num,
           month_num,
           sum(qty)                   AS qty,
           sum(line_total)            AS amount,
           count(DISTINCT id_product) AS products
    FROM sold_lines
    GROUP BY year_num, month_num
),
product_month AS (
    SELECT year_num,
           month_num,
           id_product,
           count(*)        AS lines_cnt,
           sum(qty)        AS qty,
           sum(line_total) AS amount
    FROM sold_lines
    GROUP BY year_num, month_num, id_product
),
ranked_products AS (
    SELECT pm.*,
           row_number() OVER (PARTITION BY pm.year_num, pm.month_num
                              ORDER BY pm.lines_cnt DESC, pm.id_product) AS rn_by_count,
           row_number() OVER (PARTITION BY pm.year_num, pm.month_num
                              ORDER BY pm.amount DESC, pm.id_product)    AS rn_by_amount
    FROM product_month pm
),
supplies AS (
    -- поставка
    SELECT extract(year from sp.receipt_date)::int  AS year_num,
           extract(month from sp.receipt_date)::int AS month_num,
           count(*) AS docs
    FROM supply sp
    WHERE sp.status = 'проведен'
      AND sp.receipt_date >= DATE '2025-01-01'
      AND sp.receipt_date <= DATE '2025-12-31'
    GROUP BY 1, 2
),
write_offs AS (
    -- акт списания -> движение
    SELECT extract(year from w.written_at)::int  AS year_num,
           extract(month from w.written_at)::int AS month_num,
           -sum(bm.qty_signed) AS qty
    FROM write_off w
    JOIN batch_movement bm ON bm.id_write_off = w.id
    WHERE w.status = 'проведен'
      AND w.written_at >= DATE '2025-01-01'
      AND w.written_at < DATE '2026-01-01'
    GROUP BY 1, 2
),
report AS (
    SELECT
        m.yr,
        m.num,
        m.name,
        coalesce(mo.qty, 0)      AS продано,
        coalesce(mo.amount, 0)   AS сумма_продаж,
        pc.name                  AS частый_товар,
        rc.qty                   AS частый_товар_кол,
        rc.amount                AS частый_товар_сумма,
        pa.name                  AS топ_по_выручке,
        ra.qty                   AS топ_по_выручке_кол,
        ra.amount                AS топ_по_выручке_сумма,
        coalesce(mo.products, 0) AS разных_товаров,
        coalesce(sp.docs, 0)     AS поставок,
        coalesce(wo.qty, 0)      AS списано,
        sum(CASE WHEN m.yr = 2025 THEN coalesce(mo.amount, 0) ELSE 0 END)
            OVER (ORDER BY m.yr, m.num
                  ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS нарастающим_итогом,
        lag(coalesce(mo.amount, 0)) OVER (ORDER BY m.yr, m.num)     AS сумма_прошлого_месяца
    FROM months m
    LEFT JOIN monthly mo         ON mo.year_num = m.yr AND mo.month_num = m.num
    LEFT JOIN supplies sp        ON sp.year_num = m.yr AND sp.month_num = m.num
    LEFT JOIN write_offs wo      ON wo.year_num = m.yr AND wo.month_num = m.num
    LEFT JOIN ranked_products rc ON rc.year_num = m.yr AND rc.month_num = m.num
                                AND rc.rn_by_count = 1
    LEFT JOIN product pc         ON pc.id = rc.id_product
    LEFT JOIN ranked_products ra ON ra.year_num = m.yr AND ra.month_num = m.num
                                AND ra.rn_by_amount = 1
    LEFT JOIN product pa         ON pa.id = ra.id_product
)
SELECT
    r.name                  AS месяц,
    r.num                   AS номер,
    r.продано,
    r.сумма_продаж,
    r.частый_товар,
    r.частый_товар_кол,
    r.частый_товар_сумма,
    r.топ_по_выручке,
    r.топ_по_выручке_кол,
    r.топ_по_выручке_сумма,
    r.разных_товаров,
    r.поставок,
    r.списано,
    r.нарастающим_итогом,
    r.сумма_прошлого_месяца,
    round((r.сумма_продаж - r.сумма_прошлого_месяца) * 100.0
          / nullif(r.сумма_прошлого_месяца, 0), 1) AS изменение_процент
FROM report r
WHERE r.yr = 2025
ORDER BY r.num;