# Нормализация исходной таблицы (Вариант 7 — Стоматология)

## 1. Исходная «плоская» таблица (0НФ / UNF)

Заказчик передал выгрузку из Excel:

> `Пациент; Телефон; Врач; Дата; Услуга; Зуб; Цена; Материал; Следующий визит`  
> Уточнение: *«Один приём — несколько услуг».*

Пример сырых данных:

| Пациент | Телефон | Врач | Дата | Услуга | Зуб | Цена | Материал | Следующий визит |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Смирнова А. В. | +79161234567, +74951112233 | Иванов А. С. | 2026-12-10 10:00 | Анестезия; Лечение кариеса | —; 36 | 800; 5500 | Анестетик; Композит A2 | 2027-06-10 |
| Кузнецов П. А. | +79269876543 | Петрова М. О. | 2026-12-11 14:30 | Удаление зуба | 38 | 4200 | Анестетик, Тампон | 2026-12-18 |

**Аномалии исходной таблицы:**
- **Повторяющиеся группы и неатомарные ячейки:** несколько телефонов, несколько услуг и материалов перечислены через запятую / точку с запятой.
- **Аномалия вставки:** нельзя добавить новую услугу в прайс или нового врача без создания фиктивного приёма.
- **Аномалия обновления:** при смене телефона пациента или цены услуги нужно править десятки строк.
- **Аномалия удаления:** удаление единственного приёма пациента стирает информацию о самом пациенте, враче и услуге.

---

## 2. Список функциональных зависимостей (ФЗ)

Обозначения ключевых атрибутов (после введения суррогатных ID):
- `patient_id` — пациент
- `doctor_id` — врач
- `appointment_id` — приём (визит)
- `service_id` — услуга из прайса
- `material_id` — материал
- `appointment_service_id` — конкретная оказанная услуга в рамках приёма

Функциональные зависимости:
1. `patient_id → full_name` (ФИО пациента определяется его ID)
2. `doctor_id → full_name` (ФИО врача определяется его ID)
3. `appointment_id → patient_id, doctor_id, visit_date, next_visit_date` (заголовок приёма однозначно задаёт пациента, врача, дату и дату следующего визита)
4. `service_id → service_name, base_price` (базовая цена и название услуги зависят только от услуги)
5. `material_id → material_name` (название материала зависит только от его ID)
6. `appointment_service_id → appointment_id, service_id, tooth_code, price_at_visit` (строка оказанной услуги фиксирует приём, услугу, зуб и цену **на момент визита**)
7. `(appointment_service_id, material_id)` — составной ключ связи «оказанная услуга ↔ материал» (нетривиальных неключевых зависимостей нет)

---

## 3. Переход к 1НФ (Первая нормальная форма)

**Правило 1НФ:** все атрибуты атомарны, отсутствуют повторяющиеся группы, определён первичный ключ.

**Что сделано:**
- Списки телефонов разделены (одно значение = одна строка).
- Списки услуг на одном приёме разнесены по отдельным строкам (каждая строка содержит одну услугу, один зуб и одну цену).
- Списки материалов разнесены по отдельным строкам (один материал на строку).

**Промежуточное отношение `visits_1nf`:**
- `(appointment_id, service_id, tooth_code, phone, material_id, patient_name, doctor_name, visit_date, service_name, base_price, price_at_visit, material_name, next_visit_date)`
- **Проблема:** гигантский составной ключ, сильное дублирование данных (остаются частичные и транзитивные зависимости).

---

## 4. Переход к 2НФ (Вторая нормальная форма)

**Правило 2НФ:** отношение находится в 1НФ и **каждый неключевой атрибут полностью зависит от всего первичного ключа** (нет частичных зависимостей).

**Найденные частичные зависимости:**
- `patient_name`, `doctor_name`, `visit_date`, `next_visit_date` зависят только от `appointment_id`, а не от `(appointment_id, service_id, material_id, phone)`.
- `service_name`, `base_price` зависят только от `service_id`.
- `material_name` зависит только от `material_id`.
- `tooth_code`, `price_at_visit` зависят от оказанной услуги (`appointment_service_id`), а не от `material_id` или `phone`.

**Декомпозиция в 2НФ:**
- `appointments(appointment_id, patient_id, patient_name, doctor_id, doctor_name, visit_date, next_visit_date)`
- `patient_phones(phone_id, patient_id, phone, is_primary)`
- `services(service_id, name, base_price)`
- `materials(material_id, name)`
- `appointment_services(appointment_service_id, appointment_id, service_id, tooth_code, price_at_visit)`
- `appointment_service_materials(appointment_service_id, material_id)`

---

## 5. Переход к 3НФ (Третья нормальная форма)

**Правило 3НФ:** отношение находится во 2НФ и **отсутствуют транзитивные зависимости** неключевых атрибутов от ключа (через другой неключевой атрибут).

**Найденные транзитивные зависимости в `appointments`:**
- `appointment_id → patient_id → patient_name`
- `appointment_id → doctor_id → doctor_name`

**Декомпозиция в 3НФ:**
Выносим `patients` и `doctors` в отдельные таблицы:
- `patients(patient_id, full_name)`
- `doctors(doctor_id, full_name)`
- `appointments(appointment_id, patient_id FK, doctor_id FK, visit_date, next_visit_date)`
- `patient_phones(phone_id, patient_id FK, phone, is_primary)`
- `services(service_id, name, base_price)`
- `materials(material_id, name)`
- `appointment_services(appointment_service_id, appointment_id FK, service_id FK, tooth_code, price_at_visit)`
- `appointment_service_materials(appointment_service_id FK, material_id FK)`

---

## 6. Проверка BCNF (Нормальная форма Бойса — Кодда)

**Правило BCNF:** для каждой нетривиальной функциональной зависимости `X → Y` детерминант `X` является **суперключом**.

Проверка всех таблиц:
- `patients`: единственный детерминант — `patient_id` (PK). ✅
- `patient_phones`: детерминанты `phone_id` (PK) и `(patient_id, phone)` (UNIQUE). Оба — суперключи. ✅
- `doctors`: единственный детерминант — `doctor_id` (PK). ✅
- `services`: детерминанты `service_id` (PK) и `name` (UNIQUE). Оба — суперключи. ✅
- `materials`: детерминанты `material_id` (PK) и `name` (UNIQUE). Оба — суперключи. ✅
- `appointments`: единственный детерминант — `appointment_id` (PK). ✅
- `appointment_services`: единственный детерминант — `appointment_service_id` (PK).  
  *Примечание про `price_at_visit`:* это **не** дубликат `services.base_price`, а исторический снимок цены на дату визита (с учётом возможных изменений прайса в будущем). Поэтому зависимости `service_id → price_at_visit` **нет**, и нарушение BCNF отсутствует. ✅
- `appointment_service_materials`: полностью состоит из составного ключа `(appointment_service_id, material_id)`. ✅

**Итог:** схема из `variant7_zadanie1.sql` находится в **BCNF**.

---

## 7. Связь с Заданием 2

В `variant7_zadanie1.sql` выполнена минимально необходимая нормализация **ровно тех колонок**, которые пришли из Excel заказчика (8 таблиц).  
В `variant7_zadanie2.sql` схема расширена до полноценной продакшн-модели клиники (**15 таблиц**): добавлены специализации врачей, категории услуг, справочник зубной формулы FDI (`teeth`), складской партионный учёт (`warehouse_batches`), поставщики (`suppliers`), платежи (`payments`) и медкарты (`medical_records`).
