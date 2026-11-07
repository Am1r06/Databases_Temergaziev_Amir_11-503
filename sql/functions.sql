BEGIN;

-- Фактические затраты на наряд в рублях. Для неизвестного номера вернётся NULL.
CREATE FUNCTION order_cost(p_order_id integer)
RETURNS numeric LANGUAGE sql STABLE AS $$
    SELECT round(coalesce(o.hours, 0) * o.hourly_rate, 2)
         + coalesce((SELECT sum(m.quantity * m.unit_price)
                     FROM material m WHERE m.order_id = o.id), 0)
    FROM work_order o
    WHERE o.id = p_order_id;
$$;

-- Завершённые работы по цехам, обе границы периода включены.
CREATE FUNCTION workshop_report(p_from date, p_to date)
RETURNS TABLE (workshop_name text, jobs bigint, total_cost numeric)
LANGUAGE sql STABLE AS $$
    SELECT w.name, count(o.id), coalesce(sum(order_cost(o.id)), 0)
    FROM workshop w
    LEFT JOIN equipment e ON e.workshop_id = w.id
    LEFT JOIN work_order o ON o.equipment_id = e.id
        AND o.status = 'done' AND o.finished_on BETWEEN p_from AND p_to
    GROUP BY w.id
    ORDER BY w.id;
$$;

-- Закрывает активный наряд, возвращает итоговую стоимость в рублях.
CREATE FUNCTION finish_order(p_order_id integer, p_finished date, p_hours numeric)
RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
    job work_order%ROWTYPE;
BEGIN
    SELECT * INTO job FROM work_order WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Наряд % не найден', p_order_id;
    END IF;
    IF job.status <> 'active' THEN
        RAISE EXCEPTION 'Наряд % не в работе', p_order_id;
    END IF;
    IF p_finished IS NULL OR p_finished < job.started_on THEN
        RAISE EXCEPTION 'Некорректная дата завершения наряда %', p_order_id;
    END IF;
    IF p_hours IS NULL OR round(p_hours, 2) NOT BETWEEN 0.01 AND 9999.99 THEN
        RAISE EXCEPTION 'Укажите от 0,01 до 9999,99 часа';
    END IF;

    UPDATE work_order
    SET status = 'done', finished_on = p_finished, hours = p_hours
    WHERE id = p_order_id;
    RETURN order_cost(p_order_id);
END;
$$;

COMMIT;
