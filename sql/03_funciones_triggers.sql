-- =====================================================================
-- 03_funciones_triggers.sql
-- Lógica de negocio dentro de la base: funciones, triggers y procedimientos.
-- =====================================================================
SET search_path TO gimnasio;
SET client_min_messages = warning;

-- ---------------------------------------------------------------------
-- hoy(): fecha de referencia del dataset.
-- Los datos llegan hasta el 30/11/2026. En un sistema real esta función
-- devolvería CURRENT_DATE; la fijamos para que los resultados sean
-- siempre los mismos sin importar cuándo se ejecuten las consultas.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION hoy() RETURNS DATE
LANGUAGE sql IMMUTABLE AS $$ SELECT DATE '2026-11-30' $$;

-- ---------------------------------------------------------------------
-- precio_plan(plan, fecha): precio vigente de un plan en una fecha.
-- Busca el último precio cuya vigencia empezó antes o en esa fecha.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION precio_plan(p_plan_id INT, p_fecha DATE)
RETURNS NUMERIC
LANGUAGE sql STABLE AS $$
    SELECT precio
    FROM precios_planes
    WHERE plan_id = p_plan_id
      AND vigente_desde <= p_fecha
    ORDER BY vigente_desde DESC
    LIMIT 1
$$;

-- ---------------------------------------------------------------------
-- membresia_vigente(socio, fecha): membresía activa de un socio en una
-- fecha (o NULL si no tenía ninguna).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION membresia_vigente(p_socio_id INT, p_fecha DATE)
RETURNS membresias
LANGUAGE sql STABLE AS $$
    SELECT *
    FROM membresias
    WHERE socio_id = p_socio_id
      AND p_fecha BETWEEN fecha_inicio AND COALESCE(fecha_fin, 'infinity')
$$;

-- ---------------------------------------------------------------------
-- TRIGGER: validar una reserva antes de insertarla.
-- Reglas de negocio:
--   1. La fecha tiene que caer el mismo día de la semana que la clase.
--   2. El socio tiene que tener una membresía vigente ese día.
--   3. El plan tiene que incluir clases y no superar el límite semanal.
--   4. La clase tiene que ser de la sede del socio.
--   5. No se puede superar el cupo de la clase.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_validar_reserva()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_clase       clases%ROWTYPE;
    v_membresia   membresias%ROWTYPE;
    v_limite      SMALLINT;
    v_sede_socio  INT;
    v_semana      INT;
    v_ocupados    INT;
BEGIN
    -- FOR UPDATE bloquea la fila de la clase hasta el fin de la transacción:
    -- si dos personas reservan el último lugar al mismo tiempo, una espera
    -- a la otra y el cupo se respeta.
    SELECT * INTO v_clase FROM clases WHERE clase_id = NEW.clase_id FOR UPDATE;

    IF EXTRACT(ISODOW FROM NEW.fecha) <> v_clase.dia_semana THEN
        RAISE EXCEPTION 'La clase % se dicta el día % de la semana, no el %',
            NEW.clase_id, v_clase.dia_semana, EXTRACT(ISODOW FROM NEW.fecha);
    END IF;

    v_membresia := membresia_vigente(NEW.socio_id, NEW.fecha);
    IF v_membresia.membresia_id IS NULL THEN
        RAISE EXCEPTION 'El socio % no tiene una membresía vigente el %', NEW.socio_id, NEW.fecha;
    END IF;

    SELECT clases_semanales INTO v_limite FROM planes WHERE plan_id = v_membresia.plan_id;
    IF v_limite = 0 THEN
        RAISE EXCEPTION 'El plan del socio % no incluye clases grupales', NEW.socio_id;
    END IF;

    SELECT sede_id INTO v_sede_socio FROM socios WHERE socio_id = NEW.socio_id;
    IF v_sede_socio <> v_clase.sede_id THEN
        RAISE EXCEPTION 'El socio % pertenece a otra sede', NEW.socio_id;
    END IF;

    IF v_limite IS NOT NULL THEN          -- NULL = ilimitado
        SELECT count(*) INTO v_semana
        FROM reservas
        WHERE socio_id = NEW.socio_id
          AND date_trunc('week', fecha) = date_trunc('week', NEW.fecha);
        IF v_semana >= v_limite THEN
            RAISE EXCEPTION 'El socio % ya usó sus % clases de esta semana', NEW.socio_id, v_limite;
        END IF;
    END IF;

    SELECT count(*) INTO v_ocupados
    FROM reservas
    WHERE clase_id = NEW.clase_id AND fecha = NEW.fecha;
    IF v_ocupados >= v_clase.cupo THEN
        RAISE EXCEPTION 'La clase % del % no tiene cupo (máximo %)', NEW.clase_id, NEW.fecha, v_clase.cupo;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validar_reserva ON reservas;
