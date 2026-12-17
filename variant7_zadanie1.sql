-- ============================================================================
-- Вариант 7: Стоматология
-- Задание 1: Нормализованная схема на основе исходной «плоской» таблицы Excel
-- СУБД: PostgreSQL 15+
-- ============================================================================
-- Исходная «плоская» таблица заказчика:
--   Пациент; Телефон; Врач; Дата; Услуга; Зуб; Цена; Материал; Следующий визит
--   (Один приём -- несколько услуг.)
--
-- Подробное обоснование каждого шага (0НФ → 1НФ → 2НФ → 3НФ → BCNF)
-- и список функциональных зависимостей см. в docs/normalization.md
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS dental_norm;
SET search_path TO dental_norm;

-- 1. Пациенты
CREATE TABLE patients (
    patient_id  BIGSERIAL PRIMARY KEY,
    full_name   VARCHAR(200) NOT NULL
);

COMMENT ON TABLE patients IS 'Справочник пациентов (выделено для устранения аномалий обновления ФИО).';

-- 1a. Телефоны пациентов (вынесены из-за атомарности 1НФ: у пациента может быть несколько номеров)
CREATE TABLE patient_phones (
    phone_id    BIGSERIAL PRIMARY KEY,
    patient_id  BIGINT NOT NULL REFERENCES patients(patient_id) ON DELETE CASCADE,
    phone       VARCHAR(25) NOT NULL,
    is_primary  BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_patient_phone UNIQUE (patient_id, phone)
);

COMMENT ON TABLE patient_phones IS 'Контактные телефоны пациентов (1НФ: исключает списки телефонов в одной ячейке).';

-- 2. Врачи
CREATE TABLE doctors (
    doctor_id   BIGSERIAL PRIMARY KEY,
    full_name   VARCHAR(200) NOT NULL
);

COMMENT ON TABLE doctors IS 'Справочник врачей клиники.';

-- 3. Справочник услуг (прайс-лист)
CREATE TABLE services (
    service_id  BIGSERIAL PRIMARY KEY,
    name        VARCHAR(200) NOT NULL UNIQUE,
    base_price  NUMERIC(12, 2) NOT NULL CHECK (base_price >= 0)
);

COMMENT ON TABLE services IS 'Прайс-лист услуг (устраняет транзитивную зависимость Услуга → Цена).';

-- 4. Справочник материалов
CREATE TABLE materials (
    material_id BIGSERIAL PRIMARY KEY,
    name        VARCHAR(200) NOT NULL UNIQUE
);

COMMENT ON TABLE materials IS 'Справочник стоматологических материалов.';

-- 5. Приёмы (визиты)
CREATE TABLE appointments (
    appointment_id   BIGSERIAL PRIMARY KEY,
    patient_id       BIGINT NOT NULL REFERENCES patients(patient_id),
    doctor_id        BIGINT NOT NULL REFERENCES doctors(doctor_id),
    visit_date       TIMESTAMPTZ NOT NULL,
    next_visit_date  DATE,
    CONSTRAINT chk_next_visit CHECK (next_visit_date IS NULL OR next_visit_date >= visit_date::date)
);

COMMENT ON TABLE appointments IS 'Заголовок приёма (один приём — один пациент, один врач, дата и следующий визит).';

-- 6. Оказанные услуги в рамках приёма
CREATE TABLE appointment_services (
    appointment_service_id BIGSERIAL PRIMARY KEY,
    appointment_id         BIGINT NOT NULL REFERENCES appointments(appointment_id) ON DELETE CASCADE,
    service_id             BIGINT NOT NULL REFERENCES services(service_id),
    tooth_code             SMALLINT, -- Код зуба по FDI (11-48, 51-85); NULL для общих услуг
    price_at_visit         NUMERIC(12, 2) NOT NULL CHECK (price_at_visit >= 0),
    CONSTRAINT chk_tooth_code_norm CHECK (
        tooth_code IS NULL OR tooth_code BETWEEN 11 AND 48 OR tooth_code BETWEEN 51 AND 85
    )
);

COMMENT ON TABLE appointment_services IS 'Позиции приёма: одна строка = одна оказанная услуга (устраняет повторяющиеся группы).';
COMMENT ON COLUMN appointment_services.price_at_visit IS 'Зафиксированная цена на момент приёма (не зависит от будущих правок прайса).';

-- 7. Использованные материалы в рамках оказанной услуги (M:N)
CREATE TABLE appointment_service_materials (
    appointment_service_id BIGINT NOT NULL REFERENCES appointment_services(appointment_service_id) ON DELETE CASCADE,
    material_id            BIGINT NOT NULL REFERENCES materials(material_id),
    CONSTRAINT pk_asm PRIMARY KEY (appointment_service_id, material_id)
);

COMMENT ON TABLE appointment_service_materials IS 'Связь M:N между оказанной услугой и израсходованными материалами.';

-- Базовые индексы для внешних ключей и частых выборок
CREATE INDEX idx_norm_appointments_patient ON appointments(patient_id);
CREATE INDEX idx_norm_appointments_doctor  ON appointments(doctor_id);
CREATE INDEX idx_norm_appointments_date    ON appointments(visit_date);
CREATE INDEX idx_norm_as_appointment       ON appointment_services(appointment_id);
CREATE INDEX idx_norm_as_service           ON appointment_services(service_id);
