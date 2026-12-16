/*
ПРОЦЕДУРА 1. Проведение приёмки поставки

Оформить поступление товара по документу поставки в магазин или на склад.
На вход передаются идентификатор поставки, место размещения и фактически
принятые количества по позициям.

1. Проверить, что поставка существует и ещё не проведена.
2. По каждой позиции создать или пополнить партию и обновить её остаток
   в выбранном месте хранения.
3. Сохранить в документе приёмки расхождения с количеством поставщика.

Вернуть идентификатор проведённой приёмки и число позиций с расхождениями.
Если поставка не найдена или уже проведена, выдать ошибку.
*/
CREATE OR REPLACE PROCEDURE receive_supply(
    IN p_supply int,        -- ID поставки
    IN p_store int,         -- ID магазина
    IN p_warehouse int,     -- ID склада
    IN amounts numeric[],   -- Принятые количества
    IN made date[],         -- Даты производства
    IN expires date[],      -- Сроки годности
    OUT acceptance_id int,  -- ID приёмки
    OUT differences int     -- Число расхождений
)
LANGUAGE plpgsql AS $$
DECLARE
    received date;          -- Дата приёмки
    item record;            -- Позиция поставки
    i int := 0;             -- Индекс массива
    fact numeric;           -- Принято товара
    lot int;                -- ID партии
    stock int;              -- ID остатка
BEGIN
    -- Проверяем, что поставка ещё не проведена и место приёмки совпадает с накладной.
    SELECT receipt_date INTO received FROM supply
    WHERE id=p_supply AND status='черновик'
      AND id_store IS NOT DISTINCT FROM p_store
      AND id_warehouse IS NOT DISTINCT FROM p_warehouse FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Проверьте поставку, её статус и место приёмки'; END IF;

    -- Сопоставляем позиции накладной с принятыми количествами по порядку ID товара.
    differences := 0;
    FOR item IN
        SELECT si.id_product,si.qty_doc,p.has_expiry
        FROM supply_item si JOIN product p ON p.id=si.id_product
        WHERE si.id_supply=p_supply ORDER BY si.id_product FOR UPDATE OF si
    LOOP
        i := i+1;
        fact := amounts[i];
        IF fact IS NULL OR fact<0 OR fact<>round(fact,3) OR fact>=1000000000
        THEN RAISE EXCEPTION 'Неверное количество товара %',item.id_product; END IF;

        -- Записываем принятое количество и считаем позиции с расхождениями.
        IF fact<>item.qty_doc THEN differences := differences+1; END IF;
        UPDATE supply_item SET qty_fact=fact,
            status=CASE WHEN fact=0 THEN 'отклонена'::tp_supply_item_status
                        WHEN fact=qty_doc THEN 'принята' ELSE 'расхождение' END
        WHERE id_supply=p_supply AND id_product=item.id_product;
        CONTINUE WHEN fact=0;

        -- Пополняем партию товара или создаём новую с указанными датами.
        UPDATE batch SET qty_accepted=qty_accepted+fact
        WHERE id_supply=p_supply AND id_product=item.id_product
          AND batch_number='LR6-'||p_supply RETURNING id INTO lot;
        IF NOT FOUND THEN
            IF made[i] IS NULL OR expires[i]<received OR (item.has_expiry AND expires[i] IS NULL)
            THEN RAISE EXCEPTION 'Проверьте даты партии товара %',item.id_product; END IF;
            INSERT INTO batch(id_product,batch_number,id_supply,production_date,receipt_date,expiry_date,qty_accepted)
            VALUES(item.id_product,'LR6-'||p_supply,p_supply,made[i],received,expires[i],fact)
            RETURNING id INTO lot;
        END IF;

        -- Обновляем остаток партии в магазине или на складе.
        UPDATE batch_stock SET qty=qty+fact,changed_at=now()
        WHERE id_batch=lot AND (id_store=p_store OR id_warehouse=p_warehouse)
        RETURNING id INTO stock;
        IF NOT FOUND THEN
            INSERT INTO batch_stock(id_batch,id_store,id_warehouse,qty)
            VALUES(lot,p_store,p_warehouse,fact) RETURNING id INTO stock;
        END IF;

        -- Регистрируем поступление товара по накладной.
        INSERT INTO batch_movement(id_stock,moved_at,op_type,qty_signed,id_supply,id_product)
        VALUES(stock,received,'приход',fact,p_supply,item.id_product);
    END LOOP;

    -- Проверяем, что обработали все позиции, и проводим поставку.
    IF i=0 OR i<>cardinality(amounts) THEN RAISE EXCEPTION 'Проверьте число позиций'; END IF;
    UPDATE supply SET status='проведен' WHERE id=p_supply RETURNING id INTO acceptance_id;
