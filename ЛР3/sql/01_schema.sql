DROP TABLE IF EXISTS
    receipt_item_discount, promo_store, promo_product,
    batch_movement, stock_adjustment, inventory_item, inventory,
    write_off, refund_item, refund, receipt_item, receipt,
    cash_shift, cash_register, price, batch_stock, batch,
    supply_item, supply, promo, employee, warehouse, store,
    supplier, product, product_category
CASCADE;

DROP TYPE IF EXISTS
    tp_unit, tp_entity_status, tp_store_format, tp_warehouse_type,
    tp_position, tp_doc_status, tp_supply_item_status, tp_batch_status,
    tp_currency, tp_move_op, tp_shift_status, tp_receipt_kind,
    tp_payment, tp_item_status, tp_refund_reason, tp_writeoff_reason,
    tp_inventory_status, tp_adjustment_type, tp_promo_kind
CASCADE;

CREATE TYPE tp_unit              AS ENUM ('шт', 'кг', 'л', 'упак');
CREATE TYPE tp_entity_status     AS ENUM ('активен', 'приостановлен', 'архив');
CREATE TYPE tp_store_format      AS ENUM ('магазин у дома', 'супермаркет', 'гипермаркет');
CREATE TYPE tp_warehouse_type    AS ENUM ('распределительный', 'транзитный');
CREATE TYPE tp_position          AS ENUM ('кассир', 'кладовщик', 'товаровед', 'управляющий', 'директор');
CREATE TYPE tp_doc_status        AS ENUM ('черновик', 'проведен', 'отменен');
CREATE TYPE tp_supply_item_status AS ENUM ('принята', 'расхождение', 'отклонена');
CREATE TYPE tp_batch_status      AS ENUM ('годная', 'просрочена', 'заблокирована');
CREATE TYPE tp_currency          AS ENUM ('RUB');
CREATE TYPE tp_move_op           AS ENUM ('приход', 'продажа', 'возврат', 'списание', 'корректировка');
CREATE TYPE tp_shift_status      AS ENUM ('открыта', 'закрыта');
CREATE TYPE tp_receipt_kind      AS ENUM ('продажа', 'коррекция');
CREATE TYPE tp_payment           AS ENUM ('наличные', 'карта', 'СБП');
CREATE TYPE tp_item_status       AS ENUM ('продана', 'сторнирована');
CREATE TYPE tp_refund_reason     AS ENUM ('брак', 'не подошел товар', 'ошибка кассира', 'прочее');
CREATE TYPE tp_writeoff_reason   AS ENUM ('просрочка', 'повреждение', 'утрата', 'недостача');
CREATE TYPE tp_inventory_status  AS ENUM ('черновик', 'утверждена');
CREATE TYPE tp_adjustment_type   AS ENUM ('излишек', 'недостача');
CREATE TYPE tp_promo_kind        AS ENUM ('скидка', 'спеццена', 'N за сумму');

