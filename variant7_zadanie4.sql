-- ============================================================================
-- Вариант 7: Стоматология
-- Задание 4: Миграция для шифрования и маскирования ПДн пациентов (152-ФЗ)
-- СУБД: PostgreSQL 15+ (pgcrypto)
-- ============================================================================
-- Стратегия: Expand and Contract (без остановки сервиса).
--
-- ВАЖНО ПО БЕЗОПАСНОСТИ:
--   Ключ шифрования (app.encryption_key) и перец для хешей (app.hash_pepper)
--   НЕ хранятся в коде или таблицах БД. Перед запуском миграции передайте их
--   через переменные сессии (из KMS / Vault / .env):
--     SET app.encryption_key = '...';
--     SET app.hash_pepper    = '...';
--
-- Подробный diff «было → стало» см. в docs/migration_diff.md
-- ============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- ШАГ 1 (EXPAND): Добавляем зашифрованные поля, blind-index хеши и маски
-- ----------------------------------------------------------------------------
ALTER TABLE patients
    ADD COLUMN IF NOT EXISTS last_name_enc          BYTEA,
    ADD COLUMN IF NOT EXISTS first_name_enc         BYTEA,
    ADD COLUMN IF NOT EXISTS middle_name_enc        BYTEA,
    ADD COLUMN IF NOT EXISTS phone_enc              BYTEA,
    ADD COLUMN IF NOT EXISTS email_enc              BYTEA,
    ADD COLUMN IF NOT EXISTS passport_enc           BYTEA,
    ADD COLUMN IF NOT EXISTS snils_enc              BYTEA,
    ADD COLUMN IF NOT EXISTS address_enc            BYTEA,

    -- Blind index (HMAC-SHA256) для точного поиска и уникальности без дешифрования всей таблицы
    ADD COLUMN IF NOT EXISTS phone_hash             BYTEA,
    ADD COLUMN IF NOT EXISTS email_hash             BYTEA,
    ADD COLUMN IF NOT EXISTS passport_hash          BYTEA,

    -- Маскированные значения для UI / администратора / логов
    ADD COLUMN IF NOT EXISTS full_name_masked       VARCHAR(150),
    ADD COLUMN IF NOT EXISTS phone_masked           VARCHAR(30),
    ADD COLUMN IF NOT EXISTS passport_masked        VARCHAR(30),

    -- Версия ключа для плановой ротации ключей (re-encryption)
    ADD COLUMN IF NOT EXISTS encryption_key_version SMALLINT NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS pii_encrypted_at       TIMESTAMPTZ;

