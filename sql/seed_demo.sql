-- ============================================================================
-- Вариант 7: Стоматология
-- Демонстрационные данные и запросы для проверки Заданий 2 и 3
-- ============================================================================

INSERT INTO specializations (name, description) VALUES
    ('Терапевт',     'Лечение кариеса, пульпита, периодонтита'),
    ('Эндодонтист',  'Лечение корневых каналов под микроскопом'),
    ('Хирург',       'Удаление зубов, имплантация'),
    ('Гигиенист',    'Профессиональная гигиена и профилактика');

INSERT INTO doctors (last_name, first_name, middle_name, phone, email, license_number) VALUES
    ('Иванов',  'Алексей', 'Сергеевич', '+79001112233', 'a.ivanov@clinic.example',  'LIC-2024-001'),
    ('Петрова', 'Мария',   'Олеговна',  '+79002223344', 'm.petrova@clinic.example', 'LIC-2024-002'),
    ('Сидоров', 'Дмитрий', 'Игоревич',  '+79003334455', 'd.sidorov@clinic.example', 'LIC-2024-003');

INSERT INTO doctor_specializations (doctor_id, specialization_id, is_primary) VALUES
    (1, 1, TRUE),
    (1, 2, FALSE),
    (2, 3, TRUE),
    (3, 4, TRUE);

INSERT INTO patients (last_name, first_name, middle_name, birth_date, phone, email, passport_data, snils, address) VALUES
    ('Смирнова', 'Анна',  'Викторовна', '1991-04-12', '+79161234567', 'anna.s@example.com', '4510 123456', '123-456-789 01', 'г. Москва, ул. Ленина, д. 10, кв. 5'),
    ('Кузнецов', 'Павел', 'Андреевич',  '1985-11-03', '+79269876543', 'pavel.k@example.com','4512 654321', '987-654-321 09', 'г. Москва, пр-т Мира, д. 25, кв. 14');

INSERT INTO service_categories (name, description) VALUES
    ('Терапия',    'Лечение зубов и пломбирование'),
    ('Хирургия',   'Удаление зубов и хирургические вмешательства'),
    ('Гигиена',    'Профессиональная чистка и профилактика'),
    ('Диагностика','Осмотры и снимки');

INSERT INTO services (category_id, code, name, price, duration_minutes, requires_tooth) VALUES
    (4, 'DIAG-01', 'Первичный осмотр и составление плана лечения', 1500.00, 30, FALSE),
    (1, 'THER-01', 'Лечение среднего кариеса с пломбой',           5500.00, 60, TRUE),
    (1, 'THER-02', 'Анестезия инфильтрационная',                    800.00, 10, FALSE),
    (2, 'SURG-01', 'Простое удаление зуба',                        4200.00, 40, TRUE),
    (3, 'HYG-01',  'Комплексная профессиональная гигиена',         4900.00, 60, FALSE);

-- Выборка зубов по системе FDI (пример)
INSERT INTO teeth (tooth_code, dentition, quadrant, tooth_name) VALUES
    (16, 'permanent', 1, 'Верхний правый первый моляр'),
    (26, 'permanent', 2, 'Верхний левый первый моляр'),
    (36, 'permanent', 3, 'Нижний левый первый моляр'),
    (46, 'permanent', 4, 'Нижний правый первый моляр'),
    (18, 'permanent', 1, 'Верхний правый зуб мудрости'),
    (38, 'permanent', 3, 'Нижний левый зуб мудрости');

INSERT INTO suppliers (name, inn, contact_name, phone, email) VALUES
    ('ООО «ДентСнаб»', '7701234567', 'Ольга Соколова', '+74951112233', 'orders@dentsnab.example');

INSERT INTO materials (sku, name, unit, min_stock) VALUES
    ('MAT-COMP-A2', 'Композит светоотверждаемый A2', 'шприц', 5),
    ('MAT-ANES-01', 'Карпула анестетика 1.7 мл',     'шт.',   20),
    ('MAT-PROPH-1', 'Паста полировочная',            'г',     100);

INSERT INTO warehouse_batches (material_id, supplier_id, batch_number, received_at, expiration_date, purchase_price, qty_received, qty_remaining) VALUES
    (1, 1, 'B-2026-01', '2026-10-01', '2028-10-01', 2100.00, 15, 13),
    (2, 1, 'A-2026-09', '2026-10-05', '2027-09-30',   85.00, 100, 96),
    (3, 1, 'P-2026-04', '2026-10-10', '2027-12-31',   12.00, 500, 460);