END $$;

/*
ПРОЦЕДУРА 2. Утверждение инвентаризации

Завершить инвентаризацию магазина по её идентификатору.
До вызова процедуры результаты сверки не меняют учётные остатки.

1. Проверить, что документ существует и готов к утверждению.
2. По каждой позиции с отклонением оформить документ корректировки
   партии и изменить её остаток.
3. Перевести инвентаризацию в статус «утверждена».

Вернуть количество скорректированных позиций.
Если документ не найден или не готов к утверждению, выдать ошибку.
*/
CREATE OR REPLACE PROCEDURE approve_inventory(
    IN p_inventory int,     -- ID инвентаризации
    OUT corrected int       -- Число корректировок
)
LANGUAGE plpgsql AS $$
DECLARE
    doc record;             -- Документ инвентаризации
    item record;            -- Позиция инвентаризации
    adj int;                -- ID корректировки
BEGIN
    -- Проверяем, что в черновике есть позиции и назначен другой действующий сотрудник.
    SELECT d.id_store,d.planned_approver INTO doc
    FROM inventory d JOIN employee e ON e.id=d.planned_approver
    WHERE d.id=p_inventory AND d.status='черновик' AND d.inv_date<=current_date
      AND e.status='активен' AND e.id<>d.id_responsible
      AND EXISTS (SELECT 1 FROM inventory_item WHERE id_inventory=d.id)
    FOR UPDATE OF d;
    IF NOT FOUND THEN RAISE EXCEPTION 'Инвентаризация не готова к утверждению'; END IF;

    -- Сверяем остатки партий магазина с данными на момент пересчёта.
    corrected := 0;
    FOR item IN
        SELECT i.*,s.qty,s.reserved,s.id_store
        FROM inventory_item i JOIN batch_stock s ON s.id=i.id_stock
        WHERE i.id_inventory=p_inventory FOR UPDATE OF i,s
    LOOP
        IF item.id_store IS DISTINCT FROM doc.id_store OR item.qty<>item.calc_qty
           OR item.fact_qty<item.reserved
        THEN RAISE EXCEPTION 'Проверьте остаток %',item.id_stock; END IF;
        CONTINUE WHEN item.diff=0;

        -- Оформляем излишек или недостачу только по позициям с отклонением.
        INSERT INTO stock_adjustment(adj_number,adj_date,id_inventory,id_responsible,adj_type)
        VALUES('INV-'||p_inventory||'-'||item.id_stock,current_date,p_inventory,doc.planned_approver,
            CASE WHEN item.diff>0 THEN 'излишек'::tp_adjustment_type ELSE 'недостача' END)
        RETURNING id INTO adj;

        -- Записываем движение партии и устанавливаем фактический остаток.
        INSERT INTO batch_movement(id_stock,op_type,qty_signed,id_adjustment)
        VALUES(item.id_stock,'корректировка',item.diff,adj);
        UPDATE batch_stock SET qty=item.fact_qty,changed_at=now() WHERE id=item.id_stock;
        corrected := corrected+1;
    END LOOP;

    -- Фиксируем дату утверждения и сотрудника, утвердившего инвентаризацию.
    UPDATE inventory SET status='утверждена',approved_at=now(),id_approver=doc.planned_approver
    WHERE id=p_inventory;
END $$;
