BEGIN;

INSERT INTO store(id,store_number,name,address,format) OVERRIDING SYSTEM VALUE
VALUES(-71,'T71','Тест ЛР6','Улица Тестовая','супермаркет');
INSERT INTO supply(id,supply_number,supplier_doc,receipt_date,id_supplier,id_store,id_responsible)
OVERRIDING SYSTEM VALUE VALUES(-71,'T71','D71',current_date,1,-71,2),
                             (-72,'T72','D72',current_date,1,-71,2);
INSERT INTO supply_item(id_supply,id_product,qty_doc,qty_fact,purchase_price)
VALUES(-71,1,3,0,50),(-72,1,2,0,50),(-72,2,4,0,60);

-- Тест 1. Проверяем приёмку без расхождений.
-- По накладной 3 единицы, приняли 3. Ожидаем ID приёмки −71 и 0 расхождений.
CALL receive_supply(-71,-71,NULL,ARRAY[3],ARRAY[current_date],ARRAY[current_date+10],NULL,NULL);

-- Тест 2. Проверяем приёмку двух товаров с недостачей по одному из них.
-- По накладной 2 и 4 единицы, приняли 2 и 3. Ожидаем ID −72 и 1 расхождение.
CALL receive_supply(-72,-71,NULL,ARRAY[2,3],ARRAY[current_date,current_date],
                    ARRAY[current_date+1,current_date+5],NULL,NULL);

-- Тест 3. Проверяем защиту от повторного прихода.
-- Снова проводим поставку −71. Ожидаем ошибку, поскольку она уже проведена.
DO $$
DECLARE doc int; n int;
BEGIN
    CALL receive_supply(-71,-71,NULL,ARRAY[3],ARRAY[current_date],ARRAY[current_date+10],doc,n);
EXCEPTION WHEN raise_exception THEN RAISE NOTICE '3. %',SQLERRM;
END $$;

-- Подготовка. Открываем смену, создаём чек и устанавливаем цену 100 рублей.
-- Для товара 1 действует скидка 20 % по правилу версии 3.
INSERT INTO cash_register(id,kkt_number,id_store,model,serial_number)
OVERRIDING SYSTEM VALUE VALUES(-71,'T71',-71,'Касса','T71');
INSERT INTO cash_shift(id,id_register,opened_at,id_cashier)
OVERRIDING SYSTEM VALUE VALUES(-71,-71,current_date,5);
INSERT INTO receipt(id,id_shift,receipt_number,issued_at,payment_type)
OVERRIDING SYSTEM VALUE VALUES(-71,-71,'T71',current_date+time '10:00','карта');
INSERT INTO price(id_product,id_store,start_date,value) VALUES(1,-71,current_date,100);
INSERT INTO promo(id,name,start_date,promo_kind,discount_pct,rule_version)
OVERRIDING SYSTEM VALUE VALUES(-71,'Тест ЛР6',current_date,'скидка',20,3);
INSERT INTO promo_product VALUES(-71,1);
INSERT INTO promo_store VALUES(-71,-71);

-- Тест 4. Проверяем вставку двух позиций одним запросом, скидку и порядок списания.
-- Продаём 2 единицы по 80 рублей и 1 за 100. Ожидаем скидку 40 рублей и версию 3.
-- Из партии с ближайшим сроком уйдут обе единицы, из следующей — одна. Остатки 0 и 2.
INSERT INTO receipt_item(id,id_receipt,line_no,id_product,qty,base_price,applied_price,id_promo,rule_version)
OVERRIDING SYSTEM VALUE VALUES(-71,-71,1,1,2,100,80,-71,3),(-72,-71,2,1,1,100,100,NULL,NULL);
SELECT * FROM receipt_item_discount WHERE id_receipt_item=-71;
SELECT b.expiry_date,s.qty FROM batch_stock s JOIN batch b ON b.id=s.id_batch
WHERE s.id_store=-71 AND b.id_product=1 ORDER BY b.expiry_date;