-- Приёмы
INSERT INTO appointments (patient_id, doctor_id, scheduled_at, duration_minutes, status, next_visit_date, notes_admin) VALUES
    (1, 1, '2026-12-10 10:00:00+03', 60, 'completed', '2027-06-10', 'Повторная запись на профосмотр'),
    (2, 2, '2026-12-11 14:30:00+03', 40, 'completed', '2026-12-18', 'Контрольный осмотр лунки'),
    (1, 3, '2026-12-12 12:00:00+03', 60, 'completed', '2027-06-12', 'Гигиена раз в полгода');

-- Медкарты (автоматически попадут в medical_record_audit)
SET LOCAL app.current_user = 'dr.ivanov';
INSERT INTO medical_records (appointment_id, patient_id, doctor_id, complaints, diagnosis_code, diagnosis_text, treatment_plan, recommendations) VALUES
    (1, 1, 1, 'Боль от сладкого', 'K02.1', 'Кариес дентина зуба 36', 'Препарирование и пломбирование', 'Не есть 2 часа');

SET LOCAL app.current_user = 'dr.petrova';
INSERT INTO medical_records (appointment_id, patient_id, doctor_id, complaints, diagnosis_code, diagnosis_text, treatment_plan, recommendations) VALUES
    (2, 2, 2, 'Ноющая боль в зубе мудрости', 'K01.1', 'Ретинированный зуб 38', 'Удаление под местной анестезией', 'Холод 15 минут');

SET LOCAL app.current_user = 'dr.sidorov';
INSERT INTO medical_records (appointment_id, patient_id, doctor_id, complaints, diagnosis_code, diagnosis_text, treatment_plan, recommendations) VALUES
    (3, 1, 3, 'Плановая чистка', 'Z01.2', 'Практически здорова, налёт', 'Ультразвук и AirFlow', 'Замена щётки через 3 месяца');

-- Оказанные услуги
INSERT INTO appointment_services (appointment_id, service_id, tooth_code, quantity, price_at_visit, discount_amount, tooth_surface) VALUES
    (1, 3, NULL, 1,  800.00,   0.00, NULL),
    (1, 2,   36, 1, 5500.00, 500.00, 'окклюзионная'),
    (2, 3, NULL, 1,  800.00,   0.00, NULL),
    (2, 4,   38, 1, 4200.00,   0.00, NULL),
    (3, 5, NULL, 1, 4900.00,   0.00, NULL);

-- Списание материалов
INSERT INTO service_materials (appointment_service_id, batch_id, qty_used) VALUES
    (1, 2, 1.000),
    (2, 1, 0.250),
    (3, 2, 1.000),
    (5, 3, 15.000);

-- Платежи
INSERT INTO payments (appointment_id, amount, method, status, paid_at, receipt_number) VALUES
    (1, 5800.00, 'card', 'paid', '2026-12-10 11:05:00+03', 'RCPT-0001'),
    (2, 5000.00, 'sbp',  'paid', '2026-12-11 15:15:00+03', 'RCPT-0002'),
    (3, 4900.00, 'cash', 'paid', '2026-12-12 13:02:00+03', 'RCPT-0003');

-- ============================================================================
-- Примеры проверочных запросов
-- ============================================================================

-- 1. Проверка триггера аудита при изменении диагноза
-- SET LOCAL app.current_user = 'dr.ivanov';
-- UPDATE medical_records SET diagnosis_text = 'Глубокий кариес дентина зуба 36' WHERE record_id = 1;
-- SELECT audit_id, operation, changed_by, changed_at, old_diagnosis, new_diagnosis FROM medical_record_audit;

-- 2. Проверка отчёта выручки по врачам и категориям услуг
-- SELECT * FROM v_revenue_by_doctor_and_category;
-- SELECT * FROM fn_revenue_report('2026-12-01', '2026-12-31');

-- 3. Проверка приватности роли clinic_admin
-- SET ROLE clinic_admin;
-- SELECT * FROM v_admin_appointments_services;  -- работает, диагнозов нет
-- SELECT * FROM medical_records;                -- ERROR: permission denied for table medical_records
-- RESET ROLE;
