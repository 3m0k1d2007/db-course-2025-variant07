# Diff «было → стало» для Задания 4 (152-ФЗ)

Задача заказчика:  
> *«Хотим шифровать / маскировать персональные данные пациентов (152-ФЗ), как это отразить в схеме?»*

## 1. Схема таблицы `patients` — diff

```diff
 CREATE TABLE patients (
     patient_id             BIGSERIAL PRIMARY KEY,
-    last_name              VARCHAR(100) NOT NULL,
-    first_name             VARCHAR(100) NOT NULL,
-    middle_name            VARCHAR(100),
+    last_name_enc          BYTEA NOT NULL,         -- AES-256 (pgcrypto)
+    first_name_enc         BYTEA NOT NULL,         -- AES-256 (pgcrypto)
+    middle_name_enc        BYTEA,                  -- AES-256 (pgcrypto)
     birth_date             DATE NOT NULL,
-    phone                  VARCHAR(25) NOT NULL,
-    email                  VARCHAR(150),
-    passport_data          VARCHAR(100),
-    snils                  VARCHAR(20),
-    address                TEXT,
+    phone_enc              BYTEA NOT NULL,         -- AES-256 (pgcrypto)
+    email_enc              BYTEA,                  -- AES-256 (pgcrypto)
+    passport_enc           BYTEA,                  -- AES-256 (pgcrypto)
+    snils_enc              BYTEA,                  -- AES-256 (pgcrypto)
+    address_enc            BYTEA,                  -- AES-256 (pgcrypto)
+    phone_hash             BYTEA NOT NULL,         -- HMAC-SHA256 blind index (поиск + UNIQUE)
+    email_hash             BYTEA,                  -- HMAC-SHA256 blind index
+    passport_hash          BYTEA,                  -- HMAC-SHA256 blind index
+    full_name_masked       VARCHAR(150),           -- «Смирнова А. В.»
+    phone_masked           VARCHAR(30),            -- «+* (***) ***-4567»
+    passport_masked        VARCHAR(30),            -- «**** **3456»
+    encryption_key_version SMALLINT NOT NULL DEFAULT 1,
+    pii_encrypted_at       TIMESTAMPTZ,
     consent_152fz          BOOLEAN NOT NULL DEFAULT TRUE,
     created_at             TIMESTAMPTZ NOT NULL DEFAULT NOW(),
     updated_at             TIMESTAMPTZ NOT NULL DEFAULT NOW()
 );
```

## 2. Индексы и поиск — diff

```diff
-CREATE INDEX idx_patients_name ON patients(last_name, first_name);
-ALTER TABLE patients ADD CONSTRAINT uq_patients_phone UNIQUE (phone);
+CREATE UNIQUE INDEX uq_patients_phone_hash  ON patients(phone_hash)    WHERE phone_hash IS NOT NULL;
+CREATE INDEX        idx_patients_email_hash ON patients(email_hash)    WHERE email_hash IS NOT NULL;
+CREATE INDEX        idx_patients_passport_h ON patients(passport_hash) WHERE passport_hash IS NOT NULL;
```

## 3. Доступ и представления — diff

```diff
-GRANT SELECT ON patients TO clinic_admin;
+REVOKE SELECT ON patients FROM clinic_admin;
+GRANT SELECT ON v_patients_masked TO clinic_admin;       -- только маскированные ПДн
+GRANT SELECT ON v_patients_decrypted TO clinic_doctor;   -- расшифровка при наличии app.encryption_key
+CREATE TABLE pii_access_log (...);                       -- журнал обращений к ПДн
```

## 4. Почему именно так

1. **Безопасная миграция без простоя (Expand and Contract):** в `variant7_zadanie4.sql` сначала добавляются новые колонки и выполняется `UPDATE` (backfill). Шаг `DROP COLUMN` старых открытых полей намеренно вынесен в отдельный закомментированный блок (Шаг 5), чтобы его выполнили только после переключения кода приложения и зависимых представлений.
2. **Не храним ключи в БД:** `app.encryption_key` и `app.hash_pepper` передаются из внешнего хранилища секретов (KMS / Vault / env) в сессию PostgreSQL.
3. **Поиск без потери производительности:** поскольку `pgp_sym_encrypt` использует случайную соль, по `*_enc` нельзя строить обычный `UNIQUE`/B-tree индекс. Для точного поиска по телефону, email и паспорту используются детерминированные **blind-index** колонки (`HMAC-SHA256`).
4. **Маскирование и принцип минимальных привилегий:** роль `clinic_admin` и отчёты работают с `v_patients_masked` (`Смирнова А. В.`, `+* (***) ***-4567`, `**** **3456`).
5. **Ротация ключей:** поле `encryption_key_version` позволяет поэтапно перешифровать старые записи новым ключом без блокировки всей таблицы.
