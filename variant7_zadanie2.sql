-- ============================================================================
-- Вариант 7: Стоматология
-- Задание 2: Полная схема базы данных (15 таблиц)
-- СУБД: PostgreSQL 15+
-- ============================================================================
-- Сущности по ТЗ:
--   Пациенты, врачи, специализации, услуги (прайс), приёмы, оказанные услуги,
--   зубная формула (какой зуб лечили), материалы/расходники, склад, поставщики,
--   платежи, медкарты (+ категории услуг для отчётности и связи M:N).
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Справочник специализаций врачей
-- ----------------------------------------------------------------------------
CREATE TABLE specializations (
    specialization_id SERIAL PRIMARY KEY,
    name              VARCHAR(120) NOT NULL UNIQUE,
    description       TEXT
);

COMMENT ON TABLE specializations IS 'Стоматологические специализации (терапевт, хирург, ортодонт, ортопед и т.д.).';

-- ----------------------------------------------------------------------------
-- 2. Врачи
-- ----------------------------------------------------------------------------
CREATE TABLE doctors (
    doctor_id       BIGSERIAL PRIMARY KEY,
    last_name       VARCHAR(100) NOT NULL,
    first_name      VARCHAR(100) NOT NULL,
    middle_name     VARCHAR(100),
    phone           VARCHAR(25) NOT NULL UNIQUE,
    email           VARCHAR(150) UNIQUE,
    license_number  VARCHAR(60) NOT NULL UNIQUE,
    hired_at        DATE NOT NULL DEFAULT CURRENT_DATE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE
);

COMMENT ON TABLE doctors IS 'Справочник врачей клиники.';

-- ----------------------------------------------------------------------------
-- 3. Связь врачей и специализаций (M:N)
-- ----------------------------------------------------------------------------
CREATE TABLE doctor_specializations (
    doctor_id         BIGINT NOT NULL REFERENCES doctors(doctor_id) ON DELETE CASCADE,
    specialization_id INT    NOT NULL REFERENCES specializations(specialization_id) ON DELETE RESTRICT,
    is_primary        BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT pk_doctor_specializations PRIMARY KEY (doctor_id, specialization_id)
);

COMMENT ON TABLE doctor_specializations IS 'У одного врача может быть несколько специализаций.';

-- ----------------------------------------------------------------------------
-- 4. Пациенты
-- ----------------------------------------------------------------------------
CREATE TABLE patients (
    patient_id      BIGSERIAL PRIMARY KEY,
    last_name       VARCHAR(100) NOT NULL,
    first_name      VARCHAR(100) NOT NULL,
    middle_name     VARCHAR(100),
    birth_date      DATE NOT NULL CHECK (birth_date <= CURRENT_DATE),
    phone           VARCHAR(25) NOT NULL,
    email           VARCHAR(150),
    passport_data   VARCHAR(100),
    snils           VARCHAR(20),
    address         TEXT,
    consent_152fz   BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_patients_phone UNIQUE (phone)
);

COMMENT ON TABLE patients IS 'Пациенты клиники. В Задании 4 поля ПДн мигрируют в зашифрованный и маскированный вид (152-ФЗ).';

-- ----------------------------------------------------------------------------
-- 5. Категории услуг (для группировки прайса и отчётов по выручке)
-- ----------------------------------------------------------------------------
CREATE TABLE service_categories (
    category_id  SERIAL PRIMARY KEY,
    name         VARCHAR(120) NOT NULL UNIQUE,
    description  TEXT
);

COMMENT ON TABLE service_categories IS 'Категории услуг: терапия, хирургия, ортодонтия, гигиена, диагностика и т.д.';

-- ----------------------------------------------------------------------------
-- 6. Услуги (прайс-лист)
-- ----------------------------------------------------------------------------
CREATE TABLE services (
    service_id        BIGSERIAL PRIMARY KEY,
    category_id       INT NOT NULL REFERENCES service_categories(category_id) ON DELETE RESTRICT,
    code              VARCHAR(30) NOT NULL UNIQUE,
    name              VARCHAR(200) NOT NULL,
    price             NUMERIC(12, 2) NOT NULL CHECK (price >= 0),
    duration_minutes  INT NOT NULL DEFAULT 30 CHECK (duration_minutes > 0),
    requires_tooth    BOOLEAN NOT NULL DEFAULT FALSE,
    is_active         BOOLEAN NOT NULL DEFAULT TRUE
);

COMMENT ON TABLE services IS 'Актуальный прайс-лист услуг клиники.';
COMMENT ON COLUMN services.requires_tooth IS 'TRUE, если при оказании услуги необходимо указывать конкретный зуб по FDI.';

