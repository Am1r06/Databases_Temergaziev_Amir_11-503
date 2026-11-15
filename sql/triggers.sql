BEGIN;

CREATE FUNCTION validate_order() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    commissioned date;
BEGIN
    IF TG_OP = 'INSERT' AND NEW.status <> 'planned' THEN
        RAISE EXCEPTION 'Начальный статус наряда должен быть planned' USING ERRCODE = 'P1001';
    END IF;
    IF TG_OP = 'UPDATE' AND OLD.status IN ('done', 'cancelled') THEN
        RAISE EXCEPTION 'Наряд уже закрыт' USING ERRCODE = 'P1002';
    END IF;

    SELECT commissioned_on INTO commissioned
    FROM equipment WHERE id = NEW.equipment_id FOR SHARE;
    IF NEW.planned_on < commissioned OR NEW.started_on < commissioned THEN
        RAISE EXCEPTION 'Работа раньше ввода машины' USING ERRCODE = 'P1003';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER check_order BEFORE INSERT OR UPDATE ON work_order
FOR EACH ROW EXECUTE FUNCTION validate_order();

CREATE FUNCTION validate_commissioning() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM work_order
        WHERE equipment_id = NEW.id
          AND least(planned_on, started_on) < NEW.commissioned_on
    ) THEN
        RAISE EXCEPTION 'Есть более ранние наряды' USING ERRCODE = 'P1004';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER check_commissioning BEFORE UPDATE OF commissioned_on ON equipment
FOR EACH ROW EXECUTE FUNCTION validate_commissioning();

CREATE FUNCTION log_order_status() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.status = OLD.status THEN
            RETURN NULL;
        END IF;
        IF NOT ((OLD.status = 'planned' AND NEW.status IN ('active', 'cancelled'))
                OR (OLD.status = 'active' AND NEW.status = 'done')) THEN
            RAISE EXCEPTION 'Запрещён переход % → %', OLD.status, NEW.status
                USING ERRCODE = 'P1005';
        END IF;
    END IF;

    INSERT INTO status_log (order_id, old_status, new_status)
    VALUES (NEW.id, OLD.status, NEW.status);
    RETURN NULL;
END;
$$;

CREATE TRIGGER audit_order AFTER INSERT OR UPDATE OF status ON work_order
FOR EACH ROW EXECUTE FUNCTION log_order_status();

CREATE FUNCTION protect_log() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Записи журнала неизменяемы' USING ERRCODE = 'P1006';
END;
$$;

CREATE TRIGGER keep_history BEFORE UPDATE OR DELETE OR TRUNCATE ON status_log
FOR EACH STATEMENT EXECUTE FUNCTION protect_log();

CREATE FUNCTION validate_material() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    target_order integer;
BEGIN
    IF TG_OP = 'UPDATE' AND (OLD.order_id, OLD.part_id) <> (NEW.order_id, NEW.part_id) THEN
        RAISE EXCEPTION 'Сначала верните прежнюю деталь' USING ERRCODE = 'P1007';
    END IF;
    target_order := CASE WHEN TG_OP = 'DELETE' THEN OLD.order_id ELSE NEW.order_id END;
    -- Закрытие наряда и выдача выполняются последовательно.
    PERFORM 1 FROM work_order WHERE id = target_order AND status = 'active' FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Для выдачи или возврата нужен активный наряд' USING ERRCODE = 'P1008';
    END IF;
    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    ELSIF TG_OP = 'INSERT' THEN
        SELECT price INTO NEW.unit_price FROM part WHERE id = NEW.part_id FOR UPDATE;
    ELSIF NEW.unit_price IS DISTINCT FROM OLD.unit_price THEN
        RAISE EXCEPTION 'Цена выдачи уже зафиксирована' USING ERRCODE = 'P1009';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER check_material BEFORE INSERT OR UPDATE OR DELETE ON material
FOR EACH ROW EXECUTE FUNCTION validate_material();

CREATE FUNCTION adjust_stock() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    delta integer;
    target_part integer;
BEGIN
    delta := coalesce(NEW.quantity, 0) - coalesce(OLD.quantity, 0);
    target_part := coalesce(NEW.part_id, OLD.part_id);
    -- Проверка и списание в одном UPDATE исключают двойную выдачу последней детали.
    UPDATE part SET stock = stock - delta WHERE id = target_part AND stock >= delta;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Недостаточно деталей с кодом %', target_part USING ERRCODE = 'P1010';
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER update_stock AFTER INSERT OR UPDATE OR DELETE ON material
FOR EACH ROW EXECUTE FUNCTION adjust_stock();

COMMIT;
