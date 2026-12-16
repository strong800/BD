DB ?= pyatnashechka
PGHOST ?= localhost
PGPORT ?= 5432
PGUSER ?= postgres
PSQL = psql -h $(PGHOST) -p $(PGPORT) -U $(PGUSER) -v ON_ERROR_STOP=1
DSN = postgresql://$(PGUSER)@$(PGHOST):$(PGPORT)/$(DB)

.PHONY: all rebuild schema seed data check drop psql

all: rebuild

rebuild:
	./rebuild.sh $(DB)

drop:
	$(PSQL) -d postgres -q -c "DROP DATABASE IF EXISTS $(DB) WITH (FORCE);"

schema:
	$(PSQL) -d $(DB) -q -f sql/01_schema.sql

seed:
	$(PSQL) -d $(DB) -q -f sql/02_seed.sql

data:
	PGHOST=$(PGHOST) PGPORT=$(PGPORT) PGUSER=$(PGUSER) PGDATABASE=$(DB) python3 generate_test_data.py

check:
	$(PSQL) -d $(DB) -f sql/03_check.sql

psql:
	$(PSQL) -d $(DB)
