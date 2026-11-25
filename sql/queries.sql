-- Срез учебных данных на 30 ноября 2026 года.

-- 1. Какие пять работ стоят первыми в очереди?
SELECT id, planned_on, technician_id
FROM work_order
WHERE status = 'planned'
ORDER BY planned_on, id LIMIT 5;

-- 2. Где и какие работы ведутся дольше всего?
SELECT o.id, w.name AS workshop, e.asset_no, j.name AS job, o.started_on
FROM work_order o
INNER JOIN equipment e ON e.id = o.equipment_id
INNER JOIN workshop w ON w.id = e.workshop_id
INNER JOIN job_type j ON j.id = o.job_type_id
WHERE o.status = 'active'
ORDER BY o.started_on, o.id LIMIT 5;

-- 3. Какие детали для каких машин выдали дороже всего за одну позицию?
SELECT e.asset_no, m.order_id, p.name, m.quantity, m.quantity * m.unit_price AS amount
FROM material m
INNER JOIN part p ON p.id = m.part_id
INNER JOIN work_order o ON o.id = m.order_id
INNER JOIN equipment e ON e.id = o.equipment_id
ORDER BY amount DESC, m.order_id, p.id LIMIT 5;

-- 4. Какие машины ещё не попадали в план обслуживания?
SELECT e.asset_no, e.model
FROM equipment e LEFT JOIN work_order o ON e.id = o.equipment_id
WHERE o.id IS NULL ORDER BY e.asset_no;

-- 5. Кто закрыл минимум четыре наряда и сколько часов потратил?
SELECT t.full_name, count(*) AS jobs, sum(o.hours) AS hours
FROM work_order o JOIN technician t ON t.id = o.technician_id
WHERE o.status = 'done'
GROUP BY t.id HAVING count(*) >= 4
ORDER BY hours DESC, t.id LIMIT 5;

-- 6. Какие детали выдавали в количестве не меньше 15 штук суммарно?
SELECT p.sku, p.name, sum(m.quantity) AS issued
FROM material m JOIN part p ON p.id = m.part_id
GROUP BY p.id HAVING sum(m.quantity) >= 15
ORDER BY issued DESC, p.id LIMIT 5;

-- 7. Какие работы заняли больше среднего времени по своему виду?
SELECT o.id, j.name, o.hours
FROM work_order o JOIN job_type j ON j.id = o.job_type_id
WHERE o.status = 'done' AND o.hours > (
    SELECT avg(other.hours) FROM work_order other
    WHERE other.job_type_id = o.job_type_id AND other.status = 'done'
)
ORDER BY o.hours DESC, o.id LIMIT 5;

-- 8. Кому пока не поручили ни одной работы?
SELECT t.personnel_no, t.full_name FROM technician t
WHERE NOT EXISTS (SELECT 1 FROM work_order o WHERE o.technician_id = t.id)
ORDER BY t.personnel_no;

-- 9. Сколько каждый цех потратил на труд и материалы по закрытым нарядам?
-- Сначала сворачиваем выдачи, чтобы не умножать трудозатраты на число деталей.
WITH parts_cost AS (
    SELECT order_id, sum(quantity * unit_price) AS amount
    FROM material GROUP BY order_id
)
SELECT w.name, sum(round(o.hours * o.hourly_rate, 2)) AS labor,
       sum(coalesce(p.amount, 0)) AS materials
FROM work_order o
JOIN equipment e ON e.id = o.equipment_id
JOIN workshop w ON w.id = e.workshop_id
LEFT JOIN parts_cost p ON p.order_id = o.id
WHERE o.status = 'done'
GROUP BY w.id ORDER BY w.id;

-- 10. Какая машина в каждом цехе потребовала наибольших расходов?
WITH costs AS (
    SELECT e.workshop_id, e.asset_no, sum(order_cost(o.id)) AS amount
    FROM equipment e JOIN work_order o ON o.equipment_id = e.id
    WHERE o.status = 'done'
    GROUP BY e.id
), ranked AS (
    SELECT *, rank() OVER (PARTITION BY workshop_id ORDER BY amount DESC) AS place
    FROM costs
)
SELECT w.name, r.asset_no, r.amount
FROM ranked r JOIN workshop w ON w.id = r.workshop_id
WHERE r.place = 1 ORDER BY w.id, r.asset_no;

-- 11. Какие позиции склада ещё ни разу не выдавались?
SELECT sku FROM part
EXCEPT
SELECT p.sku FROM part p JOIN material m ON p.id = m.part_id
ORDER BY sku;

-- 12. Какие плановые работы требуют внимания диспетчера?
SELECT o.id, concat_ws(' / ', e.asset_no, e.model) AS machine, o.planned_on,
       CASE WHEN o.planned_on < DATE '2026-11-30' THEN 'Просрочено'
            WHEN o.technician_id IS NULL THEN 'Назначить техника'
            ELSE 'По плану' END AS action
FROM work_order o JOIN equipment e ON e.id = o.equipment_id
WHERE o.status = 'planned' AND o.planned_on <= DATE '2026-11-30' + 7
ORDER BY o.planned_on, o.id;

-- 13. Сколько работ каждого вида сейчас открыто, включая виды с нулевой загрузкой?
CREATE OR REPLACE VIEW open_jobs AS
SELECT o.id, o.job_type_id, o.technician_id, o.planned_on, o.status, e.asset_no
FROM work_order o JOIN equipment e ON e.id = o.equipment_id
WHERE o.status IN ('planned', 'active');

SELECT j.name, count(v.id) AS open_count
FROM job_type j LEFT JOIN open_jobs v ON v.job_type_id = j.id
GROUP BY j.id ORDER BY j.id;

-- 14. Как нарастали затраты с начала года по месяцам?
WITH monthly AS (
    SELECT date_trunc('month', finished_on)::date AS month, sum(order_cost(id)) AS amount
    FROM work_order WHERE status = 'done'
    GROUP BY 1
)
SELECT month, amount,
       sum(amount) OVER (PARTITION BY extract(year FROM month) ORDER BY month) AS year_to_date
FROM monthly ORDER BY month;

-- 15. На каких машинах чаще всего начинали работы с опозданием?
SELECT e.asset_no, count(*) AS delayed, max(o.started_on - o.planned_on) AS max_days
FROM work_order o JOIN equipment e ON e.id = o.equipment_id
WHERE o.started_on > o.planned_on
GROUP BY e.id ORDER BY delayed DESC, e.asset_no LIMIT 5;

-- 16. Как менялся статус наряда № 1?
SELECT l.order_id, l.old_status, l.new_status
FROM status_log l WHERE l.order_id = 1 ORDER BY l.id;
