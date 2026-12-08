-- =====================================================================
-- 06_pruebas.sql
-- Demuestra que las reglas de negocio funcionan: intenta operaciones
-- válidas e inválidas y muestra qué pasó con cada una.
-- Todo corre dentro de una transacción que termina en ROLLBACK,
-- así que la base queda exactamente como estaba.
-- =====================================================================
SET search_path TO gimnasio;
\set QUIET on
SET client_min_messages = notice;

BEGIN;

-- Función auxiliar (temporal): ejecuta una sentencia y muestra si pasó o falló.
CREATE FUNCTION pg_temp.probar(p_descripcion TEXT, p_sql TEXT, p_espera_error BOOLEAN)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE p_sql;
    RAISE NOTICE '% %  →  se ejecutó bien',
        CASE WHEN p_espera_error THEN '[FALLA DE LA PRUEBA]' ELSE '[OK]' END, p_descripcion;
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE '% %  →  rechazado: %',
        CASE WHEN p_espera_error THEN '[OK]' ELSE '[FALLA DE LA PRUEBA]' END, p_descripcion, SQLERRM;
END;
$$;

DO $$
DECLARE
    v_pase_libre  INT;   -- socio activo con Pase Libre
    v_musculacion INT;   -- socio activo con plan Musculación
    v_dos_x       INT;   -- socio activo con plan Clases 2x semana
    v_clase       clases%ROWTYPE;
    v_fecha       DATE;
    v_cuota       INT;