CREATE TRIGGER trg_validar_reserva
    BEFORE INSERT ON reservas
    FOR EACH ROW EXECUTE FUNCTION fn_validar_reserva();

-- ---------------------------------------------------------------------
-- TRIGGER: completar automáticamente monto y vencimiento de una cuota.
-- Si se inserta una cuota sin monto, se usa el precio vigente del plan.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_completar_cuota()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.monto IS NULL THEN
        SELECT precio_plan(m.plan_id, NEW.periodo) INTO NEW.monto
        FROM membresias m
        WHERE m.membresia_id = NEW.membresia_id;
    END IF;
    IF NEW.fecha_vencimiento IS NULL THEN
        NEW.fecha_vencimiento := NEW.periodo + 9;     -- vence el día 10
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_completar_cuota ON cuotas;
CREATE TRIGGER trg_completar_cuota
    BEFORE INSERT ON cuotas
    FOR EACH ROW EXECUTE FUNCTION fn_completar_cuota();

-- ---------------------------------------------------------------------
-- TRIGGER: un pago tiene que ser por el monto exacto de la cuota.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_validar_pago()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_monto NUMERIC;
BEGIN
    SELECT monto INTO v_monto FROM cuotas WHERE cuota_id = NEW.cuota_id;
    IF NEW.monto IS NULL THEN
        NEW.monto := v_monto;
    ELSIF NEW.monto <> v_monto THEN
        RAISE EXCEPTION 'El pago ($%) no coincide con el monto de la cuota ($%)', NEW.monto, v_monto;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validar_pago ON pagos;
CREATE TRIGGER trg_validar_pago
    BEFORE INSERT ON pagos
    FOR EACH ROW EXECUTE FUNCTION fn_validar_pago();

-- ---------------------------------------------------------------------
-- PROCEDIMIENTO: cambiar el plan de un socio.
-- Cierra la membresía actual el día anterior y abre una nueva.
-- Todo ocurre en la misma transacción: o se hacen los dos pasos o ninguno.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE cambiar_plan(p_socio_id INT, p_plan_nuevo INT, p_fecha DATE)
LANGUAGE plpgsql AS $$
DECLARE
    v_actual membresias%ROWTYPE;
BEGIN
    v_actual := membresia_vigente(p_socio_id, p_fecha);

    IF v_actual.membresia_id IS NULL THEN
        RAISE EXCEPTION 'El socio % no tiene membresía vigente el %', p_socio_id, p_fecha;
    END IF;
    IF v_actual.plan_id = p_plan_nuevo THEN
        RAISE EXCEPTION 'El socio % ya tiene ese plan', p_socio_id;
    END IF;

    UPDATE membresias
    SET fecha_fin = p_fecha - 1
    WHERE membresia_id = v_actual.membresia_id;

    INSERT INTO membresias (socio_id, plan_id, fecha_inicio)
    VALUES (p_socio_id, p_plan_nuevo, p_fecha);
END;
$$;

-- ---------------------------------------------------------------------
-- PROCEDIMIENTO: generar las cuotas de un mes para todas las
-- membresías vigentes. Es el "proceso de facturación" que correría
-- automáticamente el 1° de cada mes. Si se ejecuta dos veces no
-- duplica nada gracias a ON CONFLICT DO NOTHING.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE generar_cuotas(p_periodo DATE)
LANGUAGE plpgsql AS $$
DECLARE
    v_insertadas INT;
BEGIN
    p_periodo := date_trunc('month', p_periodo)::date;

    INSERT INTO cuotas (membresia_id, periodo, monto, fecha_vencimiento)
    SELECT m.membresia_id, p_periodo, NULL, NULL     -- el trigger completa monto y vencimiento
    FROM membresias m
    WHERE m.fecha_inicio <= (p_periodo + INTERVAL '1 month - 1 day')::date
      AND COALESCE(m.fecha_fin, 'infinity') >= p_periodo
    ON CONFLICT (membresia_id, periodo) DO NOTHING;

    GET DIAGNOSTICS v_insertadas = ROW_COUNT;
    RAISE NOTICE 'Cuotas generadas para %: %', to_char(p_periodo, 'MM/YYYY'), v_insertadas;
END;
$$;
