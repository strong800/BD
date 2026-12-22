INSERT INTO store (store_number, name, address, format, status) VALUES
    ('M001', 'Пятнашечка на Ленина',   'г. Уфа, ул. Ленина, 15',        'супермаркет',    'активен'),
    ('M002', 'Пятнашечка на Горького', 'г. Уфа, ул. Горького, 42',      'магазин у дома', 'активен'),
    ('M003', 'Пятнашечка Сипайлово',   'г. Уфа, ул. Маршала Жукова, 8', 'гипермаркет',    'активен');

INSERT INTO warehouse (wh_number, name, address, wh_type, status) VALUES
    ('W001', 'РЦ Уфа-Север', 'г. Уфа, ул. Трамвайная, 2в', 'распределительный', 'активен'),
    ('W002', 'РЦ Уфа-Юг',    'г. Уфа, ул. Авроры, 11',     'транзитный',        'активен');

INSERT INTO supplier (inn, name, requisites, contacts, status) VALUES
    ('0276123456', 'ООО Молочный Дом',    'р/с 40702810100000000111, Банк Уралсиб', '+73472001001, mol@example.ru', 'активен'),
    ('0277234567', 'ООО Хлебозавод №5',   'р/с 40702810100000000222, Банк Открытие', '+73472001002, hleb@example.ru', 'активен'),
    ('0278345678', 'АО Бакалея-Трейд',    'р/с 40702810100000000333, Сбербанк',      '+73472001003, bak@example.ru',  'активен'),
    ('0279456789', 'ООО Фрукт-Импорт',    'р/с 40702810100000000444, ВТБ',           '+73472001004, fruit@example.ru','активен'),
    ('0270567891', 'ООО Бытовая Химия РБ','р/с 40702810100000000555, Сбербанк',      '+73472001005, him@example.ru',  'приостановлен');

INSERT INTO employee (personnel_number, fio, position, id_store, status) VALUES
    ('1001', 'Ишмуллин И. Р.',  'директор',    NULL, 'активен'),
    ('1002', 'Сафина Г. М.',    'товаровед',   NULL, 'активен'),
    ('1003', 'Гареев Р. Н.',    'кладовщик',   NULL, 'активен'),
    ('2001', 'Петрова А. С.',   'управляющий', 1,    'активен'),
    ('2002', 'Козлов Д. А.',    'кассир',      1,    'активен'),
    ('2003', 'Миронова Е. В.',  'кассир',      1,    'активен'),
    ('2004', 'Ахметов Т. И.',   'кладовщик',   1,    'активен'),
    ('3001', 'Соколов П. П.',   'управляющий', 2,    'активен'),
    ('3002', 'Зайцева Л. Ю.',   'кассир',      2,    'активен'),
    ('3003', 'Нуриев А. Р.',    'кладовщик',   2,    'активен'),
    ('4001', 'Белова О. К.',    'управляющий', 3,    'активен'),
    ('4002', 'Хайруллин М. С.', 'кассир',      3,    'активен'),
    ('4003', 'Ефимова Н. Д.',   'кассир',      3,    'активен'),
    ('4004', 'Степанов В. Г.',  'кладовщик',   3,    'активен');

INSERT INTO product_category (name, id_parent, status) VALUES
    ('Продукты питания', NULL, 'активен'),
    ('Непродовольственные товары', NULL, 'активен');

INSERT INTO product_category (name, id_parent, status) VALUES
    ('Молочные продукты', 1, 'активен'),
    ('Хлебобулочные',     1, 'активен'),
    ('Бакалея',           1, 'активен'),
    ('Фрукты и овощи',    1, 'активен'),
    ('Бытовая химия',     2, 'активен');

