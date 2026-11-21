-- Загрузка в пустую схему после functions.sql и triggers.sql.
BEGIN;

INSERT INTO workshop (name) VALUES
    ('Механический'), ('Сборочный'), ('Инструментальный'),
    ('Заготовительный'), ('Ремонтный'), ('Опытный');

INSERT INTO equipment_type (name) VALUES
    ('Токарный станок'), ('Фрезерный станок'), ('Сверлильный станок'),
    ('Шлифовальный станок'), ('Ленточная пила'), ('Гидравлический пресс');

INSERT INTO job_type (name) VALUES
    ('Осмотр и диагностика'), ('Замена уплотнений'), ('Регулировка привода'),
    ('Проверка электрики'), ('Смазка узлов'), ('Плановый ремонт');

INSERT INTO equipment (asset_no, model, commissioned_on, workshop_id, type_id)
SELECT 'EQ-' || lpad(i::text, 4, '0'),
       (ARRAY['16К20','6Р12','2Н135','3Л722В','ЛП-350','П6324',
              '1К62','6Р82','2М112','3Б12','ЛП-450','П6330'])[1 + (i-1) % 12],
       DATE '2015-03-01' + (i * 197 % 3500),
       1 + (i-1) % 5, 1 + (i-1) % 6
FROM generate_series(1, 60) AS g(i) ORDER BY i;

INSERT INTO technician (personnel_no, full_name)
SELECT 'T-' || lpad(i::text, 3, '0'),
       (ARRAY['Смирнов','Новиков','Ким','Петров','Иванов','Волков','Соколов',
              'Орлов','Хасанов','Захаров'])[1 + (i-1) % 10] || ' ' ||
       (ARRAY['Максим Игоревич','Денис Олегович','Илья Петрович',
              'Артур Ринатович','Олег Сергеевич'])[1 + (i-1) / 10]
FROM generate_series(1, 50) AS g(i) ORDER BY i;

WITH catalog(family, title, sizes, base_price) AS (
    VALUES
    (1, 'Подшипник', ARRAY['6201','6202','6203','6204','6205'], 380),
    (2, 'Ремень', ARRAY['А-900','А-950','А-1000','А-1060','А-1120'], 520),
    (3, 'Манжета', ARRAY['20×35','25×40','30×47','35×52','40×55'], 175),
    (4, 'Кольцо уплотнительное', ARRAY['12 мм','16 мм','20 мм','24 мм','28 мм'], 45),
    (5, 'Предохранитель', ARRAY['2 А','4 А','6 А','10 А','16 А'], 80),
    (6, 'Контактор', ARRAY['9 А','12 А','18 А','25 А','32 А'], 1450),
    (7, 'Маслёнка', ARRAY['М6','М8','М10','М12','М14'], 60),
    (8, 'Пружина сжатия', ARRAY['15 мм','20 мм','25 мм','30 мм','40 мм'], 120),
    (9, 'Втулка бронзовая', ARRAY['12 мм','14 мм','18 мм','22 мм','26 мм'], 630),
    (10, 'Шпонка', ARRAY['4×4','5×5','6×6','8×7','10×8'], 85)
)
INSERT INTO part (sku, name, price, stock)
SELECT 'P-' || lpad(((family-1)*5 + n)::text, 4, '0'), title || ' ' || sizes[n],
       base_price * (1 + n * 0.08), 70 + family * n
FROM catalog CROSS JOIN generate_series(1, 5) AS g(n)
ORDER BY family, n;

-- Шесть машин остаются без истории. В последней группе есть неназначенные работы.
INSERT INTO work_order (equipment_id, job_type_id, technician_id, planned_on, hourly_rate)
SELECT 1 + (i-1) % 54,
       1 + (i-1 + (i-1)/54) % 6,
       CASE WHEN i <= 206 OR i % 2 = 0 THEN 1 + (i*13) % 47 END,
       DATE '2026-01-05' + (i-1) * 3 / 2,
       650 + (i % 7) * 50
FROM generate_series(1, 240) AS g(i) ORDER BY i;

UPDATE work_order SET status = 'cancelled' WHERE id BETWEEN 195 AND 206;
UPDATE work_order SET status = 'active', started_on = planned_on + id % 4
WHERE id <= 194;

-- Для осмотров детали не нужны. В остальных случаях вид работы задаёт группу деталей.
WITH kits(job_id, first_part, second_part) AS (
    VALUES (2, 11, 16), (3, 6, 46), (4, 21, 26), (5, 31, NULL), (6, 1, 41)
)
INSERT INTO material (order_id, part_id, quantity)
SELECT o.id, kit.base_id + (o.id / 6) % 5, 1 + (o.id + kit.base_id) % 3
FROM work_order o
JOIN kits k ON k.job_id = o.job_type_id
CROSS JOIN LATERAL (VALUES (k.first_part), (k.second_part)) AS kit(base_id)
WHERE o.status = 'active' AND kit.base_id IS NOT NULL;

UPDATE work_order
SET status = 'done', finished_on = started_on + id % 3, hours = 1.5 + (id % 12) * 0.5
WHERE id <= 170;

COMMIT;
