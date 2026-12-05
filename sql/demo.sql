-- Демонстрация для защиты. Выполнять на исходных данных после загрузки.
BEGIN;

-- 1. Стоимость закрытого наряда без расходных материалов.
SELECT order_cost(1) AS cost_rub;

-- 2. Затраты за первый квартал с учётом цехов без работ.
SELECT * FROM workshop_report('2026-01-01', '2026-03-31');

-- 3. Работа № 172 уже начата. Выдадим два подшипника и закроем наряд.
SELECT sku, price, stock FROM part WHERE id = 1;
INSERT INTO material (order_id, part_id, quantity) VALUES (172, 1, 2);
SELECT sku, price, stock FROM part WHERE id = 1;
SELECT finish_order(172, '2026-09-21', 3.5) AS final_cost_rub;
SELECT old_status, new_status FROM status_log WHERE order_id = 172 ORDER BY id;

ROLLBACK;