-- ----------------------------------------------------------------------------
-- ШАГ 2: Функции маскирования и детерминированного хеширования (blind index)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_mask_phone(p_phone TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_phone IS NULL OR length(regexp_replace(p_phone, '\D', '', 'g')) < 4
            THEN '****'
        ELSE '+* (***) ***-' || right(regexp_replace(p_phone, '\D', '', 'g'), 4)
    END;
$$;

CREATE OR REPLACE FUNCTION fn_mask_passport(p_passport TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_passport IS NULL OR length(trim(p_passport)) < 4
            THEN '****'
        ELSE '**** **' || right(regexp_replace(p_passport, '\s', '', 'g'), 4)
    END;
$$;

CREATE OR REPLACE FUNCTION fn_mask_full_name(p_last TEXT, p_first TEXT, p_middle TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT COALESCE(p_last, '') || ' '
        || CASE WHEN p_first IS NOT NULL AND length(p_first) > 0 THEN left(p_first, 1) || '.' ELSE '' END
        || CASE WHEN p_middle IS NOT NULL AND length(p_middle) > 0 THEN ' ' || left(p_middle, 1) || '.' ELSE '' END;
$$;

CREATE OR REPLACE FUNCTION fn_pii_blind_index(p_value TEXT)
RETURNS BYTEA
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_pepper TEXT := current_setting('app.hash_pepper', true);
BEGIN
    IF p_value IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_pepper IS NULL OR length(v_pepper) = 0 THEN
        RAISE EXCEPTION 'Не задан параметр сессии app.hash_pepper для расчёта blind index';
    END IF;
    RETURN hmac(lower(trim(p_value)), v_pepper, 'sha256');
END;
$$;

-- ----------------------------------------------------------------------------
-- ШАГ 3: Шифрование существующих открытых записей (Backfill)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_key TEXT := current_setting('app.encryption_key', true);
BEGIN
    IF v_key IS NULL OR length(v_key) = 0 THEN
        RAISE NOTICE 'Пропущен backfill: задайте SET app.encryption_key и SET app.hash_pepper перед миграцией данных.';
        RETURN;
    END IF;

    UPDATE patients
    SET
        last_name_enc    = pgp_sym_encrypt(last_name,   v_key, 'cipher-algo=aes256'),
        first_name_enc   = pgp_sym_encrypt(first_name,  v_key, 'cipher-algo=aes256'),
        middle_name_enc  = CASE WHEN middle_name   IS NOT NULL THEN pgp_sym_encrypt(middle_name,   v_key, 'cipher-algo=aes256') END,
        phone_enc        = pgp_sym_encrypt(phone,       v_key, 'cipher-algo=aes256'),
        email_enc        = CASE WHEN email         IS NOT NULL THEN pgp_sym_encrypt(email,         v_key, 'cipher-algo=aes256') END,
        passport_enc     = CASE WHEN passport_data IS NOT NULL THEN pgp_sym_encrypt(passport_data, v_key, 'cipher-algo=aes256') END,
        snils_enc        = CASE WHEN snils         IS NOT NULL THEN pgp_sym_encrypt(snils,         v_key, 'cipher-algo=aes256') END,
        address_enc      = CASE WHEN address       IS NOT NULL THEN pgp_sym_encrypt(address,       v_key, 'cipher-algo=aes256') END,

        phone_hash       = fn_pii_blind_index(regexp_replace(phone, '\D', '', 'g')),
        email_hash       = fn_pii_blind_index(email),
        passport_hash    = fn_pii_blind_index(passport_data),

        full_name_masked = fn_mask_full_name(last_name, first_name, middle_name),
        phone_masked     = fn_mask_phone(phone),
        passport_masked  = fn_mask_passport(passport_data),

        pii_encrypted_at = NOW()
    WHERE pii_encrypted_at IS NULL;
END;
$$;

-- Индексы по blind-index хешам (замена UNIQUE/INDEX на открытых колонках)
CREATE UNIQUE INDEX IF NOT EXISTS uq_patients_phone_hash    ON patients(phone_hash)    WHERE phone_hash IS NOT NULL;
CREATE INDEX        IF NOT EXISTS idx_patients_email_hash   ON patients(email_hash)    WHERE email_hash IS NOT NULL;
CREATE INDEX        IF NOT EXISTS idx_patients_passport_h   ON patients(passport_hash) WHERE passport_hash IS NOT NULL;

-- ----------------------------------------------------------------------------
-- ШАГ 4: Безопасные представления (маскированное и расшифрованное для ролей)
-- ----------------------------------------------------------------------------

-- Маскированное представление: для администратора, аналитики и логов
CREATE OR REPLACE VIEW v_patients_masked AS
SELECT
    patient_id,
    full_name_masked,
    phone_masked,
    passport_masked,
    birth_date,
    consent_152fz,
    encryption_key_version,
    created_at
FROM patients;

COMMENT ON VIEW v_patients_masked IS 'Обезличенное представление пациентов (152-ФЗ) для администраторов и отчётов.';

-- Расшифрованное представление: работает ТОЛЬКО при переданном app.encryption_key
CREATE OR REPLACE VIEW v_patients_decrypted AS
SELECT
    patient_id,
    pgp_sym_decrypt(last_name_enc,  current_setting('app.encryption_key')) AS last_name,
    pgp_sym_decrypt(first_name_enc, current_setting('app.encryption_key')) AS first_name,
    CASE WHEN middle_name_enc IS NOT NULL
         THEN pgp_sym_decrypt(middle_name_enc, current_setting('app.encryption_key'))
    END                                                                    AS middle_name,
    birth_date,
    pgp_sym_decrypt(phone_enc, current_setting('app.encryption_key'))      AS phone,
    CASE WHEN email_enc IS NOT NULL
         THEN pgp_sym_decrypt(email_enc, current_setting('app.encryption_key'))
    END                                                                    AS email,
    CASE WHEN passport_enc IS NOT NULL
         THEN pgp_sym_decrypt(passport_enc, current_setting('app.encryption_key'))
    END                                                                    AS passport_data,
    CASE WHEN snils_enc IS NOT NULL
         THEN pgp_sym_decrypt(snils_enc, current_setting('app.encryption_key'))
    END                                                                    AS snils,
    CASE WHEN address_enc IS NOT NULL
         THEN pgp_sym_decrypt(address_enc, current_setting('app.encryption_key'))
    END                                                                    AS address,
    consent_152fz
FROM patients;

COMMENT ON VIEW v_patients_decrypted IS
    'Расшифровка ПДн пациентов на лету для уполномоченных ролей (требует SET app.encryption_key).';

-- Обновляем права доступа: администратор получает только маскированный слой
REVOKE SELECT ON patients FROM clinic_admin;
GRANT SELECT ON v_patients_masked TO clinic_admin;

-- Врачам / регистратуре с доступом к ключу разрешено чтение через v_patients_decrypted
GRANT SELECT ON v_patients_decrypted TO clinic_doctor;

-- Журнал доступа к расшифрованным ПДн (рекомендуется для проверок 152-ФЗ)
CREATE TABLE IF NOT EXISTS pii_access_log (
    log_id       BIGSERIAL PRIMARY KEY,
    patient_id   BIGINT REFERENCES patients(patient_id) ON DELETE SET NULL,
    actor        VARCHAR(120) NOT NULL DEFAULT SESSION_USER,
    purpose      VARCHAR(150) NOT NULL,
    accessed_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE pii_access_log IS 'Аудит обращений к персональным данным пациентов (152-ФЗ).';

-- ----------------------------------------------------------------------------
-- ШАГ 5 (CONTRACT): Выполнять ОТДЕЛЬНО после переключения приложения и
-- перестройки зависимых view (v_admin_appointments_services) на *_masked!
-- ----------------------------------------------------------------------------
-- ALTER TABLE patients
--     ALTER COLUMN last_name_enc  SET NOT NULL,
--     ALTER COLUMN first_name_enc SET NOT NULL,
--     ALTER COLUMN phone_enc      SET NOT NULL,
--     ALTER COLUMN phone_hash     SET NOT NULL,
--     DROP COLUMN last_name,
--     DROP COLUMN first_name,
--     DROP COLUMN middle_name,
--     DROP COLUMN phone,
--     DROP COLUMN email,
--     DROP COLUMN passport_data,
--     DROP COLUMN snils,
--     DROP COLUMN address;

COMMIT;