-- ----------------------------------------------------------------------------
-- 7. Зубная формула (справочник зубов по международной классификации FDI)
-- ----------------------------------------------------------------------------
CREATE TABLE teeth (
    tooth_code  SMALLINT PRIMARY KEY,
    dentition   VARCHAR(12) NOT NULL CHECK (dentition IN ('permanent', 'primary')),
    quadrant    SMALLINT NOT NULL CHECK (quadrant BETWEEN 1 AND 8),
    tooth_name  VARCHAR(100) NOT NULL
);

COMMENT ON TABLE teeth IS 'Справочник зубов по системе FDI (11–48 постоянные, 51–85 молочные).';

-- ----------------------------------------------------------------------------
-- 8. Приёмы (визиты)
-- ----------------------------------------------------------------------------
CREATE TABLE appointments (
    appointment_id   BIGSERIAL PRIMARY KEY,
    patient_id       BIGINT NOT NULL REFERENCES patients(patient_id) ON DELETE RESTRICT,
    doctor_id        BIGINT NOT NULL REFERENCES doctors(doctor_id) ON DELETE RESTRICT,
    scheduled_at     TIMESTAMPTZ NOT NULL,
    duration_minutes INT NOT NULL DEFAULT 30 CHECK (duration_minutes > 0),
    status           VARCHAR(20) NOT NULL DEFAULT 'scheduled'
                     CHECK (status IN ('scheduled', 'in_progress', 'completed', 'cancelled', 'no_show')),
    next_visit_date  DATE,
    notes_admin      TEXT,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_appt_next_visit CHECK (next_visit_date IS NULL OR next_visit_date >= scheduled_at::date)
);

COMMENT ON TABLE appointments IS 'Запись на приём и факт его проведения.';
COMMENT ON COLUMN appointments.notes_admin IS 'Нейтральные административные пометки (без диагнозов и медтайны).';

