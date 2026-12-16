import argparse
import random
from datetime import date, datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP

import psycopg2
from psycopg2.extras import execute_values

TRANSACTIONAL_TABLES = [
    "receipt_item_discount", "batch_movement", "stock_adjustment",
    "inventory_item", "inventory", "write_off", "refund_item", "refund",
    "receipt_item", "receipt", "cash_shift", "batch_stock", "batch",
    "supply_item", "supply",
]

def money(value):
    return Decimal(value).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

def qty(value):
    return Decimal(value).quantize(Decimal("0.001"), rounding=ROUND_HALF_UP)

class DataGenerator:
    def __init__(self, conn, rnd, days, supplies, shifts_per_day):
        self.conn = conn
        self.cur = conn.cursor()
        self.rnd = rnd
        self.days = days
        self.supplies = supplies
        self.shiftsPerDay = shifts_per_day
        self.today = date.today()
        self.stock = {}
        self.writtenBatches = set()
        self.writeOffCount = 0
        self.inventoryCount = 0
        self.adjustmentCount = 0
        self.stockKey = {}
        self.batchInfo = {}
        self.stats = {}

    def fetch(self, sql, params=None):
        self.cur.execute(sql, params)
        return self.cur.fetchall()

    def one(self, sql, params=None):
        self.cur.execute(sql, params)
        row = self.cur.fetchone()
        return row[0] if row else None

    def count(self, table):
        return self.one(f"SELECT COUNT(*) FROM {table}")

    def truncate(self):
        self.cur.execute(
            "TRUNCATE TABLE " + ", ".join(TRANSACTIONAL_TABLES) + " RESTART IDENTITY CASCADE"
        )

    def loadReference(self):
        self.products = self.fetch(
            """SELECT p.id, p.article, p.name, c.name, p.unit, p.has_expiry
               FROM product p JOIN product_category c ON c.id = p.id_category
               WHERE p.status = 'активен'""")
        self.suppliers = [r[0] for r in self.fetch(
            "SELECT id FROM supplier WHERE status = 'активен'")]
        self.stores = [r[0] for r in self.fetch(
            "SELECT id FROM store WHERE status = 'активен'")]
        self.warehouses = [r[0] for r in self.fetch(
            "SELECT id FROM warehouse WHERE status = 'активен'")]
        self.registers = self.fetch(
            "SELECT id, id_store FROM cash_register WHERE status = 'активен'")
        self.cashiers = {}
        for storeId in self.stores:
            self.cashiers[storeId] = [r[0] for r in self.fetch(
                "SELECT id FROM employee WHERE position = 'кассир' AND id_store = %s AND status = 'активен'",
                (storeId,))]
        self.storekeepers = [r[0] for r in self.fetch(
            "SELECT id FROM employee WHERE position = 'кладовщик' AND status = 'активен'")]
        self.managers = [r[0] for r in self.fetch(
            "SELECT id FROM employee WHERE position IN ('управляющий', 'товаровед', 'директор') AND status = 'активен'")]
        self.prices = {}
        for pid, sid, prId, value in self.fetch(
                "SELECT id_product, id_store, id, value FROM price WHERE end_date IS NULL"):
            self.prices[(pid, sid)] = (prId, value)
        self.promoRules = {}
        for promoId, pType, pct, special, units, fixed, ver, pStart, pEnd in self.fetch(
                """SELECT id, promo_kind, discount_pct, special_price, units_count, fixed_price,
                          rule_version, start_date, end_date
                   FROM promo WHERE status = 'активен'"""):
            stores = {r[0] for r in self.fetch(
                "SELECT id_store FROM promo_store WHERE id_promo = %s", (promoId,))}
            prods = {r[0] for r in self.fetch(
                "SELECT id_product FROM promo_product WHERE id_promo = %s", (promoId,))}
            self.promoRules[promoId] = dict(
                kind=pType, pct=pct, special=special, units=units,
                fixed=fixed, version=ver, stores=stores, products=prods,
                start=pStart, end=pEnd)

    def spreadPromos(self):
        """Разносит акции по периоду генерации, чтобы они не копились в конце."""
        if not self.promoRules:
            return
        firstDay = self.today - timedelta(days=self.days)
        span = max(self.days - 40, 1)
        step = max(span // len(self.promoRules), 1)
        for index, (promoId, rule) in enumerate(sorted(self.promoRules.items())):
            start = firstDay + timedelta(days=index * step + 5)
            end = start + timedelta(days=min(step - 5, 60))
            if end > self.today:
                end = self.today
            if start >= end:
                continue
            self.cur.execute(
                "UPDATE promo SET start_date = %s, end_date = %s WHERE id = %s",
                (start, end, promoId))
            rule["start"] = start
            rule["end"] = end
        self.stats["Акции"] = len(self.promoRules)

    def getStock(self, batchId, storeId, warehouseId):
        key = (batchId, storeId, warehouseId)
        if key not in self.stockKey:
            stockId = self.one(
                """INSERT INTO batch_stock (id_batch, id_store, id_warehouse, qty, reserved, changed_at)
                   VALUES (%s, %s, %s, 0, 0, %s) RETURNING id""",
                (batchId, storeId, warehouseId, datetime.now()))
            self.stockKey[key] = stockId
            self.stock[stockId] = Decimal("0")
        return self.stockKey[key]

    def addMovement(self, stockId, movedAt, opType, qtySigned, **source):
        """Записывает движение и синхронно пересчитывает остаток партии."""
        newQty = self.stock[stockId] + qty(qtySigned)
        if newQty < 0:
            raise ValueError(f"Остаток {stockId} ушел в минус")
        columns = ["id_stock", "moved_at", "op_type", "qty_signed"]
        values = [stockId, movedAt, opType, qty(qtySigned)]
        for name, value in source.items():
            columns.append(name)
            values.append(value)
        self.cur.execute(
            f"INSERT INTO batch_movement ({', '.join(columns)}) "
            f"VALUES ({', '.join(['%s'] * len(values))})", values)
        self.stock[stockId] = newQty
        self.cur.execute(
            "UPDATE batch_stock SET qty = %s, changed_at = %s WHERE id = %s",
            (newQty, movedAt, stockId))

    def generateSupplies(self):
        created = 0
        for number in range(1, self.supplies + 1):
            receiptDate = self.today - timedelta(days=self.rnd.randint(1, self.days))
            toStore = self.rnd.random() < 0.75
            storeId = self.rnd.choice(self.stores) if toStore else None
            warehouseId = None if toStore else self.rnd.choice(self.warehouses)
            supplyId = self.one(
                """INSERT INTO supply (supply_number, supplier_doc, receipt_date, id_supplier,
                                       id_store, id_warehouse, id_responsible, status)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, 'проведен') RETURNING id""",
                (f"ПС-{number:05d}", f"ТОРГ12-{self.rnd.randint(1000, 9999)}", receiptDate,
                 self.rnd.choice(self.suppliers), storeId, warehouseId,
                 self.rnd.choice(self.storekeepers)))

            for product in self.rnd.sample(self.products, self.rnd.randint(3, 7)):
                productId, _, _, category, _, hasExpiry = product
                qtyDoc = qty(self.rnd.randint(20, 200))
                qtyFact = qtyDoc if self.rnd.random() < 0.85 else qty(qtyDoc - self.rnd.randint(1, 5))
                purchase = money(self.rnd.uniform(25, 400))
                self.cur.execute(
                    """INSERT INTO supply_item (id_supply, id_product, qty_doc, qty_fact,
                                                purchase_price, status)
                       VALUES (%s, %s, %s, %s, %s, %s)""",
                    (supplyId, productId, qtyDoc, qtyFact, purchase,
                     'принята' if qtyFact == qtyDoc else 'расхождение'))
                if qtyFact <= 0:
                    continue

                productionDate = receiptDate - timedelta(days=self.rnd.randint(0, 5))
                expiry = None
                if hasExpiry:
                    expiry = productionDate + timedelta(days=self.rnd.choice([5, 10, 20, 60, 180]))
                batchId = self.one(
                    """INSERT INTO batch (id_product, batch_number, id_supply, production_date,
                                          receipt_date, expiry_date, qty_accepted, status)
                       VALUES (%s, %s, %s, %s, %s, %s, %s, %s) RETURNING id""",
                    (productId, f"П-{supplyId:05d}-{productId:03d}", supplyId, productionDate,
                     receiptDate, expiry, qtyFact,
                     'просрочена' if expiry and expiry < self.today else 'годная'))
                self.batchInfo[batchId] = dict(
                    product=productId, store=storeId, warehouse=warehouseId,
                    expiry=expiry, receipt=receiptDate, category=category)

                stockId = self.getStock(batchId, storeId, warehouseId)
                movedAt = datetime.combine(receiptDate, datetime.min.time()) + timedelta(hours=8)
                self.addMovement(stockId, movedAt, 'приход', qtyFact,
                                 id_supply=supplyId, id_product=productId)
            created += 1
        self.stats["Поставки"] = created

    def pickBatchForSale(self, productId, storeId, needed, saleDate=None):
        """Выбирает партии магазина по правилу FIFO: сначала с ближайшим сроком годности."""
        candidates = []
        for batchId, info in self.batchInfo.items():
            if info["product"] != productId or info["store"] != storeId:
                continue
            if saleDate is not None and info["receipt"] > saleDate:
                continue
            stockId = self.stockKey.get((batchId, storeId, None))
            if stockId is None or self.stock[stockId] <= 0:
                continue
            candidates.append((info["expiry"] or date.max, info["receipt"], batchId, stockId))
        candidates.sort(key=lambda row: (row[0], row[1]))
        picked, left = [], qty(needed)
        for _, _, batchId, stockId in candidates:
            if left <= 0:
                break
            take = min(self.stock[stockId], left)
            if take > 0:
                picked.append((stockId, take))
                left -= take
        return picked if left <= 0 else []

    def applyPromo(self, productId, storeId, basePrice, lineQty, saleDate=None):
        """Возвращает (цена с учетом акции, id акции, версия правила) либо None."""
        for promoId, rule in self.promoRules.items():
            if storeId not in rule["stores"] or productId not in rule["products"]:
                continue
            if saleDate is not None:
                if rule["start"] > saleDate:
                    continue
                if rule["end"] is not None and rule["end"] < saleDate:
                    continue
            if rule["kind"] == 'скидка':
                applied = money(basePrice * (Decimal(100) - rule["pct"]) / Decimal(100))
            elif rule["kind"] == 'спеццена':
                applied = money(rule["special"])
            else:
                if lineQty < rule["units"]:
                    continue
                applied = money(rule["fixed"] / rule["units"])
            if applied < basePrice:
                return applied, promoId, rule["version"]
        return None

    def generateSales(self):
        receipts = items = refunds = 0
        for dayOffset in range(self.days, 0, -1):
            day = self.today - timedelta(days=dayOffset)
            self.writeOffExpired(day)
            if day.day == 1 and day.month in (1, 4, 7, 10):
                for storeId in self.stores:
                    self.makeInventory(storeId, day)
            for registerId, storeId in self.registers:
                if not self.cashiers.get(storeId):
                    continue
                for shiftNo in range(self.shiftsPerDay):
                    openedAt = datetime.combine(day, datetime.min.time()) + timedelta(hours=9 + shiftNo * 7)
                    closedAt = openedAt + timedelta(hours=6, minutes=self.rnd.randint(0, 50))
                    cashierId = self.rnd.choice(self.cashiers[storeId])
                    shiftId = self.one(
                        """INSERT INTO cash_shift (id_register, opened_at, closed_at, id_cashier,
                                                   total_amount, status)
                           VALUES (%s, %s, %s, %s, 0, 'закрыта') RETURNING id""",
                        (registerId, openedAt, closedAt, cashierId))

                    shiftTotal = Decimal("0")
                    for receiptNo in range(1, self.rnd.randint(4, 12)):
                        issuedAt = openedAt + timedelta(minutes=self.rnd.randint(5, 350))
                        receiptId = self.one(
                            """INSERT INTO receipt (id_shift, receipt_number, issued_at, receipt_kind,
                                                    total_amount, discount_amount, payment_type)
                               VALUES (%s, %s, %s, 'продажа', 0, 0, %s) RETURNING id""",
                            (shiftId, f"Ч-{receiptNo:04d}", issuedAt,
                             self.rnd.choice(['наличные', 'карта', 'карта', 'СБП'])))

                        receiptTotal = Decimal("0")
                        receiptDiscount = Decimal("0")
                        lineNo = 0
                        soldLines = []
                        for product in self.rnd.sample(self.products, self.rnd.randint(1, 5)):
                            productId = product[0]
                            priceRow = self.prices.get((productId, storeId))
                            if priceRow is None:
                                continue
                            priceId, basePrice = priceRow
                            lineQty = qty(self.rnd.randint(1, 4))
                            picked = self.pickBatchForSale(productId, storeId, lineQty, issuedAt.date())
                            if not picked:
                                continue

                            promo = self.applyPromo(productId, storeId, basePrice, lineQty, issuedAt.date())
                            if promo:
                                appliedPrice, promoId, ruleVersion = promo
                                usedPriceId = None if self.promoRules[promoId]["kind"] == 'спеццена' else priceId
                            else:
                                appliedPrice, promoId, ruleVersion = money(basePrice), None, None
                                usedPriceId = priceId

                            lineDiscount = money((basePrice - appliedPrice) * lineQty)
                            lineTotal = money(appliedPrice * lineQty)
                            lineNo += 1
                            itemId = self.one(
                                """INSERT INTO receipt_item (id_receipt, line_no, id_product, id_price,
                                        qty, base_price, applied_price, discount_amount, line_total, status,
                                        id_promo, rule_version)
                                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, 'продана', %s, %s) RETURNING id""",
                                (receiptId, lineNo, productId, usedPriceId, lineQty,
                                 money(basePrice), appliedPrice, lineDiscount, lineTotal, promoId, ruleVersion))
                            items += 1
                            if promoId and lineDiscount > 0:
                                self.cur.execute(
                                    """INSERT INTO receipt_item_discount
                                           (id_receipt_item, id_promo, rule_version, discount_amount)
                                       VALUES (%s, %s, %s, %s)""",
                                    (itemId, promoId, ruleVersion, lineDiscount))
                            for stockId, take in picked:
                                self.addMovement(stockId, issuedAt, 'продажа', -take,
                                                 id_receipt_item=itemId)
                            receiptTotal += lineTotal
                            receiptDiscount += lineDiscount
                            soldLines.append((itemId, lineQty, appliedPrice, picked))

                        if lineNo == 0:
                            self.cur.execute("DELETE FROM receipt WHERE id = %s", (receiptId,))
                            continue
                        self.cur.execute(
                            "UPDATE receipt SET total_amount = %s, discount_amount = %s WHERE id = %s",
                            (receiptTotal, receiptDiscount, receiptId))
                        shiftTotal += receiptTotal
                        receipts += 1

                        if soldLines and self.rnd.random() < 0.06:
                            refunds += self.makeRefund(receiptId, shiftId, storeId,
                                                       issuedAt, soldLines)
                    self.cur.execute(
                        "UPDATE cash_shift SET total_amount = %s WHERE id = %s",
                        (shiftTotal, shiftId))
        self.stats["Кассовые смены"] = self.count("cash_shift")
        self.stats["Чеки"] = receipts
        self.stats["Позиции чеков"] = items
        self.stats["Возвраты"] = refunds
        self.stats["Списания"] = self.writeOffCount
        self.stats["Инвентаризации"] = self.inventoryCount
        self.stats["Корректировки"] = self.adjustmentCount

    def makeRefund(self, receiptId, shiftId, storeId, issuedAt, soldLines):
        itemId, lineQty, appliedPrice, picked = self.rnd.choice(soldLines)
        refundQty = self.pickRefundQty(lineQty)
        refundedAt = issuedAt + timedelta(minutes=self.rnd.randint(10, 120))
        amount = money(appliedPrice * refundQty)
        responsible = self.rnd.choice(self.cashiers[storeId])
        refundNumber = f"ВЗ-{receiptId:06d}-{itemId:06d}"
        refundId = self.one(
            """INSERT INTO refund (refund_number, refunded_at, id_receipt, id_shift,
                                   id_responsible, reason, amount, status)
               VALUES (%s, %s, %s, %s, %s, %s, %s, 'проведен') RETURNING id""",
            (refundNumber, refundedAt, receiptId, shiftId, responsible,
             self.rnd.choice(['брак', 'не подошел товар', 'ошибка кассира', 'прочее']),
             amount))
        self.cur.execute(
            """INSERT INTO refund_item (id_refund, id_receipt_item, qty, amount)
               VALUES (%s, %s, %s, %s)""",
            (refundId, itemId, refundQty, amount))
        left = refundQty
        for stockId, taken in picked:
            if left <= 0:
                break
            back = min(taken, left)
            self.addMovement(stockId, refundedAt, 'возврат', back, id_refund=refundId)
            left -= back
        if left > 0:
            self.addMovement(picked[-1][0], refundedAt, 'возврат', left,
                             id_refund=refundId)
        return 1

    def pickRefundQty(self, lineQty):
        """Сколько единиц позиции вернули: чаще часть, реже всю позицию."""
        if lineQty <= 1 or lineQty != lineQty.to_integral_value():
            return lineQty
        maxQty = int(lineQty)
        weights = [maxQty - i for i in range(maxQty)]
        return qty(self.rnd.choices(range(1, maxQty + 1), weights=weights)[0])

    def writeOffExpired(self, day):
        moment = datetime.combine(day, datetime.min.time()) + timedelta(hours=10)
        for batchId, info in self.batchInfo.items():
            if batchId in self.writtenBatches:
                continue
            if not info["expiry"] or info["expiry"] >= day:
                continue
            if info["receipt"] > day:
                continue
            stockId = self.stockKey.get((batchId, info["store"], info["warehouse"]))
            if stockId is None or self.stock[stockId] <= 0:
                continue
            self.writeOffCount += 1
            writeOffId = self.one(
                """INSERT INTO write_off (act_number, written_at, reason, id_responsible, status)
                   VALUES (%s, %s, 'просрочка', %s, 'проведен') RETURNING id""",
                (f"СП-{self.writeOffCount:05d}", moment,
                 self.rnd.choice(self.storekeepers)))
            self.addMovement(stockId, moment, 'списание', -self.stock[stockId],
                             id_write_off=writeOffId)
            self.cur.execute("UPDATE batch SET status = 'просрочена' WHERE id = %s", (batchId,))
            self.writtenBatches.add(batchId)

    def makeInventory(self, storeId, invDate):
        responsible = self.rnd.choice(self.managers or self.storekeepers)
        approver = self.rnd.choice([e for e in self.managers if e != responsible]
                                  or [responsible])
        approvedAt = datetime.combine(invDate, datetime.min.time()) + timedelta(hours=19)

        storeStocks = []
        for key, stockId in self.stockKey.items():
            if key[1] != storeId or self.stock[stockId] <= 0:
                continue
            info = self.batchInfo.get(key[0])
            if info is None or info["receipt"] > invDate:
                continue
            storeStocks.append(stockId)
        if not storeStocks:
            return

        inventoryId = self.one(
            """INSERT INTO inventory (id_store, inv_date, id_responsible, id_approver,
                                      approved_at, status, planned_approver)
               VALUES (%s, %s, %s, %s, %s, 'утверждена', %s) RETURNING id""",
            (storeId, invDate, responsible, approver, approvedAt, approver))
        self.inventoryCount += 1

        diffs = []
        sample = self.rnd.sample(storeStocks, min(len(storeStocks), 25))
        for stockId in sample:
            calc = self.stock[stockId]
            fact = calc
            if self.rnd.random() < 0.2:
                delta = qty(self.rnd.choice([-2, -1, 1, 2]))
                fact = max(qty(0), calc + delta)
            self.cur.execute(
                """INSERT INTO inventory_item (id_inventory, id_stock, calc_qty, fact_qty)
                   VALUES (%s, %s, %s, %s)""",
                (inventoryId, stockId, calc, fact))
            if fact != calc:
                diffs.append((stockId, qty(fact - calc)))

        for kind, sign in (('излишек', 1), ('недостача', -1)):
            rows = [(st, d) for st, d in diffs if (d > 0) == (sign > 0)]
            if not rows:
                continue
            self.adjustmentCount += 1
            adjustmentId = self.one(
                """INSERT INTO stock_adjustment (adj_number, adj_date, id_inventory,
                                                 id_responsible, adj_type, status)
                   VALUES (%s, %s, %s, %s, %s, 'проведен') RETURNING id""",
                (f"КР-{self.adjustmentCount:05d}", invDate, inventoryId, responsible, kind))
            for stockId, delta in rows:
                self.addMovement(stockId, approvedAt, 'корректировка', delta,
                                 id_adjustment=adjustmentId)

    def report(self):
        self.stats["Позиции поставок"] = self.count("supply_item")
        self.stats["Партии"] = self.count("batch")
        self.stats["Остатки партий"] = self.count("batch_stock")
        self.stats["Движения партий"] = self.count("batch_movement")
        self.stats["Скидки по позициям"] = self.count("receipt_item_discount")
        print("\nСгенерировано:")
        for name, value in self.stats.items():
            print(f"  {name:<22} {value}")

    def run(self):
        self.truncate()
        self.loadReference()
        self.spreadPromos()
        self.generateSupplies()
        self.generateSales()
        self.report()

def main():
    parser = argparse.ArgumentParser(description="Генератор тестовых данных, вариант 71")
    parser.add_argument("--dsn", default="",
                        help="строка подключения; если не задана, берутся переменные "
                             "окружения PGHOST, PGPORT, PGUSER, PGDATABASE")
    parser.add_argument("--days", type=int, default=20, help="глубина истории в днях")
    parser.add_argument("--supplies", type=int, default=40, help="количество поставок")
    parser.add_argument("--shifts", type=int, default=1, help="смен на кассу в день")
    parser.add_argument("--seed", type=int, default=71, help="зерно генератора случайных чисел")
    args = parser.parse_args()

    rnd = random.Random(args.seed)
    conn = psycopg2.connect(args.dsn)
    try:
        generator = DataGenerator(conn, rnd, args.days, args.supplies, args.shifts)
        generator.run()
        conn.commit()
        print("\nДанные успешно записаны.")
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()

if __name__ == "__main__":
    main()
