/*
ЗАДАНИЕ 1. Продажа товара в открытой кассовой смене

При добавлении или изменении позиции чека проверить следующие условия.
1. Для магазина кассы на дату и время чека действует розничная цена товара.
2. Если указана акция, она действует на этот товар в момент продажи.
   В позиции зафиксированы фактическая цена и версия правила акции.
3. Количество не превышает суммарный доступный остаток партий товара
   в этом магазине.

Сначала списывать товар из партий с более ранним сроком годности.
При нарушении любого условия выдавать ошибку.
Обрабатывать в том числе вставку нескольких позиций одним запросом.
*/
CREATE OR REPLACE FUNCTION lr6_sale() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    sale record;
    expected numeric;
    batch_row record;
    remaining numeric;
    part numeric;
BEGIN
    IF TG_WHEN='BEFORE' THEN
        -- Проверяем смену старого и нового чека.
        FOR sale IN
            SELECT s.status FROM receipt r JOIN cash_shift s ON s.id=r.id_shift
            WHERE r.id IN (OLD.id_receipt,NEW.id_receipt) FOR UPDATE OF s
        LOOP
            IF sale.status='закрыта' THEN RAISE EXCEPTION 'Смена закрыта'; END IF;
        END LOOP;

        -- Отменяем прежнее списание при исправлении или удалении позиции.
        IF TG_OP<>'INSERT' THEN
            FOR batch_row IN
                DELETE FROM batch_movement WHERE id_receipt_item=OLD.id
                RETURNING id_stock,qty_signed
            LOOP
                UPDATE batch_stock SET qty=qty-batch_row.qty_signed,changed_at=now()
                WHERE id=batch_row.id_stock;
            END LOOP;
        END IF;
        IF TG_OP='DELETE' THEN RETURN OLD; END IF;

        -- Рассчитываем сумму позиции и скидку.
        NEW.line_total := round(NEW.applied_price*NEW.qty,2);
        NEW.discount_amount := round((NEW.base_price-NEW.applied_price)*NEW.qty,2);
        RETURN NEW;
    END IF;

    -- Находим розничную цену в магазине на дату продажи.
    SELECT k.id_store,r.issued_at,p.id AS price_id,p.value INTO sale
    FROM receipt r JOIN cash_shift s ON s.id=r.id_shift
    JOIN cash_register k ON k.id=s.id_register
    JOIN price p ON p.id_store=k.id_store AND p.id_product=NEW.id_product
    WHERE r.id=NEW.id_receipt AND p.start_date<=r.issued_at::date
      AND (p.end_date IS NULL OR p.end_date>r.issued_at::date)
    ORDER BY p.start_date DESC LIMIT 1;

    -- Определяем цену с учётом акции и версии правила.
    expected := sale.value;
    IF NEW.id_promo IS NOT NULL THEN
        SELECT CASE
            WHEN p.promo_kind='скидка' THEN round(sale.value*(100-p.discount_pct)/100,2)
            WHEN p.promo_kind='спеццена' THEN p.special_price
            WHEN NEW.qty>=p.units_count THEN round(p.fixed_price/p.units_count,2)
        END INTO expected
        FROM promo p JOIN promo_product t ON t.id_promo=p.id
        JOIN promo_store m ON m.id_promo=p.id
        WHERE p.id=NEW.id_promo AND p.rule_version=NEW.rule_version AND p.status='активен'
          AND t.id_product=NEW.id_product AND m.id_store=sale.id_store
          AND p.start_date<=sale.issued_at::date
          AND (p.end_date IS NULL OR p.end_date>=sale.issued_at::date);
    END IF;

    IF sale.value IS NULL OR sale.value<>NEW.base_price
       OR (NEW.id_price IS NOT NULL AND NEW.id_price<>sale.price_id)
       OR expected IS DISTINCT FROM NEW.applied_price
       OR (NEW.id_promo IS NOT NULL AND NEW.discount_amount<=0)
    THEN RAISE EXCEPTION 'Некорректная цена или акция'; END IF;

    -- Обновляем сведения о скидке по позиции.
    DELETE FROM receipt_item_discount WHERE id_receipt_item=NEW.id;
    IF NEW.id_promo IS NOT NULL THEN
        INSERT INTO receipt_item_discount(id_receipt_item,id_promo,rule_version,discount_amount)
        VALUES(NEW.id,NEW.id_promo,NEW.rule_version,NEW.discount_amount);
    END IF;

    -- Списываем свободный остаток, начиная с ближайшего срока годности.
    IF NEW.status='сторнирована' THEN RETURN NULL; END IF;
    remaining := NEW.qty;
    FOR batch_row IN
        SELECT st.id,st.qty-st.reserved AS available
        FROM batch_stock st JOIN batch b ON b.id=st.id_batch
        WHERE st.id_store=sale.id_store AND b.id_product=NEW.id_product AND st.qty>st.reserved
          AND b.status='годная' AND b.receipt_date<=sale.issued_at::date
          AND (b.expiry_date IS NULL OR b.expiry_date>=sale.issued_at::date)
        ORDER BY b.expiry_date NULLS LAST,b.receipt_date,b.id FOR UPDATE OF st
    LOOP
        part := least(remaining,batch_row.available);
        UPDATE batch_stock SET qty=qty-part,changed_at=now() WHERE id=batch_row.id;
        INSERT INTO batch_movement(id_stock,moved_at,op_type,qty_signed,id_receipt_item)
        VALUES(batch_row.id,sale.issued_at,'продажа',-part,NEW.id);
        remaining := remaining-part;
        EXIT WHEN remaining=0;
    END LOOP;
    IF remaining>0 THEN RAISE EXCEPTION 'Не хватает товара: %',remaining; END IF;
    RETURN NULL;
