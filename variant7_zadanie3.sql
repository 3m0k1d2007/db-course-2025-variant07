-- ============================================================================
-- Вариант 7: Стоматология
-- Задание 3: Бизнес-логика (аудит, отчёт, приватность) — реализованы все 3 механики
-- СУБД: PostgreSQL 15+
-- ============================================================================

-- ============================================================================
-- МЕХАНИКА 1: Триггер аудита (кто менял медкарту и когда)
-- ============================================================================
CREATE TABLE medical_record_audit (
    audit_id        BIGSERIAL PRIMARY KEY,
    record_id       BIGINT NOT NULL,
    operation       VARCHAR(10) NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    changed_by      VARCHAR(120) NOT NULL, -- Пользователь приложения (или session_user)
    db_user         VARCHAR(120) NOT NULL DEFAULT SESSION_USER,
    changed_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    old_diagnosis   TEXT,
    new_diagnosis   TEXT,
    old_data        JSONB,
    new_data        JSONB
);

COMMENT ON TABLE medical_record_audit IS 'Неизменяемый журнал всех изменений в таблице medical_records.';

CREATE INDEX idx_med_audit_record_id  ON medical_record_audit(record_id, changed_at DESC);
CREATE INDEX idx_med_audit_changed_at ON medical_record_audit(changed_at DESC);

CREATE OR REPLACE FUNCTION fn_audit_medical_records()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_actor VARCHAR(120);
BEGIN
    -- Если приложение передаёт логин сотрудника через SET LOCAL app.current_user = 'dr.ivanov'
    v_actor := COALESCE(NULLIF(current_setting('app.current_user', true), ''), SESSION_USER);

    IF TG_OP = 'INSERT' THEN
        INSERT INTO medical_record_audit (
            record_id, operation, changed_by, db_user, changed_at,
            old_diagnosis, new_diagnosis, old_data, new_data
        )
        VALUES (
            NEW.record_id, 'INSERT', v_actor, SESSION_USER, NOW(),
            NULL, NEW.diagnosis_text, NULL, to_jsonb(NEW)
        );
        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN
        -- Фиксируем обновление только если реально изменились значимые поля
        IF to_jsonb(OLD) - 'updated_at' IS DISTINCT FROM to_jsonb(NEW) - 'updated_at' THEN
            NEW.updated_at := NOW();
            NEW.updated_by := v_actor;

            INSERT INTO medical_record_audit (
                record_id, operation, changed_by, db_user, changed_at,
                old_diagnosis, new_diagnosis, old_data, new_data
            )
            VALUES (
                NEW.record_id, 'UPDATE', v_actor, SESSION_USER, NOW(),
                OLD.diagnosis_text, NEW.diagnosis_text, to_jsonb(OLD), to_jsonb(NEW)
            );
        END IF;
        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN
        INSERT INTO medical_record_audit (
            record_id, operation, changed_by, db_user, changed_at,
            old_diagnosis, new_diagnosis, old_data, new_data
        )
        VALUES (
            OLD.record_id, 'DELETE', v_actor, SESSION_USER, NOW(),
            OLD.diagnosis_text, NULL, to_jsonb(OLD), NULL
        );
        RETURN OLD;
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_medical_records ON medical_records;

CREATE TRIGGER trg_audit_medical_records
BEFORE UPDATE OR DELETE ON medical_records
FOR EACH ROW
EXECUTE FUNCTION fn_audit_medical_records();

DROP TRIGGER IF EXISTS trg_audit_medical_records_ins ON medical_records;

CREATE TRIGGER trg_audit_medical_records_ins
AFTER INSERT ON medical_records
FOR EACH ROW
EXECUTE FUNCTION fn_audit_medical_records();


-- ============================================================================
-- МЕХАНИКА 2: Отчёт — выручка по врачам и категориям услуг
-- ============================================================================

-- 2a. Постоянное представление (за всё время по завершённым приёмам)
CREATE OR REPLACE VIEW v_revenue_by_doctor_and_category AS
SELECT
    d.doctor_id,
    d.last_name || ' ' || d.first_name || COALESCE(' ' || d.middle_name, '') AS doctor_full_name,
    sc.category_id,
    sc.name                                                                   AS service_category,
    COUNT(aps.appointment_service_id)                                         AS services_count,
    SUM(aps.quantity)                                                         AS total_qty,
    SUM(aps.line_total)                                                       AS revenue_amount,
    ROUND(
        100.0 * SUM(aps.line_total)
        / NULLIF(SUM(SUM(aps.line_total)) OVER (), 0),
        2
    )                                                                         AS share_pct
