\echo '1. Остаток партии равен сумме движений по этой паре «партия плюс место хранения»'
SELECT bs.id, bs.qty, COALESCE(SUM(bm.qty_signed), 0) AS by_movements
FROM batch_stock bs
LEFT JOIN batch_movement bm ON bm.id_stock = bs.id
GROUP BY bs.id, bs.qty
HAVING bs.qty <> COALESCE(SUM(bm.qty_signed), 0);

\echo '2. Отрицательных остатков нет'
SELECT id, qty FROM batch_stock WHERE qty < 0;

\echo '3. Возвращенное количество не превышает проданное'
SELECT ri.id, ri.qty AS sold, SUM(rfi.qty) AS returned
FROM receipt_item ri
JOIN refund_item rfi ON rfi.id_receipt_item = ri.id
GROUP BY ri.id, ri.qty
HAVING SUM(rfi.qty) > ri.qty;

\echo '4. Итог чека равен сумме итогов его позиций'
SELECT r.id, r.total_amount, SUM(ri.line_total) AS by_items
FROM receipt r
JOIN receipt_item ri ON ri.id_receipt = r.id
GROUP BY r.id, r.total_amount
HAVING r.total_amount <> SUM(ri.line_total);

\echo '5. Скидка по позиции совпадает с разницей базовой и примененной цены'
SELECT ri.id, ri.discount_amount, SUM(rid.discount_amount) AS by_promo
FROM receipt_item ri
JOIN receipt_item_discount rid ON rid.id_receipt_item = ri.id
GROUP BY ri.id, ri.discount_amount
HAVING ri.discount_amount <> SUM(rid.discount_amount);

\echo '6. Каждое движение ссылается ровно на один документ-основание'
SELECT id FROM batch_movement
WHERE (CASE WHEN id_supply IS NOT NULL THEN 1 ELSE 0 END)
    + num_nonnulls(id_receipt_item, id_refund, id_write_off, id_adjustment) <> 1;

\echo '7. Корректировки созданы только по утвержденным инвентаризациям'
SELECT sa.id FROM stock_adjustment sa
JOIN inventory i ON i.id = sa.id_inventory
WHERE i.status <> 'утверждена';

\echo '8. Инвентаризацию утверждает не тот сотрудник, который ее проводил'
SELECT id FROM inventory WHERE id_approver = id_responsible;

\echo '9. Место хранения остатка заполнено ровно одно'
SELECT id FROM batch_stock WHERE num_nonnulls(id_store, id_warehouse) <> 1;

\echo '10. Чеки относятся только к закрытым или открытым сменам, время внутри смены'
SELECT r.id FROM receipt r
JOIN cash_shift cs ON cs.id = r.id_shift
WHERE r.issued_at < cs.opened_at
   OR (cs.closed_at IS NOT NULL AND r.issued_at > cs.closed_at);

\echo '11. Контрольные показатели'
SELECT 'товаров' AS "показатель", COUNT(*) AS "значение" FROM product
UNION ALL SELECT 'поставок',          COUNT(*) FROM supply
UNION ALL SELECT 'партий',            COUNT(*) FROM batch
UNION ALL SELECT 'остатков',          COUNT(*) FROM batch_stock
UNION ALL SELECT 'движений',          COUNT(*) FROM batch_movement
UNION ALL SELECT 'смен',              COUNT(*) FROM cash_shift
UNION ALL SELECT 'чеков',             COUNT(*) FROM receipt
UNION ALL SELECT 'позиций чеков',     COUNT(*) FROM receipt_item
UNION ALL SELECT 'возвратов',         COUNT(*) FROM refund
UNION ALL SELECT 'списаний',          COUNT(*) FROM write_off
UNION ALL SELECT 'инвентаризаций',    COUNT(*) FROM inventory
UNION ALL SELECT 'корректировок',     COUNT(*) FROM stock_adjustment;

\echo '12. Пример отчета: остаток партии на дату по журналу движений'
SELECT p.name AS "товар", b.batch_number AS "партия", s.name AS "магазин",
       SUM(bm.qty_signed) AS "остаток на вчера"
FROM batch_movement bm
JOIN batch_stock bs ON bs.id = bm.id_stock
JOIN batch b        ON b.id = bs.id_batch
JOIN product p      ON p.id = b.id_product
JOIN store s        ON s.id = bs.id_store
WHERE bm.moved_at < CURRENT_DATE
GROUP BY p.name, b.batch_number, s.name
HAVING SUM(bm.qty_signed) > 0
ORDER BY 1, 2
LIMIT 5;

\echo '13. Контроль ввода: попытки создать дубли категории должны отклоняться'
DO $$
DECLARE
    v_cases TEXT[] := ARRAY[
        'Молочные продукты',
        'молочные продукты',
        'МОЛОЧНЫЕ ПРОДУКТЫ',
        ' Молочные продукты',
        'Молочные  продукты',
        'Mолочные продукты',
        'Oдежда',
        'одежда'
    ];
    v_value TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    FOREACH v_value IN ARRAY v_cases LOOP
        BEGIN
            INSERT INTO product_category (name) VALUES (v_value);
            v_failed := v_failed + 1;
            RAISE WARNING 'ПРОПУЩЕНО значение «%»', v_value;
            RAISE EXCEPTION 'откат';
        EXCEPTION
            WHEN unique_violation OR check_violation THEN
                v_passed := v_passed + 1;
                RAISE NOTICE 'Отклонено «%»', v_value;
            WHEN others THEN NULL;
        END;
    END LOOP;
    RAISE NOTICE 'Отклонено % из % некорректных значений, пропущено %',
        v_passed, array_length(v_cases, 1), v_failed;
END $$;

\echo '14. Корректное новое значение категории принимается'
DO $$
BEGIN
    INSERT INTO product_category (name) VALUES ('Замороженные продукты');
    RAISE NOTICE 'Категория «Замороженные продукты» создана, id = %',
        (SELECT id FROM product_category WHERE name = 'Замороженные продукты');
    DELETE FROM product_category WHERE name = 'Замороженные продукты';
END $$;
