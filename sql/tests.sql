-- На демонстрационных данных. Любая неожиданная ошибка прерывает тест.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
    job integer;
    initial_stock integer;
    initial_price numeric;
    total numeric;
BEGIN
    -- check_commissioning: допустимая правка и конфликт с нарядами.
    UPDATE equipment SET commissioned_on = DATE '2015-01-01' WHERE id = 1;
    BEGIN
        UPDATE equipment SET commissioned_on = DATE '2027-01-01' WHERE id = 1;
        RAISE EXCEPTION 'Не замечен конфликт с датой ввода';
    EXCEPTION WHEN SQLSTATE 'P1004' THEN NULL;
    END;

    -- check_order: допустимый план и попытка переноса до ввода.
    INSERT INTO work_order (equipment_id, job_type_id, planned_on, hourly_rate)
    VALUES (1, 6, '2027-02-01', 800) RETURNING id INTO job;
    BEGIN
        UPDATE work_order SET planned_on = DATE '2014-12-31' WHERE id = job;
        RAISE EXCEPTION 'Работа до ввода разрешена';
    EXCEPTION WHEN SQLSTATE 'P1003' THEN NULL;
    END;

    -- audit_order: отклонённый переход не оставляет следа в журнале.
    BEGIN
        UPDATE work_order SET status = 'done', technician_id = 1,
            started_on = planned_on, finished_on = planned_on, hours = 2 WHERE id = job;
        RAISE EXCEPTION 'План закрыт без начала работ';
    EXCEPTION WHEN SQLSTATE 'P1005' THEN NULL;
    END;
    ASSERT (SELECT status = 'planned' FROM work_order WHERE id = job);
    ASSERT (SELECT count(*) = 1 FROM status_log WHERE order_id = job);

    -- check_material: до начала работы выдавать нельзя.
    BEGIN
        INSERT INTO material (order_id, part_id, quantity) VALUES (job, 1, 1);
        RAISE EXCEPTION 'Разрешена выдача по плану';
    EXCEPTION WHEN SQLSTATE 'P1008' THEN NULL;
    END;

    UPDATE work_order SET technician_id = 1, started_on = planned_on, status = 'active'
    WHERE id = job;
    SELECT stock, price INTO initial_stock, initial_price FROM part WHERE id = 1;
    INSERT INTO material (order_id, part_id, quantity) VALUES (job, 1, 2);
    ASSERT (SELECT stock = initial_stock - 2 FROM part WHERE id = 1);
    UPDATE part SET price = price + 100 WHERE id = 1;
    UPDATE material SET quantity = 3 WHERE order_id = job;
    ASSERT (SELECT stock = initial_stock - 3 FROM part WHERE id = 1);
    ASSERT order_cost(job) = initial_price * 3;

    -- update_stock: откат лишней выдачи и полный возврат.
    BEGIN
        UPDATE material SET quantity = initial_stock + 1 WHERE order_id = job;
        RAISE EXCEPTION 'Разрешён перерасход';
    EXCEPTION WHEN SQLSTATE 'P1010' THEN NULL;
    END;
    ASSERT (SELECT quantity = 3 FROM material WHERE order_id = job);
    ASSERT (SELECT stock = initial_stock - 3 FROM part WHERE id = 1);
    DELETE FROM material WHERE order_id = job;
    ASSERT (SELECT stock = initial_stock FROM part WHERE id = 1);

    BEGIN
        PERFORM finish_order(job, DATE '2027-01-31', 2);
        RAISE EXCEPTION 'Принята неверная дата' USING ERRCODE = 'P1099';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        ASSERT SQLERRM LIKE 'Некорректная дата завершения%';
    END;
    total := finish_order(job, DATE '2027-02-01', 2);
    ASSERT total = 1600;
    ASSERT (SELECT total_cost = 1600 AND jobs = 1
            FROM workshop_report('2027-02-01', '2027-02-01')
            WHERE workshop_name = 'Механический');

    -- keep_history: новые события добавлены, правка и удаление запрещены.
    ASSERT (SELECT array_agg(new_status ORDER BY id) = ARRAY['planned','active','done']
            FROM status_log WHERE order_id = job);
    BEGIN
        UPDATE status_log SET changed_by = 'другой пользователь' WHERE order_id = job;
        RAISE EXCEPTION 'Журнал изменён';
    EXCEPTION WHEN SQLSTATE 'P1006' THEN NULL;
    END;
    BEGIN
        DELETE FROM status_log WHERE order_id = job;
        RAISE EXCEPTION 'Журнал очищен';
    EXCEPTION WHEN SQLSTATE 'P1006' THEN NULL;
    END;
    BEGIN
        UPDATE work_order SET hours = 8 WHERE id = job;
        RAISE EXCEPTION 'Разрешена правка закрытого наряда';
    EXCEPTION WHEN SQLSTATE 'P1002' THEN NULL;
    END;
    RAISE NOTICE 'Проверки шести триггеров и трёх функций пройдены';
END;
$$;

ROLLBACK;