FROM appointment_services aps
JOIN appointments a         ON a.appointment_id = aps.appointment_id
JOIN doctors d              ON d.doctor_id = a.doctor_id
JOIN services s             ON s.service_id = aps.service_id
JOIN service_categories sc  ON sc.category_id = s.category_id
WHERE a.status = 'completed'
GROUP BY d.doctor_id, doctor_full_name, sc.category_id, sc.name
ORDER BY revenue_amount DESC, doctor_full_name;

COMMENT ON VIEW v_revenue_by_doctor_and_category IS 'Сводный отчёт по выручке в разрезе врачей и категорий услуг.';

-- 2b. Параметризованная функция отчёта за произвольный период
CREATE OR REPLACE FUNCTION fn_revenue_report(
    p_date_from DATE,
    p_date_to   DATE
)
RETURNS TABLE (
    doctor_id         BIGINT,
    doctor_full_name  TEXT,
    service_category  VARCHAR(120),
    visits_count      BIGINT,
    services_count    BIGINT,
    gross_amount      NUMERIC(14, 2),
    discounts_total   NUMERIC(14, 2),
    net_revenue       NUMERIC(14, 2)
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        d.doctor_id,
        d.last_name || ' ' || d.first_name || COALESCE(' ' || d.middle_name, '') AS doctor_full_name,
        sc.name                                                                   AS service_category,
        COUNT(DISTINCT a.appointment_id)                                          AS visits_count,
        COUNT(aps.appointment_service_id)                                         AS services_count,
        COALESCE(SUM(aps.quantity * aps.price_at_visit), 0)                       AS gross_amount,
        COALESCE(SUM(aps.discount_amount), 0)                                     AS discounts_total,
        COALESCE(SUM(aps.line_total), 0)                                          AS net_revenue
    FROM appointment_services aps
    JOIN appointments a        ON a.appointment_id = aps.appointment_id
    JOIN doctors d             ON d.doctor_id = a.doctor_id
    JOIN services s            ON s.service_id = aps.service_id
    JOIN service_categories sc ON sc.category_id = s.category_id
    WHERE a.status = 'completed'
      AND a.scheduled_at::date BETWEEN p_date_from AND p_date_to
    GROUP BY d.doctor_id, doctor_full_name, sc.name
    ORDER BY net_revenue DESC, doctor_full_name;
$$;


-- ============================================================================
-- МЕХАНИКА 3: Приватность — администратор не видит диагнозы, только услуги и цены
-- ============================================================================

CREATE OR REPLACE VIEW v_admin_appointments_services AS
SELECT
    a.appointment_id,
    a.scheduled_at,
    a.status                                                                   AS appointment_status,
    p.last_name || ' ' || p.first_name || COALESCE(' ' || p.middle_name, '')  AS patient_name,
    p.phone                                                                    AS patient_phone,
    d.last_name || ' ' || d.first_name || COALESCE(' ' || d.middle_name, '')  AS doctor_name,
    sc.name                                                                    AS service_category,
    s.code                                                                     AS service_code,
    s.name                                                                     AS service_name,
    aps.tooth_code,
    aps.quantity,
    aps.price_at_visit,
    aps.discount_amount,
    aps.line_total,
    a.next_visit_date,
    a.notes_admin
FROM appointments a
JOIN patients p              ON p.patient_id = a.patient_id
JOIN doctors d               ON d.doctor_id = a.doctor_id
LEFT JOIN appointment_services aps ON aps.appointment_id = a.appointment_id
LEFT JOIN services s         ON s.service_id = aps.service_id
LEFT JOIN service_categories sc ON sc.category_id = s.category_id;

COMMENT ON VIEW v_admin_appointments_services IS
    'Безопасное представление для администратора: список услуг, цены и расписание без диагнозов и медкарты.';

-- Роли клиники (создаём идемпотентно)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_admin') THEN
        CREATE ROLE clinic_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinic_doctor') THEN
        CREATE ROLE clinic_doctor NOLOGIN;
    END IF;
END;
$$;

-- Права администратора: НЕ видит medical_records и medical_record_audit
REVOKE ALL ON medical_records FROM clinic_admin;
REVOKE ALL ON medical_record_audit FROM clinic_admin;

GRANT USAGE ON SCHEMA public TO clinic_admin;
GRANT SELECT ON v_admin_appointments_services TO clinic_admin;
GRANT SELECT ON v_revenue_by_doctor_and_category TO clinic_admin;
GRANT SELECT ON services, service_categories, payments, appointments, doctors TO clinic_admin;
GRANT INSERT, UPDATE ON appointments, payments TO clinic_admin;

-- Права врача: полный доступ к медкарте (с записью в аудит) и чтение справочников
GRANT USAGE ON SCHEMA public TO clinic_doctor;
GRANT SELECT, INSERT, UPDATE ON medical_records TO clinic_doctor;
GRANT SELECT ON appointments, appointment_services, services, service_categories, teeth, patients TO clinic_doctor;