-- Тест 5. Проверяем изменение позиции до границы доступного остатка.
-- Во второй строке меняем 1 на 3. Всего продано 2 + 3 из 5, остаток равен 0.
UPDATE receipt_item SET qty=3 WHERE id=-72;
SELECT sum(s.qty) AS остаток FROM batch_stock s JOIN batch b ON b.id=s.id_batch
WHERE s.id_store=-71 AND b.id_product=1;

-- Тест 6. Проверяем отказ при нехватке товара.
-- Хотим продать 2 + 4 из 5. Ожидаем ошибку о нехватке одной единицы.
DO $$
BEGIN
    UPDATE receipt_item SET qty=4 WHERE id=-72;
EXCEPTION WHEN raise_exception THEN RAISE NOTICE '6. %',SQLERRM;
END $$;

-- Тест 7. Проверяем запрет удаления позиции после закрытия смены.
-- Смена должна закрыться, а попытка удалить первую позицию — вызвать ошибку.
UPDATE cash_shift SET status='закрыта',closed_at=current_date+time '11:00' WHERE id=-71;
DO $$
BEGIN
    DELETE FROM receipt_item WHERE id=-71;
EXCEPTION WHEN raise_exception THEN RAISE NOTICE '7. %',SQLERRM;
END $$;

-- Тест 8. Проверяем возврат всего проданного количества одним запросом.
-- По первой позиции продано 2 единицы. Возвращаем по 1 в двух документах. Ожидаем сумму 2.
INSERT INTO refund(id,refund_number,refunded_at,id_receipt,id_shift,id_responsible,reason,amount)
OVERRIDING SYSTEM VALUE VALUES(-71,'R71',now(),-71,-71,5,'прочее',80),
                             (-72,'R72',now(),-71,-71,5,'прочее',80);
INSERT INTO refund_item(id_refund,id_receipt_item,qty,amount)
VALUES(-71,-71,1,80),(-72,-71,1,80);
SELECT sum(qty) AS returned FROM refund_item WHERE id_receipt_item=-71;

-- Тест 9. Проверяем, учитывается ли первый документ при изменении второго возврата.
-- Увеличиваем возврат до 2 единиц. Вместе с другой строкой получится 3 из 2. Ожидаем ошибку.
DO $$
BEGIN
    UPDATE refund_item SET qty=2 WHERE id_refund=-72;
EXCEPTION WHEN raise_exception THEN RAISE NOTICE '9. %',SQLERRM;
END $$;

-- Тест 10. Проверяем утверждение инвентаризации с несколькими отклонениями.
-- В двух пустых партиях нашли по 1 единице. У третьей партии расхождений нет.
-- Ожидаем, что процедура вернёт 2 — число исправленных позиций.
INSERT INTO inventory(id,id_store,inv_date,id_responsible,planned_approver)
OVERRIDING SYSTEM VALUE VALUES(-71,-71,current_date,2,1);
INSERT INTO inventory_item(id_inventory,id_stock,calc_qty,fact_qty)
SELECT -71,id,qty,CASE WHEN qty=0 THEN 1 ELSE qty END FROM batch_stock WHERE id_store=-71;
CALL approve_inventory(-71,NULL);

-- Тест 11. Проверяем результат утверждения из теста 10.
-- Ожидаем статус «утверждена», ID сотрудника 1 в обоих полях и две строки «излишек».
SELECT status,planned_approver,id_approver FROM inventory WHERE id=-71;
SELECT adj_type FROM stock_adjustment WHERE id_inventory=-71;

-- Тест 12. Проверяем защиту от повторной корректировки остатков.
-- Ещё раз утверждаем тот же документ. Ожидаем ошибку о неготовности документа.
DO $$
DECLARE n int;
BEGIN
    CALL approve_inventory(-71,n);
EXCEPTION WHEN raise_exception THEN RAISE NOTICE '12. %',SQLERRM;
END $$;

ROLLBACK;
