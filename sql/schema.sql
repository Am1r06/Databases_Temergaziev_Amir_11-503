BEGIN;

CREATE TABLE workshop (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE equipment_type (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE equipment (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asset_no text NOT NULL UNIQUE CHECK (asset_no ~ '^EQ-[0-9]{4}$'),
    model text NOT NULL CHECK (btrim(model) <> ''),
    commissioned_on date NOT NULL,
    workshop_id integer NOT NULL REFERENCES workshop ON UPDATE RESTRICT ON DELETE RESTRICT,
    type_id integer NOT NULL REFERENCES equipment_type ON UPDATE RESTRICT ON DELETE RESTRICT
);

CREATE TABLE technician (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    personnel_no text NOT NULL UNIQUE CHECK (personnel_no ~ '^T-[0-9]{3}$'),
    full_name text NOT NULL CHECK (btrim(full_name) <> '')
);

CREATE TABLE job_type (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE part (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sku text NOT NULL UNIQUE CHECK (sku ~ '^P-[0-9]{4}$'),
    name text NOT NULL CHECK (btrim(name) <> ''),
    price numeric(12,2) NOT NULL CHECK (price > 0 AND price <> 'NaN'),
    stock integer NOT NULL DEFAULT 0 CHECK (stock >= 0)
);

CREATE TABLE work_order (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    equipment_id integer NOT NULL REFERENCES equipment ON UPDATE RESTRICT ON DELETE RESTRICT,
    job_type_id integer NOT NULL REFERENCES job_type ON UPDATE RESTRICT ON DELETE RESTRICT,
    technician_id integer REFERENCES technician ON UPDATE RESTRICT ON DELETE RESTRICT,
    planned_on date NOT NULL,
    started_on date,
    finished_on date,
    status text NOT NULL DEFAULT 'planned',
    hours numeric(6,2) CHECK (hours > 0 AND hours <> 'NaN'),
    hourly_rate numeric(10,2) NOT NULL CHECK (hourly_rate > 0 AND hourly_rate <> 'NaN'),
    UNIQUE (equipment_id, job_type_id, planned_on),
    CHECK (finished_on >= started_on),
    CONSTRAINT order_state CHECK (
        (status IN ('planned', 'cancelled') AND started_on IS NULL
            AND finished_on IS NULL AND hours IS NULL)
        OR (status = 'active' AND technician_id IS NOT NULL AND started_on IS NOT NULL
            AND finished_on IS NULL AND hours IS NULL)
        OR (status = 'done' AND technician_id IS NOT NULL AND started_on IS NOT NULL
            AND finished_on IS NOT NULL AND hours IS NOT NULL)
    )
);

CREATE TABLE material (
    order_id integer REFERENCES work_order ON UPDATE RESTRICT ON DELETE RESTRICT,
    part_id integer REFERENCES part ON UPDATE RESTRICT ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(12,2) NOT NULL CHECK (unit_price > 0 AND unit_price <> 'NaN'),
    PRIMARY KEY (order_id, part_id)
);

CREATE TABLE status_log (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id integer NOT NULL REFERENCES work_order ON UPDATE RESTRICT ON DELETE RESTRICT,
    old_status text,
    new_status text NOT NULL,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    changed_by text NOT NULL DEFAULT current_user,
    CHECK (old_status IS DISTINCT FROM new_status)
);

CREATE INDEX order_schedule ON work_order (planned_on) WHERE status = 'planned';
CREATE INDEX order_completion ON work_order (finished_on) WHERE status = 'done';
CREATE INDEX order_history ON status_log (order_id, id);
CREATE INDEX material_part ON material (part_id);

COMMIT;
