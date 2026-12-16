BEGIN;

-- Подготовка. Третья накладная остаётся черновиком для тестов 4–6.
INSERT INTO store(id,store_number,name,address,format) OVERRIDING SYSTEM VALUE
VALUES(-601,'P601','Приёмка ЛР6','Улица Тестовая','супермаркет');

INSERT INTO supply(id,supply_number,supplier_doc,receipt_date,id_supplier,id_store,id_responsible)
OVERRIDING SYSTEM VALUE VALUES
    (-601,'P601','D601',current_date-3,1,-601,2),
    (-602,'P602','D602',current_date-3,1,-601,2),
    (-603,'P603','D603',current_date-1,1,-601,2);

INSERT INTO supply_item(id_supply,id_product,qty_doc,qty_fact,purchase_price)
VALUES(-601,1,3,0,50), (-602,1,2,0,50), (-602,2,4,0,60), (-603,1,3,0,50);

-- ПРОЦЕДУРА 1. Приёмка поставки

-- Тест 1. Принимаем 3 из 3. Ожидаем ID -601 и 0 расхождений.
CALL receive_supply(-601,-601,NULL,ARRAY[3],
    ARRAY[current_date-4],ARRAY[current_date+10],NULL,NULL);

-- Тест 2. Принимаем два товара. Вместо 4 единиц второго приняли 3.
-- Ожидаем ID -602, одно расхождение и разницу -1 по второму товару.
CALL receive_supply(-602,-601,NULL,ARRAY[2,3],
    ARRAY[current_date-4,current_date-4],ARRAY[current_date+1,current_date+5],NULL,NULL);

SELECT id_supply,id_product,qty_doc,qty_fact,discrepancy,status
FROM supply_item WHERE id_supply IN (-601,-602)
ORDER BY id_supply DESC,id_product;

-- Тест 3. Повторный приход по первой накладной должен быть отклонён.
DO $$
DECLARE doc int; n int;
BEGIN
    CALL receive_supply(-601,-601,NULL,ARRAY[3],
        ARRAY[current_date-4],ARRAY[current_date+10],doc,n);
    RAISE EXCEPTION 'Тест 3 не пройден. Поставка проведена повторно';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Проверьте поставку, её статус и место приёмки' THEN RAISE; END IF;
    RAISE NOTICE 'OK 3. %',SQLERRM;
END $$;

-- Тест 4. Передаём отрицательное количество товара 1.
DO $$
DECLARE doc int; n int;
BEGIN
    CALL receive_supply(-603,-601,NULL,ARRAY[-1],
        ARRAY[current_date-2],ARRAY[current_date+10],doc,n);
    RAISE EXCEPTION 'Тест 4 не пройден. Принято отрицательное количество';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Неверное количество товара 1' THEN RAISE; END IF;
    RAISE NOTICE 'OK 4. %',SQLERRM;
END $$;

-- Тест 5. Срок годности истёк за день до приёмки.
DO $$
DECLARE doc int; n int;
BEGIN
    CALL receive_supply(-603,-601,NULL,ARRAY[3],
        ARRAY[current_date-5],ARRAY[current_date-2],doc,n);
    RAISE EXCEPTION 'Тест 5 не пройден. Принята просроченная партия';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Проверьте даты партии товара 1' THEN RAISE; END IF;
    RAISE NOTICE 'OK 5. %',SQLERRM;
END $$;

-- Тест 6. В накладной одна позиция, а в массиве два количества.
DO $$
DECLARE doc int; n int;
BEGIN
    CALL receive_supply(-603,-601,NULL,ARRAY[3,1],
        ARRAY[current_date-2],ARRAY[current_date+10],doc,n);
    RAISE EXCEPTION 'Тест 6 не пройден. Лишнее количество не обнаружено';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Проверьте число позиций' THEN RAISE; END IF;
    RAISE NOTICE 'OK 6. %',SQLERRM;
END $$;

-- ПРОЦЕДУРА 2. Утверждение инвентаризации

-- Тест 7. Вчера фактические остатки совпали с учётными. Ожидаем 0 корректировок.
INSERT INTO inventory(id,id_store,inv_date,id_responsible,planned_approver)
OVERRIDING SYSTEM VALUE VALUES(-601,-601,current_date-1,2,1);
INSERT INTO inventory_item(id_inventory,id_stock,calc_qty,fact_qty)
SELECT -601,id,qty,qty FROM batch_stock WHERE id_store=-601;
CALL approve_inventory(-601,NULL);

-- Тест 8. Сегодня в первой партии недостача 1, во второй излишек 1.
-- Третья партия без изменений. До утверждения остатки равны 3, 2, 3.
INSERT INTO inventory(id,id_store,inv_date,id_responsible,planned_approver)
OVERRIDING SYSTEM VALUE VALUES(-602,-601,current_date,2,1);
INSERT INTO inventory_item(id_inventory,id_stock,calc_qty,fact_qty)
SELECT -602,s.id,s.qty,CASE WHEN b.id_supply=-601 THEN s.qty-1
                            WHEN b.id_product=1 THEN s.qty+1 ELSE s.qty END
FROM batch_stock s JOIN batch b ON b.id=s.id_batch WHERE s.id_store=-601;

SELECT i.id_stock,s.qty AS остаток_до,i.fact_qty AS факт,i.diff AS отклонение
FROM inventory_item i JOIN batch_stock s ON s.id=i.id_stock
WHERE i.id_inventory=-602 ORDER BY i.id_stock;

-- Ожидаем 2 корректировки. После утверждения остатки равны 2, 3, 3.
CALL approve_inventory(-602,NULL);

SELECT d.status,i.id_stock,i.calc_qty AS было,i.fact_qty AS факт,s.qty AS стало
FROM inventory d JOIN inventory_item i ON i.id_inventory=d.id
JOIN batch_stock s ON s.id=i.id_stock
WHERE d.id=-602 ORDER BY i.id_stock;

SELECT adj_number,adj_type FROM stock_adjustment WHERE id_inventory=-602;

-- Тест 9. Повторно утверждаем уже завершённую инвентаризацию.
DO $$
DECLARE n int;
BEGIN
    CALL approve_inventory(-602,n);
    RAISE EXCEPTION 'Тест 9 не пройден. Документ утверждён повторно';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM <> 'Инвентаризация не готова к утверждению' THEN RAISE; END IF;
    RAISE NOTICE 'OK 9. %',SQLERRM;
END $$;

-- Тест 10. После сверки остаток партии изменился. Утверждать старые данные нельзя.
DO $$
DECLARE stock_id int; n int;
BEGIN
    SELECT min(id) INTO stock_id FROM batch_stock WHERE id_store=-601;
    INSERT INTO inventory(id,id_store,inv_date,id_responsible,planned_approver)
    OVERRIDING SYSTEM VALUE VALUES(-603,-601,current_date-2,2,1);
    INSERT INTO inventory_item(id_inventory,id_stock,calc_qty,fact_qty)
    SELECT -603,id,qty,qty FROM batch_stock WHERE id=stock_id;

    UPDATE batch_stock SET qty=qty+1 WHERE id=stock_id;
    CALL approve_inventory(-603,n);
    RAISE EXCEPTION 'Тест 10 не пройден. Утверждены устаревшие остатки';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM IS DISTINCT FROM ('Проверьте остаток ' || stock_id) THEN RAISE; END IF;
    RAISE NOTICE 'OK 10. %',SQLERRM;
END $$;

-- Убираем тестовые записи.
ROLLBACK;