INSERT INTO product (article, name, id_category, unit, has_expiry, status) VALUES
    ('100001', 'Молоко 3.2% 1 л', (SELECT id FROM product_category WHERE name = 'Молочные продукты'), 'шт', TRUE, 'активен'),
    ('100002', 'Кефир 2.5% 0.9 л', (SELECT id FROM product_category WHERE name = 'Молочные продукты'), 'шт', TRUE, 'активен'),
    ('100003', 'Сметана 20% 300 г', (SELECT id FROM product_category WHERE name = 'Молочные продукты'), 'шт', TRUE, 'активен'),
    ('100004', 'Творог 9% 200 г', (SELECT id FROM product_category WHERE name = 'Молочные продукты'), 'шт', TRUE, 'активен'),
    ('200001', 'Хлеб Дарницкий 700 г', (SELECT id FROM product_category WHERE name = 'Хлебобулочные'), 'шт', TRUE, 'активен'),
    ('200002', 'Батон нарезной 400 г', (SELECT id FROM product_category WHERE name = 'Хлебобулочные'), 'шт', TRUE, 'активен'),
    ('300001', 'Гречка ядрица 900 г', (SELECT id FROM product_category WHERE name = 'Бакалея'), 'шт', FALSE, 'активен'),
    ('300002', 'Рис длиннозерный 900 г', (SELECT id FROM product_category WHERE name = 'Бакалея'), 'шт', FALSE, 'активен'),
    ('300003', 'Макароны спагетти 450 г', (SELECT id FROM product_category WHERE name = 'Бакалея'), 'шт', FALSE, 'активен'),
    ('300004', 'Сахар песок 1 кг', (SELECT id FROM product_category WHERE name = 'Бакалея'), 'шт', FALSE, 'активен'),
    ('300005', 'Масло подсолнечное 1 л', (SELECT id FROM product_category WHERE name = 'Бакалея'), 'шт', TRUE, 'активен'),
    ('400001', 'Яблоки Голден', (SELECT id FROM product_category WHERE name = 'Фрукты и овощи'), 'кг', TRUE, 'активен'),
    ('400002', 'Бананы', (SELECT id FROM product_category WHERE name = 'Фрукты и овощи'), 'кг', TRUE, 'активен'),
    ('400003', 'Картофель', (SELECT id FROM product_category WHERE name = 'Фрукты и овощи'), 'кг', FALSE, 'активен'),
    ('500001', 'Порошок стиральный 3 кг', (SELECT id FROM product_category WHERE name = 'Бытовая химия'), 'шт', FALSE, 'активен'),
    ('500002', 'Средство для посуды 500 мл', (SELECT id FROM product_category WHERE name = 'Бытовая химия'), 'шт', FALSE, 'активен');

INSERT INTO cash_register (kkt_number, id_store, model, serial_number, status) VALUES
    ('KKT-0001', 1, 'АТОЛ 91Ф',   'SN-0001', 'активен'),
    ('KKT-0002', 1, 'АТОЛ 91Ф',   'SN-0002', 'активен'),
    ('KKT-0003', 2, 'Эвотор 7.2', 'SN-0003', 'активен'),
    ('KKT-0004', 3, 'АТОЛ 92Ф',   'SN-0004', 'активен'),
    ('KKT-0005', 3, 'АТОЛ 92Ф',   'SN-0005', 'активен'),
    ('KKT-0006', 3, 'Эвотор 7.3', 'SN-0006', 'приостановлен');

INSERT INTO price (id_product, id_store, start_date, end_date, value, currency)
SELECT p.id, s.id, DATE_TRUNC('year', CURRENT_DATE)::date, NULL,
       ROUND((CASE c.name
                WHEN 'Молочные продукты' THEN 85
                WHEN 'Хлебобулочные'     THEN 45
                WHEN 'Бакалея'           THEN 120
                WHEN 'Фрукты и овощи'    THEN 95
                ELSE 260
              END * (1 + 0.05 * (s.id - 1)))::numeric, 2),
       'RUB'
FROM product p
JOIN product_category c ON c.id = p.id_category
CROSS JOIN store s;

INSERT INTO promo (name, start_date, end_date, promo_kind, discount_pct, special_price,
                   units_count, fixed_price, rule_version, status) VALUES
    ('Молочная неделя',  CURRENT_DATE - 10, CURRENT_DATE + 20, 'скидка',     15.00, NULL, NULL, NULL,   1, 'активен'),
    ('Хлеб по 35',       CURRENT_DATE - 5,  CURRENT_DATE + 25, 'спеццена',   NULL,  35.00, NULL, NULL,  1, 'активен'),
    ('3 пачки за 300',   CURRENT_DATE - 3,  CURRENT_DATE + 27, 'N за сумму', NULL,  NULL,  3,   300.00, 1, 'активен');

INSERT INTO promo_product (id_promo, id_product)
SELECT 1, p.id FROM product p JOIN product_category c ON c.id = p.id_category
 WHERE c.name = 'Молочные продукты'
UNION ALL
SELECT 2, p.id FROM product p JOIN product_category c ON c.id = p.id_category
 WHERE c.name = 'Хлебобулочные'
UNION ALL
SELECT 3, p.id FROM product p WHERE p.article IN ('300001', '300002', '300003');

INSERT INTO promo_store (id_promo, id_store) VALUES
    (1, 1), (1, 2), (1, 3),
    (2, 1), (2, 3),
    (3, 3);

DO $$
DECLARE v_cnt INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_cnt FROM product;
    RAISE NOTICE 'Справочники загружены: товаров %, магазинов %, складов %, поставщиков %, сотрудников %, касс %, акций %',
        v_cnt,
        (SELECT COUNT(*) FROM store),
        (SELECT COUNT(*) FROM warehouse),
        (SELECT COUNT(*) FROM supplier),
        (SELECT COUNT(*) FROM employee),
        (SELECT COUNT(*) FROM cash_register),
        (SELECT COUNT(*) FROM promo);
    RAISE NOTICE 'Категорий товаров: %', (SELECT COUNT(*) FROM product_category);
END $$;