CREATE TABLE product_category (
    id        INTEGER          GENERATED ALWAYS AS IDENTITY,
    name      VARCHAR(60)      NOT NULL,
    id_parent INTEGER          NULL,
    status    tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_product_category PRIMARY KEY (id),
    CONSTRAINT ak_product_category UNIQUE (name),
    CONSTRAINT chk_pc_parent CHECK (id_parent IS NULL OR id_parent <> id),
    CONSTRAINT fk_pc_parent FOREIGN KEY (id_parent) REFERENCES product_category(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_pc_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_pc_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_pc_name_len CHECK (length(name) BETWEEN 3 AND 60),
    CONSTRAINT chk_pc_name_case CHECK (name ~ '^[А-ЯЁ][а-яё0-9 .,()/-]*$')
);

CREATE TABLE product (
    id          INTEGER          GENERATED ALWAYS AS IDENTITY,
    article     VARCHAR(20)      NOT NULL,
    name        VARCHAR(120)     NOT NULL,
    id_category INTEGER          NOT NULL,
    unit        tp_unit          NOT NULL,
    has_expiry  BOOLEAN          NOT NULL DEFAULT FALSE,
    status      tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_product PRIMARY KEY (id),
    CONSTRAINT ak_product_article UNIQUE (article),
    CONSTRAINT ak_product_name UNIQUE (name),
    CONSTRAINT fk_product_category FOREIGN KEY (id_category) REFERENCES product_category(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_pro_article_fmt CHECK (article ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
    CONSTRAINT chk_pro_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_pro_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_pro_name_len CHECK (length(name) BETWEEN 2 AND 120)
);

CREATE TABLE supplier (
    id         INTEGER          GENERATED ALWAYS AS IDENTITY,
    inn        CHAR(10)         NOT NULL,
    name       VARCHAR(120)     NOT NULL,
    requisites VARCHAR(200)     NOT NULL,
    contacts   VARCHAR(120)     NOT NULL,
    status     tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_supplier PRIMARY KEY (id),
    CONSTRAINT ak_supplier_inn UNIQUE (inn),
    CONSTRAINT ak_supplier_name UNIQUE (name),
    CONSTRAINT chk_supplier_inn CHECK (inn ~ '^[0-9]{10}$'),
    CONSTRAINT chk_sup_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_sup_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_sup_name_len CHECK (length(name) BETWEEN 2 AND 120)
);

CREATE TABLE store (
    id           INTEGER          GENERATED ALWAYS AS IDENTITY,
    store_number VARCHAR(20)      NOT NULL,
    name         VARCHAR(120)     NOT NULL,
    address      VARCHAR(200)     NOT NULL,
    format       tp_store_format  NOT NULL,
    status       tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_store PRIMARY KEY (id),
    CONSTRAINT ak_store_number UNIQUE (store_number),
    CONSTRAINT ak_store_name UNIQUE (name),
    CONSTRAINT chk_sto_store_number_fmt CHECK (store_number ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
    CONSTRAINT chk_sto_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_sto_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_sto_name_len CHECK (length(name) BETWEEN 2 AND 120),
    CONSTRAINT chk_sto_address_trim CHECK (address = btrim(address)),
    CONSTRAINT chk_sto_address_len CHECK (length(address) >= 5)
);

CREATE TABLE warehouse (
    id        INTEGER           GENERATED ALWAYS AS IDENTITY,
    wh_number VARCHAR(20)       NOT NULL,
    name      VARCHAR(120)      NOT NULL,
    address   VARCHAR(200)      NOT NULL,
    wh_type   tp_warehouse_type NOT NULL DEFAULT 'распределительный',
    status    tp_entity_status  NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_warehouse PRIMARY KEY (id),
    CONSTRAINT ak_warehouse_number UNIQUE (wh_number),
    CONSTRAINT ak_warehouse_name UNIQUE (name),
    CONSTRAINT chk_war_wh_number_fmt CHECK (wh_number ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
    CONSTRAINT chk_war_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_war_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_war_name_len CHECK (length(name) BETWEEN 2 AND 120),
    CONSTRAINT chk_war_address_trim CHECK (address = btrim(address)),
    CONSTRAINT chk_war_address_len CHECK (length(address) >= 5)
);

CREATE TABLE employee (
    id               INTEGER          GENERATED ALWAYS AS IDENTITY,
    personnel_number VARCHAR(20)      NOT NULL,
    fio              VARCHAR(60)      NOT NULL,
    position         tp_position      NOT NULL,
    id_store         INTEGER          NULL,
    status           tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_employee PRIMARY KEY (id),
    CONSTRAINT ak_employee_pnum UNIQUE (personnel_number),
    CONSTRAINT fk_employee_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_emp_personnel_number_fmt CHECK (personnel_number ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
    CONSTRAINT chk_emp_fio_trim CHECK (fio = btrim(fio)),
    CONSTRAINT chk_emp_fio_fmt CHECK (fio ~ '^[А-ЯЁ][а-яё-]+ [А-ЯЁ]\. ?[А-ЯЁ]\.$'
     OR fio ~ '^[А-ЯЁ][а-яё-]+( [А-ЯЁ][а-яё-]+){1,2}$')
);

CREATE TABLE promo (
    id            INTEGER          GENERATED ALWAYS AS IDENTITY,
    name          VARCHAR(120)     NOT NULL,
    start_date    DATE             NOT NULL,
    end_date      DATE             NULL,
    promo_kind    tp_promo_kind    NOT NULL,
    discount_pct  NUMERIC(5,2)     NULL,
    special_price NUMERIC(12,2)    NULL,
    units_count   INTEGER          NULL,
    fixed_price   NUMERIC(12,2)    NULL,
    rule_version  INTEGER          NOT NULL DEFAULT 1,
    status        tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_promo PRIMARY KEY (id),
    CONSTRAINT ak_promo UNIQUE (name, start_date),
    CONSTRAINT chk_promo_dates CHECK (end_date IS NULL OR end_date >= start_date),
    CONSTRAINT chk_promo_ver   CHECK (rule_version > 0),
    CONSTRAINT chk_promo_params CHECK (
        (promo_kind = 'скидка'     AND discount_pct  IS NOT NULL AND discount_pct > 0 AND discount_pct <= 100
                                   AND special_price IS NULL AND units_count IS NULL AND fixed_price IS NULL)
     OR (promo_kind = 'спеццена'   AND special_price IS NOT NULL AND special_price > 0
                                   AND discount_pct  IS NULL AND units_count IS NULL AND fixed_price IS NULL)
     OR (promo_kind = 'N за сумму' AND units_count IS NOT NULL AND units_count > 1
                                   AND fixed_price IS NOT NULL AND fixed_price > 0
                                   AND discount_pct IS NULL AND special_price IS NULL)),
    CONSTRAINT chk_pro_name_trim CHECK (name = btrim(name)),
    CONSTRAINT chk_pro_name_spaces CHECK (name !~ '\s\s'),
    CONSTRAINT chk_pro_name_len CHECK (length(name) BETWEEN 2 AND 120)
);

CREATE TABLE supply (
    id             INTEGER       GENERATED ALWAYS AS IDENTITY,
    supply_number  VARCHAR(30)   NOT NULL,
    supplier_doc   VARCHAR(30)   NOT NULL,
    receipt_date   DATE          NOT NULL,
    id_supplier    INTEGER       NOT NULL,
    id_store       INTEGER       NULL,
    id_warehouse   INTEGER       NULL,
    id_responsible INTEGER       NOT NULL,
    status         tp_doc_status NOT NULL DEFAULT 'черновик',
    CONSTRAINT pk_supply PRIMARY KEY (id),
    CONSTRAINT ak_supply_number UNIQUE (supply_number),
    CONSTRAINT chk_supply_date  CHECK (receipt_date <= CURRENT_DATE),
    CONSTRAINT chk_supply_place CHECK (num_nonnulls(id_store, id_warehouse) = 1),
    CONSTRAINT fk_supply_supplier FOREIGN KEY (id_supplier) REFERENCES supplier(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_supply_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_supply_warehouse FOREIGN KEY (id_warehouse) REFERENCES warehouse(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_supply_resp FOREIGN KEY (id_responsible) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_sup_supply_number_fmt CHECK (supply_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$'),
    CONSTRAINT chk_sup_supplier_doc_fmt CHECK (supplier_doc ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE supply_item (
    id_supply      INTEGER               NOT NULL,
    id_product     INTEGER               NOT NULL,
    qty_doc        NUMERIC(12,3)         NOT NULL,
    qty_fact       NUMERIC(12,3)         NOT NULL,
    discrepancy    NUMERIC(12,3)         GENERATED ALWAYS AS (qty_fact - qty_doc) STORED,
    purchase_price NUMERIC(12,2)         NOT NULL,
    status         tp_supply_item_status NOT NULL DEFAULT 'принята',
    CONSTRAINT pk_supply_item PRIMARY KEY (id_supply, id_product),
    CONSTRAINT chk_si_qty_doc  CHECK (qty_doc > 0),
    CONSTRAINT chk_si_qty_fact CHECK (qty_fact >= 0),
    CONSTRAINT chk_si_price    CHECK (purchase_price > 0),
    CONSTRAINT fk_si_supply FOREIGN KEY (id_supply) REFERENCES supply(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_si_product FOREIGN KEY (id_product) REFERENCES product(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE batch (
    id              INTEGER         GENERATED ALWAYS AS IDENTITY,
    id_product      INTEGER         NOT NULL,
    batch_number    VARCHAR(30)     NOT NULL,
    id_supply       INTEGER         NOT NULL,
    production_date DATE            NOT NULL,
    receipt_date    DATE            NOT NULL,
    expiry_date     DATE            NULL,
    qty_accepted    NUMERIC(12,3)   NOT NULL,
    status          tp_batch_status NOT NULL DEFAULT 'годная',
    CONSTRAINT pk_batch PRIMARY KEY (id),
    CONSTRAINT ak_batch UNIQUE (id_product, batch_number),
    CONSTRAINT chk_batch_qty    CHECK (qty_accepted > 0),
    CONSTRAINT chk_batch_dates  CHECK (receipt_date >= production_date),
    CONSTRAINT chk_batch_expiry CHECK (expiry_date IS NULL OR expiry_date >= production_date),
    CONSTRAINT fk_batch_supply_item FOREIGN KEY (id_supply, id_product)
        REFERENCES supply_item(id_supply, id_product)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_batch_product FOREIGN KEY (id_product) REFERENCES product(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_bat_batch_number_fmt CHECK (batch_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE batch_stock (
    id           INTEGER       GENERATED ALWAYS AS IDENTITY,
    id_batch     INTEGER       NOT NULL,
    id_store     INTEGER       NULL,
    id_warehouse INTEGER       NULL,
    qty          NUMERIC(12,3) NOT NULL DEFAULT 0,
    reserved     NUMERIC(12,3) NOT NULL DEFAULT 0,
    changed_at   TIMESTAMP     NOT NULL DEFAULT now(),
    CONSTRAINT pk_batch_stock PRIMARY KEY (id),
    CONSTRAINT ak_batch_stock UNIQUE NULLS NOT DISTINCT (id_batch, id_store, id_warehouse),
    CONSTRAINT chk_bs_place    CHECK (num_nonnulls(id_store, id_warehouse) = 1),
    CONSTRAINT chk_bs_qty      CHECK (qty >= 0),
    CONSTRAINT chk_bs_reserved CHECK (reserved >= 0 AND reserved <= qty),
    CONSTRAINT fk_bs_batch FOREIGN KEY (id_batch) REFERENCES batch(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bs_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bs_warehouse FOREIGN KEY (id_warehouse) REFERENCES warehouse(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE price (
    id         INTEGER       GENERATED ALWAYS AS IDENTITY,
    id_product INTEGER       NOT NULL,
    id_store   INTEGER       NOT NULL,
    start_date DATE          NOT NULL,
    end_date   DATE          NULL,
    value      NUMERIC(12,2) NOT NULL,
    currency   tp_currency   NOT NULL DEFAULT 'RUB',
    CONSTRAINT pk_price PRIMARY KEY (id),
    CONSTRAINT ak_price UNIQUE (id_product, id_store, start_date),
    CONSTRAINT chk_price_value CHECK (value > 0),
    CONSTRAINT chk_price_dates CHECK (end_date IS NULL OR end_date > start_date),
    CONSTRAINT fk_price_product FOREIGN KEY (id_product) REFERENCES product(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_price_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE cash_register (
    id            INTEGER          GENERATED ALWAYS AS IDENTITY,
    kkt_number    VARCHAR(20)      NOT NULL,
    id_store      INTEGER          NOT NULL,
    model         VARCHAR(120)     NOT NULL,
    serial_number VARCHAR(20)      NOT NULL,
    status        tp_entity_status NOT NULL DEFAULT 'активен',
    CONSTRAINT pk_cash_register PRIMARY KEY (id),
    CONSTRAINT ak_cr_kkt UNIQUE (kkt_number),
    CONSTRAINT ak_cr_serial UNIQUE (serial_number),
    CONSTRAINT fk_cr_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_cr_kkt_number_fmt CHECK (kkt_number ~ '^[A-Z0-9][A-Z0-9-]{1,19}$'),
    CONSTRAINT chk_cr_model_trim CHECK (model = btrim(model)),
    CONSTRAINT chk_cr_model_spaces CHECK (model !~ '\s\s'),
    CONSTRAINT chk_cr_model_len CHECK (length(model) BETWEEN 2 AND 120),
    CONSTRAINT chk_cr_serial_number_fmt CHECK (serial_number ~ '^[A-Z0-9][A-Z0-9-]{1,19}$')
);

CREATE TABLE cash_shift (
    id           INTEGER         GENERATED ALWAYS AS IDENTITY,
    id_register  INTEGER         NOT NULL,
    opened_at    TIMESTAMP       NOT NULL,
    closed_at    TIMESTAMP       NULL,
    id_cashier   INTEGER         NOT NULL,
    total_amount NUMERIC(12,2)   NOT NULL DEFAULT 0,
    status       tp_shift_status NOT NULL DEFAULT 'открыта',
    CONSTRAINT pk_cash_shift PRIMARY KEY (id),
    CONSTRAINT ak_cash_shift UNIQUE (id_register, opened_at),
    CONSTRAINT chk_cs_times CHECK (closed_at IS NULL OR closed_at > opened_at),
    CONSTRAINT chk_cs_total CHECK (total_amount >= 0),
    CONSTRAINT chk_cs_state CHECK (
        (status = 'открыта' AND closed_at IS NULL)
     OR (status = 'закрыта' AND closed_at IS NOT NULL)),
    CONSTRAINT fk_cs_register FOREIGN KEY (id_register) REFERENCES cash_register(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_cs_cashier FOREIGN KEY (id_cashier) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT exc_cash_shift_open EXCLUDE USING btree (id_register WITH =)
        WHERE (status = 'открыта')
);

CREATE TABLE receipt (
    id              INTEGER         GENERATED ALWAYS AS IDENTITY,
    id_shift        INTEGER         NOT NULL,
    receipt_number  VARCHAR(30)     NOT NULL,
    issued_at       TIMESTAMP       NOT NULL,
    receipt_kind    tp_receipt_kind NOT NULL DEFAULT 'продажа',
    id_corrected    INTEGER         NULL,
    total_amount    NUMERIC(12,2)   NOT NULL DEFAULT 0,
    discount_amount NUMERIC(12,2)   NOT NULL DEFAULT 0,
    payment_type    tp_payment      NOT NULL,
    CONSTRAINT pk_receipt PRIMARY KEY (id),
    CONSTRAINT ak_receipt UNIQUE (id_shift, receipt_number),
    CONSTRAINT chk_receipt_total CHECK (total_amount >= 0 AND discount_amount >= 0),
    CONSTRAINT chk_receipt_corr CHECK (
        (receipt_kind = 'коррекция' AND id_corrected IS NOT NULL)
     OR (receipt_kind = 'продажа'   AND id_corrected IS NULL)),
    CONSTRAINT fk_receipt_shift FOREIGN KEY (id_shift) REFERENCES cash_shift(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_receipt_corrected FOREIGN KEY (id_corrected) REFERENCES receipt(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_rec_receipt_number_fmt CHECK (receipt_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE receipt_item (
    id              INTEGER        GENERATED ALWAYS AS IDENTITY,
    id_receipt      INTEGER        NOT NULL,
    line_no         INTEGER        NOT NULL,
    id_product      INTEGER        NOT NULL,
    id_price        INTEGER        NULL,
    qty             NUMERIC(12,3)  NOT NULL,
    base_price      NUMERIC(12,2)  NOT NULL,
    applied_price   NUMERIC(12,2)  NOT NULL,
    discount_amount NUMERIC(12,2)  NOT NULL DEFAULT 0,
    line_total      NUMERIC(12,2)  NOT NULL,
    status          tp_item_status NOT NULL DEFAULT 'продана',
    id_promo        INTEGER REFERENCES promo(id),
    rule_version    INTEGER,
    CONSTRAINT chk_ri_promo CHECK (
        (id_promo IS NULL AND rule_version IS NULL) OR
        (id_promo IS NOT NULL AND rule_version IS NOT NULL AND rule_version > 0)),
    CONSTRAINT pk_receipt_item PRIMARY KEY (id),
    CONSTRAINT ak_receipt_item UNIQUE (id_receipt, line_no),
    CONSTRAINT chk_ri_line     CHECK (line_no > 0),
    CONSTRAINT chk_ri_qty      CHECK (qty > 0),
    CONSTRAINT chk_ri_prices   CHECK (base_price > 0 AND applied_price > 0 AND applied_price <= base_price),
    CONSTRAINT chk_ri_discount CHECK (discount_amount >= 0),
    CONSTRAINT fk_ri_receipt FOREIGN KEY (id_receipt) REFERENCES receipt(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_ri_product FOREIGN KEY (id_product) REFERENCES product(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_ri_price FOREIGN KEY (id_price) REFERENCES price(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE refund (
    id             INTEGER          GENERATED ALWAYS AS IDENTITY,
    refund_number  VARCHAR(30)      NOT NULL,
    refunded_at    TIMESTAMP        NOT NULL,
    id_receipt     INTEGER          NOT NULL,
    id_shift       INTEGER          NOT NULL,
    id_responsible INTEGER          NOT NULL,
    reason         tp_refund_reason NOT NULL,
    amount         NUMERIC(12,2)    NOT NULL,
    status         tp_doc_status    NOT NULL DEFAULT 'проведен',
    CONSTRAINT pk_refund PRIMARY KEY (id),
    CONSTRAINT ak_refund_number UNIQUE (refund_number),
    CONSTRAINT chk_refund_amount CHECK (amount > 0),
    CONSTRAINT fk_refund_receipt FOREIGN KEY (id_receipt) REFERENCES receipt(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_refund_shift FOREIGN KEY (id_shift) REFERENCES cash_shift(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_refund_resp FOREIGN KEY (id_responsible) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_ref_refund_number_fmt CHECK (refund_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE refund_item (
    id              INTEGER       GENERATED ALWAYS AS IDENTITY,
    id_refund       INTEGER       NOT NULL,
    id_receipt_item INTEGER       NOT NULL,
    qty             NUMERIC(12,3) NOT NULL,
    amount          NUMERIC(12,2) NOT NULL,
    CONSTRAINT pk_refund_item PRIMARY KEY (id),
    CONSTRAINT ak_refund_item UNIQUE (id_refund, id_receipt_item),
    CONSTRAINT chk_rfi_qty    CHECK (qty > 0),
    CONSTRAINT chk_rfi_amount CHECK (amount > 0),
    CONSTRAINT fk_rfi_refund FOREIGN KEY (id_refund) REFERENCES refund(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_rfi_item FOREIGN KEY (id_receipt_item) REFERENCES receipt_item(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE write_off (
    id             INTEGER            GENERATED ALWAYS AS IDENTITY,
    act_number     VARCHAR(30)        NOT NULL,
    written_at     TIMESTAMP          NOT NULL,
    reason         tp_writeoff_reason NOT NULL,
    id_responsible INTEGER            NOT NULL,
    status         tp_doc_status      NOT NULL DEFAULT 'проведен',
    CONSTRAINT pk_write_off PRIMARY KEY (id),
    CONSTRAINT ak_write_off_number UNIQUE (act_number),
    CONSTRAINT fk_wo_resp FOREIGN KEY (id_responsible) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_wo_act_number_fmt CHECK (act_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE inventory (
    id             INTEGER             GENERATED ALWAYS AS IDENTITY,
    id_store       INTEGER             NOT NULL,
    inv_date       DATE                NOT NULL,
    id_responsible INTEGER             NOT NULL,
    id_approver    INTEGER             NULL,
    approved_at    TIMESTAMP           NULL,
    status         tp_inventory_status NOT NULL DEFAULT 'черновик',
    planned_approver INTEGER REFERENCES employee(id),
    CONSTRAINT pk_inventory PRIMARY KEY (id),
    CONSTRAINT ak_inventory UNIQUE (id_store, inv_date),
    CONSTRAINT chk_inv_approver CHECK (id_approver IS NULL OR id_approver <> id_responsible),
    CONSTRAINT chk_inv_approved CHECK (
        (status = 'черновик'   AND id_approver IS NULL     AND approved_at IS NULL)
     OR (status = 'утверждена' AND id_approver IS NOT NULL AND approved_at IS NOT NULL)),
    CONSTRAINT fk_inv_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_inv_resp FOREIGN KEY (id_responsible) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_inv_approver FOREIGN KEY (id_approver) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE inventory_item (
    id_inventory INTEGER       NOT NULL,
    id_stock     INTEGER       NOT NULL,
    calc_qty     NUMERIC(12,3) NOT NULL,
    fact_qty     NUMERIC(12,3) NOT NULL,
    diff         NUMERIC(12,3) GENERATED ALWAYS AS (fact_qty - calc_qty) STORED,
    CONSTRAINT pk_inventory_item PRIMARY KEY (id_inventory, id_stock),
    CONSTRAINT chk_ii_qty CHECK (calc_qty >= 0 AND fact_qty >= 0),
    CONSTRAINT fk_ii_inventory FOREIGN KEY (id_inventory) REFERENCES inventory(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_ii_stock FOREIGN KEY (id_stock) REFERENCES batch_stock(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE stock_adjustment (
    id             INTEGER            GENERATED ALWAYS AS IDENTITY,
    adj_number     VARCHAR(30)        NOT NULL,
    adj_date       DATE               NOT NULL,
    id_inventory   INTEGER            NOT NULL,
    id_responsible INTEGER            NOT NULL,
    adj_type       tp_adjustment_type NOT NULL,
    status         tp_doc_status      NOT NULL DEFAULT 'проведен',
    CONSTRAINT pk_stock_adj PRIMARY KEY (id),
    CONSTRAINT ak_stock_adj UNIQUE (adj_number),
    CONSTRAINT fk_sa_inventory FOREIGN KEY (id_inventory) REFERENCES inventory(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_sa_resp FOREIGN KEY (id_responsible) REFERENCES employee(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_sa_adj_number_fmt CHECK (adj_number ~ '^[А-ЯЁA-Z0-9][А-ЯЁA-Z0-9./-]{1,29}$')
);

CREATE TABLE batch_movement (
    id              INTEGER       GENERATED ALWAYS AS IDENTITY,
    id_stock        INTEGER       NOT NULL,
    moved_at        TIMESTAMP     NOT NULL DEFAULT now(),
    op_type         tp_move_op    NOT NULL,
    qty_signed      NUMERIC(12,3) NOT NULL,
    id_supply       INTEGER       NULL,
    id_product      INTEGER       NULL,
    id_receipt_item INTEGER       NULL,
    id_refund       INTEGER       NULL,
    id_write_off    INTEGER       NULL,
    id_adjustment   INTEGER       NULL,
    CONSTRAINT pk_batch_movement PRIMARY KEY (id),
    CONSTRAINT chk_bm_qty CHECK (qty_signed <> 0),
    CONSTRAINT chk_bm_supply_pair CHECK (num_nonnulls(id_supply, id_product) IN (0, 2)),
    CONSTRAINT chk_bm_source CHECK (
        (CASE WHEN id_supply IS NOT NULL THEN 1 ELSE 0 END)
      + num_nonnulls(id_receipt_item, id_refund, id_write_off, id_adjustment) = 1),
    CONSTRAINT chk_bm_op CHECK (
        (op_type = 'приход'        AND id_supply       IS NOT NULL AND qty_signed > 0)
     OR (op_type = 'продажа'       AND id_receipt_item IS NOT NULL AND qty_signed < 0)
     OR (op_type = 'возврат'       AND id_refund       IS NOT NULL AND qty_signed > 0)
     OR (op_type = 'списание'      AND id_write_off    IS NOT NULL AND qty_signed < 0)
     OR (op_type = 'корректировка' AND id_adjustment   IS NOT NULL)),
    CONSTRAINT fk_bm_stock FOREIGN KEY (id_stock) REFERENCES batch_stock(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bm_supply_item FOREIGN KEY (id_supply, id_product)
        REFERENCES supply_item(id_supply, id_product)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bm_receipt_item FOREIGN KEY (id_receipt_item) REFERENCES receipt_item(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bm_refund FOREIGN KEY (id_refund) REFERENCES refund(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bm_write_off FOREIGN KEY (id_write_off) REFERENCES write_off(id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_bm_adjustment FOREIGN KEY (id_adjustment) REFERENCES stock_adjustment(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE promo_product (
    id_promo   INTEGER NOT NULL,
    id_product INTEGER NOT NULL,
    CONSTRAINT pk_promo_product PRIMARY KEY (id_promo, id_product),
    CONSTRAINT fk_pp_promo FOREIGN KEY (id_promo) REFERENCES promo(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_pp_product FOREIGN KEY (id_product) REFERENCES product(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE promo_store (
    id_promo INTEGER NOT NULL,
    id_store INTEGER NOT NULL,
    CONSTRAINT pk_promo_store PRIMARY KEY (id_promo, id_store),
    CONSTRAINT fk_ps_promo FOREIGN KEY (id_promo) REFERENCES promo(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_ps_store FOREIGN KEY (id_store) REFERENCES store(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE receipt_item_discount (
    id_receipt_item INTEGER       NOT NULL,
    id_promo        INTEGER       NOT NULL,
    rule_version    INTEGER       NOT NULL,
    discount_amount NUMERIC(12,2) NOT NULL,
    CONSTRAINT pk_ri_discount PRIMARY KEY (id_receipt_item, id_promo),
    CONSTRAINT chk_rid_amount  CHECK (discount_amount > 0),
    CONSTRAINT chk_rid_version CHECK (rule_version > 0),
    CONSTRAINT fk_rid_item FOREIGN KEY (id_receipt_item) REFERENCES receipt_item(id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_rid_promo FOREIGN KEY (id_promo) REFERENCES promo(id)
        ON UPDATE CASCADE ON DELETE RESTRICT
);