END $$;

/*
ЗАДАНИЕ 2. Закрытая кассовая смена и возвраты

После закрытия смены запретить изменение чека, добавление, изменение
и удаление его позиций, а также снятие отметки о закрытии смены.

При оформлении строк возврата проверить следующие условия.
1. Исходный чек относится к закрытой смене.
2. Возврат ссылается на позицию именно этого чека.
3. Суммарное количество возвратов по позиции не превышает проданное.
   Учитывать и прежние возвраты, и все строки текущего запроса,
   в том числе при вставке нескольких строк одновременно.

При нарушении любого правила выдавать ошибку.
*/
CREATE OR REPLACE FUNCTION lr6_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    sold numeric;
    returned numeric;
BEGIN
    -- Защищаем закрытую смену и её чеки.
    IF TG_TABLE_NAME='cash_shift' THEN
        IF OLD.status='закрыта' THEN RAISE EXCEPTION 'Смена закрыта'; END IF;
    ELSIF TG_TABLE_NAME='receipt' THEN
        PERFORM 1 FROM cash_shift WHERE id IN (OLD.id_shift,NEW.id_shift) FOR UPDATE;
        IF EXISTS (SELECT 1 FROM cash_shift WHERE id IN (OLD.id_shift,NEW.id_shift) AND status='закрыта')
        THEN RAISE EXCEPTION 'Смена закрыта'; END IF;

    -- Скидка рассчитывается только при изменении позиции.
    ELSIF TG_TABLE_NAME='receipt_item_discount' THEN
        RAISE EXCEPTION 'Измените акцию в позиции чека';

    -- Нельзя перенести оформленный возврат на другой чек.
    ELSIF TG_TABLE_NAME='refund' THEN
        IF (OLD.id_receipt,OLD.status) IS DISTINCT FROM (NEW.id_receipt,NEW.status)
           AND EXISTS (SELECT 1 FROM refund_item WHERE id_refund=OLD.id)
        THEN RAISE EXCEPTION 'Некорректный возврат'; END IF;

    ELSIF TG_TABLE_NAME='refund_item' THEN
        -- Ищем проданную позицию исходного чека закрытой смены.
        SELECT i.qty INTO sold
        FROM refund h JOIN receipt r ON r.id=h.id_receipt
        JOIN cash_shift s ON s.id=r.id_shift JOIN receipt_item i ON i.id_receipt=r.id
        WHERE h.id=NEW.id_refund AND h.status<>'отменен' AND s.status='закрыта'
          AND i.id=NEW.id_receipt_item AND i.status='продана' FOR UPDATE OF i,h;

        -- Учитываем и старые возвраты, и все строки текущего запроса.
        SELECT sum(f.qty) INTO returned FROM refund_item f JOIN refund h ON h.id=f.id_refund
        WHERE f.id_receipt_item=NEW.id_receipt_item AND h.status<>'отменен';
        IF sold IS NULL OR returned>sold THEN RAISE EXCEPTION 'Некорректный возврат'; END IF;
        RETURN NULL;
    END IF;
    IF TG_OP='DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END $$;

-- Подготовка позиции и списание товара.
CREATE OR REPLACE TRIGGER b_sale BEFORE INSERT OR UPDATE OR DELETE ON receipt_item
FOR EACH ROW EXECUTE FUNCTION lr6_sale();
CREATE OR REPLACE TRIGGER c_sale AFTER INSERT OR UPDATE ON receipt_item
FOR EACH ROW EXECUTE FUNCTION lr6_sale();

-- Защита смены и чека.
CREATE OR REPLACE TRIGGER guard_shift BEFORE UPDATE OR DELETE ON cash_shift
FOR EACH ROW EXECUTE FUNCTION lr6_guard();
CREATE OR REPLACE TRIGGER guard_receipt BEFORE INSERT OR UPDATE OR DELETE ON receipt
FOR EACH ROW EXECUTE FUNCTION lr6_guard();

-- Запрещаем прямую правку скидок. Вложенные действия триггера продажи разрешаем.
CREATE OR REPLACE TRIGGER guard_discount BEFORE INSERT OR UPDATE OR DELETE ON receipt_item_discount
FOR EACH ROW WHEN (pg_trigger_depth()=0) EXECUTE FUNCTION lr6_guard();

-- Контроль документа и строк возврата.
CREATE OR REPLACE TRIGGER guard_refund BEFORE UPDATE ON refund
FOR EACH ROW EXECUTE FUNCTION lr6_guard();
CREATE OR REPLACE TRIGGER check_return AFTER INSERT OR UPDATE ON refund_item
FOR EACH ROW EXECUTE FUNCTION lr6_guard();