BEGIN
    SELECT socio_id INTO v_pase_libre  FROM v_socios_estado WHERE plan_actual = 'Pase Libre'       ORDER BY socio_id LIMIT 1;
    SELECT socio_id INTO v_musculacion FROM v_socios_estado WHERE plan_actual = 'Musculación'      ORDER BY socio_id LIMIT 1;
    SELECT socio_id INTO v_dos_x       FROM v_socios_estado WHERE plan_actual = 'Clases 2x semana' ORDER BY socio_id LIMIT 1;

    -- Una clase de la sede del socio con Pase Libre, y su próxima fecha después de hoy()
    SELECT c.* INTO v_clase FROM clases c
    JOIN socios s ON s.sede_id = c.sede_id
    WHERE s.socio_id = v_pase_libre
    ORDER BY c.clase_id LIMIT 1;
    v_fecha := hoy() + ((v_clase.dia_semana - EXTRACT(ISODOW FROM hoy())::int + 7) % 7) + 7;

    RAISE NOTICE '--- Reservas ---';
    PERFORM pg_temp.probar('Reserva válida',
        format('INSERT INTO reservas (clase_id, socio_id, fecha) VALUES (%s, %s, %L)', v_clase.clase_id, v_pase_libre, v_fecha), false);

    PERFORM pg_temp.probar('Reserva duplicada del mismo socio',
        format('INSERT INTO reservas (clase_id, socio_id, fecha) VALUES (%s, %s, %L)', v_clase.clase_id, v_pase_libre, v_fecha), true);

    PERFORM pg_temp.probar('Reserva en un día que no se dicta la clase',
        format('INSERT INTO reservas (clase_id, socio_id, fecha) VALUES (%s, %s, %L)', v_clase.clase_id, v_pase_libre, v_fecha + 1), true);

    PERFORM pg_temp.probar('Reserva de un socio con plan Musculación',
        format('INSERT INTO reservas (clase_id, socio_id, fecha)
                SELECT c.clase_id, %s, %L::date + ((c.dia_semana - EXTRACT(ISODOW FROM %L::date)::int + 7) %% 7)
                FROM clases c JOIN socios s ON s.sede_id = c.sede_id
                WHERE s.socio_id = %s LIMIT 1', v_musculacion, hoy() + 7, hoy() + 7, v_musculacion), true);

    PERFORM pg_temp.probar('Reserva de un socio inactivo',
        format('INSERT INTO reservas (clase_id, socio_id, fecha)
                SELECT %s, socio_id, %L FROM v_socios_estado
                WHERE estado = ''inactivo'' AND sede = (SELECT nombre FROM sedes WHERE sede_id = %s) LIMIT 1',
               v_clase.clase_id, v_fecha, v_clase.sede_id), true);

    -- Plan 2x semana: la tercera reserva de la misma semana tiene que fallar
    RAISE NOTICE '--- Límite semanal del plan Clases 2x semana (socio %) ---', v_dos_x;
    FOR i IN 1..3 LOOP
        PERFORM pg_temp.probar(format('Reserva n° %s de la semana', i),
            format('INSERT INTO reservas (clase_id, socio_id, fecha)
                    SELECT c.clase_id, %s, date_trunc(''week'', %L::date)::date + c.dia_semana - 1
                    FROM clases c JOIN socios s ON s.sede_id = c.sede_id
                    WHERE s.socio_id = %s
                    ORDER BY c.dia_semana, c.hora_inicio OFFSET %s LIMIT 1', v_dos_x, hoy() + 14, v_dos_x, i - 1),
            i = 3);
    END LOOP;

    -- Cupo: la clase ya tiene 1 reserva (la primera prueba); bajamos el cupo a 1 y probamos otra
    RAISE NOTICE '--- Cupo ---';
    UPDATE clases SET cupo = 1 WHERE clase_id = v_clase.clase_id;
    PERFORM pg_temp.probar('Reserva en una clase sin cupo',
        format('INSERT INTO reservas (clase_id, socio_id, fecha)
                SELECT %s, socio_id, %L FROM v_socios_estado
                WHERE plan_actual = ''Pase Libre'' AND socio_id <> %s
                  AND sede = (SELECT nombre FROM sedes WHERE sede_id = %s) LIMIT 1',
               v_clase.clase_id, v_fecha, v_pase_libre, v_clase.sede_id), true);

    RAISE NOTICE '--- Pagos ---';
    SELECT cuota_id INTO v_cuota FROM v_cuotas_pendientes ORDER BY cuota_id LIMIT 1;
    PERFORM pg_temp.probar('Pago por un monto incorrecto',
        format('INSERT INTO pagos (cuota_id, fecha_pago, monto, medio_pago) VALUES (%s, %L, 1, ''efectivo'')', v_cuota, hoy()), true);
    PERFORM pg_temp.probar('Pago con medio de pago inexistente',
        format('INSERT INTO pagos (cuota_id, fecha_pago, medio_pago) VALUES (%s, %L, ''bitcoin'')', v_cuota, hoy()), true);
    PERFORM pg_temp.probar('Pago correcto (el monto lo completa el trigger)',
        format('INSERT INTO pagos (cuota_id, fecha_pago, medio_pago) VALUES (%s, %L, ''mercadopago'')', v_cuota, hoy()), false);
    PERFORM pg_temp.probar('Pagar dos veces la misma cuota',
        format('INSERT INTO pagos (cuota_id, fecha_pago, medio_pago) VALUES (%s, %L, ''mercadopago'')', v_cuota, hoy()), true);

    RAISE NOTICE '--- Membresías ---';
    PERFORM pg_temp.probar('Crear una membresía que se superpone con la vigente',
        format('INSERT INTO membresias (socio_id, plan_id, fecha_inicio) VALUES (%s, 2, %L)', v_pase_libre, hoy()), true);
    PERFORM pg_temp.probar('Cambiar de plan con el procedimiento cambiar_plan',
        format('CALL cambiar_plan(%s, 2, %L)', v_pase_libre, hoy() + 1), false);
    PERFORM pg_temp.probar('Cambiar al mismo plan que ya tiene',
        format('CALL cambiar_plan(%s, 2, %L)', v_pase_libre, hoy() + 5), true);
END;
$$;

-- Historial de membresías del socio al que le cambiamos el plan
SELECT m.membresia_id, m.socio_id, p.nombre AS plan, m.fecha_inicio, m.fecha_fin
FROM membresias m JOIN planes p USING (plan_id)
WHERE m.socio_id = (SELECT socio_id FROM membresias WHERE fecha_inicio = hoy() + 1 LIMIT 1)
ORDER BY m.fecha_inicio;

-- Facturación de diciembre 2026: genera las cuotas de todas las membresías vigentes
CALL generar_cuotas(DATE '2026-12-01');
CALL generar_cuotas(DATE '2026-12-01');   -- la segunda vez no duplica nada

SELECT p.nombre AS plan, count(*) AS cuotas, min(c.monto) AS monto, sum(c.monto) AS total
FROM cuotas c JOIN membresias m USING (membresia_id) JOIN planes p USING (plan_id)
WHERE c.periodo = DATE '2026-12-01'
GROUP BY p.nombre ORDER BY p.nombre;

ROLLBACK;   -- deshace todo: la base queda como antes de las pruebas
\echo 'Pruebas terminadas. Se hizo ROLLBACK: la base no cambió.'
