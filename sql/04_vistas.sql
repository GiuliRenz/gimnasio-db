-- =====================================================================
-- 04_vistas.sql
-- Vistas: consultas guardadas con nombre, para reutilizar lógica
-- y simplificar los reportes.
-- =====================================================================
SET search_path TO gimnasio;
SET client_min_messages = warning;

-- ---------------------------------------------------------------------
-- v_socios_estado: una fila por socio con su situación actual.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_socios_estado AS
WITH deuda AS (
    SELECT m.socio_id,
           count(*)     AS cuotas_impagas,
           sum(c.monto) AS monto_adeudado
    FROM cuotas c
    JOIN membresias m USING (membresia_id)
    LEFT JOIN pagos p USING (cuota_id)
    WHERE p.pago_id IS NULL
      AND c.fecha_vencimiento < hoy()
    GROUP BY m.socio_id
)
SELECT s.socio_id,
       s.nombre || ' ' || s.apellido                    AS socio,
       se.nombre                                        AS sede,
       date_part('year', age(hoy(), s.fecha_nacimiento))::int AS edad,
       s.fecha_alta,
       pl.nombre                                        AS plan_actual,
       CASE WHEN mv.membresia_id IS NOT NULL THEN 'activo' ELSE 'inactivo' END AS estado,
       COALESCE(d.cuotas_impagas, 0)                    AS cuotas_impagas,
       COALESCE(d.monto_adeudado, 0)                    AS monto_adeudado
FROM socios s
JOIN sedes se USING (sede_id)
LEFT JOIN LATERAL membresia_vigente(s.socio_id, hoy()) mv ON true
LEFT JOIN planes pl ON pl.plan_id = mv.plan_id
LEFT JOIN deuda d ON d.socio_id = s.socio_id;

-- ---------------------------------------------------------------------
-- v_cuotas_pendientes: cuotas vencidas y sin pagar, con días de atraso.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_cuotas_pendientes AS
SELECT c.cuota_id,
       m.socio_id,
       s.nombre || ' ' || s.apellido   AS socio,
       c.periodo,
       c.monto,
       c.fecha_vencimiento,
       hoy() - c.fecha_vencimiento     AS dias_atraso
FROM cuotas c
JOIN membresias m USING (membresia_id)
JOIN socios s USING (socio_id)
WHERE NOT EXISTS (SELECT 1 FROM pagos p WHERE p.cuota_id = c.cuota_id)
  AND c.fecha_vencimiento < hoy();

-- ---------------------------------------------------------------------
-- v_ocupacion_clases: cada clase dictada (clase + fecha) con su ocupación.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_ocupacion_clases AS
SELECT r.clase_id,
       r.fecha,
       a.nombre                                   AS actividad,
       se.nombre                                  AS sede,
       c.hora_inicio,
       c.cupo,
       count(*)                                   AS reservas,
       count(*) FILTER (WHERE r.asistio)          AS asistentes,
       round(100.0 * count(*) / c.cupo, 1)        AS pct_ocupacion
FROM reservas r
JOIN clases c USING (clase_id)
JOIN actividades a USING (actividad_id)
JOIN sedes se ON se.sede_id = c.sede_id
GROUP BY r.clase_id, r.fecha, a.nombre, se.nombre, c.hora_inicio, c.cupo;

-- ---------------------------------------------------------------------
-- mv_resumen_mensual: VISTA MATERIALIZADA con los indicadores del mes.
-- A diferencia de una vista común, guarda el resultado en disco: es
-- rapidísima para un dashboard, pero hay que refrescarla:
--     REFRESH MATERIALIZED VIEW mv_resumen_mensual;
-- ---------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_resumen_mensual;
CREATE MATERIALIZED VIEW mv_resumen_mensual AS
WITH meses AS (
    SELECT generate_series(DATE '2025-01-01', date_trunc('month', hoy()), INTERVAL '1 month')::date AS mes
),
-- Último día de cada mes (o hoy, para el mes en curso)
cierres AS (
    SELECT mes, LEAST((mes + INTERVAL '1 month - 1 day')::date, hoy()) AS cierre
    FROM meses
)
SELECT ci.mes,
       -- socios con membresía vigente al cierre del mes
       (SELECT count(DISTINCT m.socio_id)
          FROM membresias m
         WHERE ci.cierre BETWEEN m.fecha_inicio AND COALESCE(m.fecha_fin, 'infinity')) AS socios_activos,
       -- socios nuevos
       (SELECT count(*) FROM socios s
         WHERE date_trunc('month', s.fecha_alta) = ci.mes)                          AS altas,
       -- bajas: membresías que terminaron en el mes sin otra que continúe al día siguiente
       (SELECT count(*) FROM membresias m
         WHERE date_trunc('month', m.fecha_fin) = ci.mes
           AND NOT EXISTS (SELECT 1 FROM membresias m2
                            WHERE m2.socio_id = m.socio_id
                              AND m2.fecha_inicio = m.fecha_fin + 1))               AS bajas,
       (SELECT COALESCE(sum(c.monto), 0) FROM cuotas c WHERE c.periodo = ci.mes)    AS facturado,
       (SELECT COALESCE(sum(p.monto), 0) FROM pagos p
         WHERE date_trunc('month', p.fecha_pago) = ci.mes)                          AS cobrado,
       (SELECT count(*) FROM reservas r
         WHERE date_trunc('month', r.fecha) = ci.mes AND r.asistio)                 AS asistencias_clases
FROM cierres ci
ORDER BY ci.mes;

CREATE UNIQUE INDEX ON mv_resumen_mensual (mes);