-- ----------------------------------------------------------------------------
-- 9. Медкарты (врачебная информация по приёму)
-- ----------------------------------------------------------------------------
CREATE TABLE medical_records (
    record_id         BIGSERIAL PRIMARY KEY,
    appointment_id    BIGINT NOT NULL UNIQUE REFERENCES appointments(appointment_id) ON DELETE CASCADE,
    patient_id        BIGINT NOT NULL REFERENCES patients(patient_id) ON DELETE RESTRICT,
    doctor_id         BIGINT NOT NULL REFERENCES doctors(doctor_id) ON DELETE RESTRICT,
    complaints        TEXT,
    anamnesis         TEXT,
    diagnosis_code    VARCHAR(20), -- Код по МКБ-10 (например, K02.1)
    diagnosis_text    TEXT NOT NULL,
    treatment_plan    TEXT,
    recommendations   TEXT,
    updated_by        VARCHAR(120) NOT NULL DEFAULT CURRENT_USER,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE medical_records IS 'Медицинские записи по приёмам (врачебная тайна — скрыта от роли администратора).';
COMMENT ON COLUMN medical_records.diagnosis_code IS 'Код диагноза по МКБ-10.';

-- ----------------------------------------------------------------------------
-- 10. Оказанные услуги в рамках приёма
-- ----------------------------------------------------------------------------
CREATE TABLE appointment_services (
    appointment_service_id BIGSERIAL PRIMARY KEY,
    appointment_id         BIGINT NOT NULL REFERENCES appointments(appointment_id) ON DELETE CASCADE,
    service_id             BIGINT NOT NULL REFERENCES services(service_id) ON DELETE RESTRICT,
    tooth_code             SMALLINT REFERENCES teeth(tooth_code) ON DELETE RESTRICT,
    quantity               INT NOT NULL DEFAULT 1 CHECK (quantity > 0),
    price_at_visit         NUMERIC(12, 2) NOT NULL CHECK (price_at_visit >= 0),
    discount_amount        NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    line_total             NUMERIC(12, 2) GENERATED ALWAYS AS (quantity * price_at_visit - discount_amount) STORED,
    tooth_surface          VARCHAR(40),
    CONSTRAINT chk_discount_not_gt_sum CHECK (discount_amount <= quantity * price_at_visit)
);

COMMENT ON TABLE appointment_services IS 'Оказанные услуги в рамках приёма с фиксацией цены и зуба по FDI.';

-- ----------------------------------------------------------------------------
-- 11. Поставщики расходных материалов
-- ----------------------------------------------------------------------------
CREATE TABLE suppliers (
    supplier_id   BIGSERIAL PRIMARY KEY,
    name          VARCHAR(200) NOT NULL UNIQUE,
    inn           VARCHAR(12) UNIQUE,
    contact_name  VARCHAR(150),
    phone         VARCHAR(25) NOT NULL,
    email         VARCHAR(150)
);

COMMENT ON TABLE suppliers IS 'Поставщики стоматологических материалов и расходников.';

-- ----------------------------------------------------------------------------
-- 12. Материалы / расходники
-- ----------------------------------------------------------------------------
CREATE TABLE materials (
    material_id   BIGSERIAL PRIMARY KEY,
    sku           VARCHAR(50) NOT NULL UNIQUE,
    name          VARCHAR(200) NOT NULL,
    unit          VARCHAR(20) NOT NULL, -- шт., мл, г, шприц, упак.
    min_stock     NUMERIC(12, 3) NOT NULL DEFAULT 0 CHECK (min_stock >= 0)
);

COMMENT ON TABLE materials IS 'Справочник материалов и расходников.';

-- ----------------------------------------------------------------------------
-- 13. Склад (партионный учёт остатков)
-- ----------------------------------------------------------------------------
CREATE TABLE warehouse_batches (
    batch_id          BIGSERIAL PRIMARY KEY,
    material_id       BIGINT NOT NULL REFERENCES materials(material_id) ON DELETE RESTRICT,
    supplier_id       BIGINT NOT NULL REFERENCES suppliers(supplier_id) ON DELETE RESTRICT,
    batch_number      VARCHAR(80) NOT NULL,
    received_at       DATE NOT NULL DEFAULT CURRENT_DATE,
    expiration_date   DATE,
    purchase_price    NUMERIC(12, 2) NOT NULL CHECK (purchase_price >= 0),
    qty_received      NUMERIC(12, 3) NOT NULL CHECK (qty_received > 0),
    qty_remaining     NUMERIC(12, 3) NOT NULL CHECK (qty_remaining >= 0),
    CONSTRAINT uq_material_batch UNIQUE (material_id, batch_number),
    CONSTRAINT chk_qty_remaining_le_received CHECK (qty_remaining <= qty_received),
    CONSTRAINT chk_expiration_after_receipt CHECK (expiration_date IS NULL OR expiration_date >= received_at)
);

COMMENT ON TABLE warehouse_batches IS 'Складские партии материалов с остатками, поставщиком и сроком годности.';

-- ----------------------------------------------------------------------------
-- 14. Расход материалов на оказанную услугу
-- ----------------------------------------------------------------------------
CREATE TABLE service_materials (
    appointment_service_id BIGINT NOT NULL REFERENCES appointment_services(appointment_service_id) ON DELETE CASCADE,
    batch_id               BIGINT NOT NULL REFERENCES warehouse_batches(batch_id) ON DELETE RESTRICT,
    qty_used               NUMERIC(12, 3) NOT NULL CHECK (qty_used > 0),
    CONSTRAINT pk_service_materials PRIMARY KEY (appointment_service_id, batch_id)
);

COMMENT ON TABLE service_materials IS 'Фактическое списание материалов из складских партий на оказанную услугу.';

-- ----------------------------------------------------------------------------
-- 15. Платежи по приёмам
-- ----------------------------------------------------------------------------
CREATE TABLE payments (
    payment_id      BIGSERIAL PRIMARY KEY,
    appointment_id  BIGINT NOT NULL REFERENCES appointments(appointment_id) ON DELETE RESTRICT,
    amount          NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
    method          VARCHAR(20) NOT NULL CHECK (method IN ('cash', 'card', 'sbp', 'insurance', 'transfer')),
    status          VARCHAR(20) NOT NULL DEFAULT 'paid'
                    CHECK (status IN ('pending', 'paid', 'refunded', 'cancelled')),
    paid_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    receipt_number  VARCHAR(80) UNIQUE
);

COMMENT ON TABLE payments IS 'Платежи пациентов (поддерживается частичная оплата и несколько платежей на приём).';

-- ============================================================================
-- Индексы для ускорения отчётов, поиска и целостности
-- ============================================================================
CREATE INDEX idx_patients_name           ON patients(last_name, first_name);
CREATE INDEX idx_services_category       ON services(category_id);
CREATE INDEX idx_appointments_patient    ON appointments(patient_id, scheduled_at DESC);
CREATE INDEX idx_appointments_doctor     ON appointments(doctor_id, scheduled_at DESC);
CREATE INDEX idx_appointments_status_dt  ON appointments(status, scheduled_at);
CREATE INDEX idx_med_records_patient     ON medical_records(patient_id, created_at DESC);
CREATE INDEX idx_med_records_doctor      ON medical_records(doctor_id);
CREATE INDEX idx_appt_services_appt      ON appointment_services(appointment_id);
CREATE INDEX idx_appt_services_service   ON appointment_services(service_id);
CREATE INDEX idx_appt_services_tooth     ON appointment_services(tooth_code) WHERE tooth_code IS NOT NULL;
CREATE INDEX idx_warehouse_exp_date      ON warehouse_batches(expiration_date) WHERE qty_remaining > 0;
CREATE INDEX idx_warehouse_material      ON warehouse_batches(material_id);
CREATE INDEX idx_payments_appointment    ON payments(appointment_id);
CREATE INDEX idx_payments_paid_at        ON payments(paid_at) WHERE status = 'paid';
