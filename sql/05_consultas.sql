-- =====================================================================
-- 05_consultas.sql
-- Preguntas de negocio respondidas con SQL, de menor a mayor dificultad.
-- Cada consulta empieza con la pregunta que responde.
-- =====================================================================
SET search_path TO gimnasio;


-- =====================================================================
-- NIVEL 1 · Básicas (SELECT, JOIN, GROUP BY, ORDER BY)
-- =====================================================================

-- 1. ¿Cuántos socios activos tiene cada sede y con qué plan?
SELECT sede,
       plan_actual,
       count(*) AS socios
FROM v_socios_estado
WHERE estado = 'activo'
GROUP BY sede, plan_actual
ORDER BY sede, socios DESC;


-- 2. ¿Cuál es el medio de pago más usado y cuánto dinero movió cada uno en 2026?
SELECT medio_pago,
       count(*)                                         AS pagos,
       sum(monto)                                       AS total,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_pagos
FROM pagos
WHERE fecha_pago >= DATE '2026-01-01'
GROUP BY medio_pago
ORDER BY pagos DESC;


-- 3. ¿Cuáles son las 10 clases (actividad + día + horario) con más asistentes promedio?
SELECT a.nombre                                  AS actividad,
       se.nombre                                 AS sede,
       (ARRAY['Lunes','Martes','Miércoles','Jueves','Viernes','Sábado','Domingo'])[c.dia_semana] AS dia,
       c.hora_inicio,
       round(avg(o.asistentes), 1)               AS asistentes_promedio,
       c.cupo
FROM v_ocupacion_clases o
JOIN clases c USING (clase_id)
JOIN actividades a ON a.actividad_id = c.actividad_id
JOIN sedes se ON se.sede_id = c.sede_id
GROUP BY a.nombre, se.nombre, c.dia_semana, c.hora_inicio, c.cupo
ORDER BY asistentes_promedio DESC
LIMIT 10;


-- 4. ¿Cuántas clases dicta cada instructor por semana y de qué actividades?
SELECT i.nombre || ' ' || i.apellido          AS instructor,
       se.nombre                              AS sede,
       count(*)                               AS clases_semanales,
       string_agg(DISTINCT a.nombre, ', ')    AS actividades
FROM instructores i
JOIN sedes se USING (sede_id)
JOIN clases c ON c.instructor_id = i.instructor_id
JOIN actividades a ON a.actividad_id = c.actividad_id
GROUP BY i.instructor_id, instructor, se.nombre
ORDER BY clases_semanales DESC;


-- =====================================================================
-- NIVEL 2 · Intermedias (subconsultas, CASE, FILTER, fechas, LEFT JOIN)
-- =====================================================================

-- 5. ¿Quiénes son los socios activos que más deben? (top 15 morosos)
SELECT socio_id,
       socio,
       sede,
       plan_actual,
       cuotas_impagas,
       monto_adeudado
FROM v_socios_estado
WHERE estado = 'activo'
  AND cuotas_impagas > 0
ORDER BY monto_adeudado DESC
LIMIT 15;


-- 6. ¿Qué actividades tienen más ausentismo (gente que reserva y no va)?
SELECT a.nombre                                                     AS actividad,
       count(*)                                                     AS reservas,
       count(*) FILTER (WHERE NOT r.asistio)                        AS ausencias,
       round(100.0 * count(*) FILTER (WHERE NOT r.asistio) / count(*), 1) AS pct_ausentismo
FROM reservas r
JOIN clases c USING (clase_id)
JOIN actividades a USING (actividad_id)
GROUP BY a.nombre
ORDER BY pct_ausentismo DESC;


-- 7. ¿Qué franja horaria se llena más? (ocupación promedio por franja)
SELECT CASE
           WHEN hora_inicio < TIME '11:00' THEN '1. Mañana'
           WHEN hora_inicio < TIME '17:00' THEN '2. Mediodía'
           ELSE                                '3. Tarde-noche'
       END                               AS franja,
       count(*)                          AS clases_dictadas,
       round(avg(pct_ocupacion), 1)      AS ocupacion_promedio_pct,
       count(*) FILTER (WHERE pct_ocupacion >= 100) AS clases_llenas
FROM v_ocupacion_clases
GROUP BY franja
ORDER BY franja;


-- 8. ¿Cómo aumentaron los precios? Precio de cada plan hoy vs. enero 2025.
SELECT p.nombre                                         AS plan,
       precio_plan(p.plan_id, DATE '2025-01-01')       AS precio_ene_2025,
       precio_plan(p.plan_id, hoy())                   AS precio_actual,
       round(100.0 * (precio_plan(p.plan_id, hoy())
                      / precio_plan(p.plan_id, DATE '2025-01-01') - 1), 1) AS aumento_pct
FROM planes p
ORDER BY p.plan_id;


-- 9. Socios activos con plan de clases que NO reservaron ninguna clase
--    en los últimos 30 días (candidatos a darse de baja: conviene contactarlos).
SELECT v.socio_id,
       v.socio,
       v.sede,
       v.plan_actual,
       max(r.fecha)                 AS ultima_reserva,
       hoy() - max(r.fecha)         AS dias_sin_venir
FROM v_socios_estado v
JOIN planes p ON p.nombre = v.plan_actual
LEFT JOIN reservas r ON r.socio_id = v.socio_id
WHERE v.estado = 'activo'
  AND COALESCE(p.clases_semanales, 99) > 0          -- planes que incluyen clases
GROUP BY v.socio_id, v.socio, v.sede, v.plan_actual
HAVING max(r.fecha) IS NULL OR max(r.fecha) < hoy() - 30
ORDER BY dias_sin_venir DESC NULLS FIRST;


-- =====================================================================
-- NIVEL 3 · Avanzadas (CTE, funciones de ventana, análisis de cohortes)
-- =====================================================================

-- 10. Ingresos cobrados por mes y variación respecto del mes anterior (LAG).
SELECT to_char(mes, 'YYYY-MM')                                   AS mes,
       cobrado,
       LAG(cobrado) OVER (ORDER BY mes)                          AS mes_anterior,
       round(100.0 * (cobrado / LAG(cobrado) OVER (ORDER BY mes) - 1), 1) AS variacion_pct,
       sum(cobrado) OVER (PARTITION BY date_part('year', mes) ORDER BY mes) AS acumulado_anual
FROM mv_resumen_mensual
ORDER BY mes;


-- 11. Tasa de bajas (churn) mensual: bajas del mes / activos al cierre del mes anterior.
--     El mes en curso se excluye porque las bajas se registran a fin de mes.
WITH churn AS (
    SELECT mes,
           LAG(socios_activos) OVER (ORDER BY mes) AS activos_inicio,
           bajas
    FROM mv_resumen_mensual
)
SELECT to_char(mes, 'YYYY-MM')                                   AS mes,
       activos_inicio,
       bajas,
       round(100.0 * bajas / NULLIF(activos_inicio, 0), 1)       AS churn_pct
FROM churn
WHERE mes < date_trunc('month', hoy())
ORDER BY mes;


-- 12. Retención por cohorte: de los socios que se anotaron cada mes,
--     ¿qué porcentaje seguía activo 1, 3 y 6 meses después?
WITH cohortes AS (
    SELECT socio_id,
           date_trunc('month', fecha_alta)::date AS cohorte
    FROM socios
),
activo_en AS (
    -- ¿Estaba activo el socio N meses después de su mes de alta?
    SELECT c.cohorte,
           c.socio_id,
           n.meses,
           EXISTS (
               SELECT 1 FROM membresias m
               WHERE m.socio_id = c.socio_id
                 AND (c.cohorte + make_interval(months => n.meses + 1) - INTERVAL '1 day')::date
                     BETWEEN m.fecha_inicio AND COALESCE(m.fecha_fin, 'infinity')
           ) AS activo
    FROM cohortes c
    CROSS JOIN (VALUES (1), (3), (6)) AS n(meses)
    -- solo medimos cuando ya pasó el tiempo suficiente
    WHERE c.cohorte + make_interval(months => n.meses + 1) <= hoy() + 1
)
SELECT to_char(cohorte, 'YYYY-MM')                                          AS cohorte,
       (SELECT count(*) FROM cohortes c2 WHERE c2.cohorte = a.cohorte)       AS socios,
       round(100.0 * avg(activo::int) FILTER (WHERE meses = 1), 0)           AS ret_mes_1,
       round(100.0 * avg(activo::int) FILTER (WHERE meses = 3), 0)           AS ret_mes_3,
       round(100.0 * avg(activo::int) FILTER (WHERE meses = 6), 0)           AS ret_mes_6
FROM activo_en a
GROUP BY cohorte
ORDER BY cohorte;


-- 13. Los 3 socios más constantes de cada sede en 2026 (RANK + PARTITION BY).
WITH asistencias AS (
    SELECT s.sede_id,
           s.socio_id,
           s.nombre || ' ' || s.apellido AS socio,
           count(*) AS clases_asistidas
    FROM reservas r
    JOIN socios s USING (socio_id)
    WHERE r.asistio
      AND r.fecha >= DATE '2026-01-01'
    GROUP BY s.sede_id, s.socio_id, socio
),
ranking AS (
    SELECT *,
           RANK() OVER (PARTITION BY sede_id ORDER BY clases_asistidas DESC) AS puesto
    FROM asistencias
)
SELECT se.nombre AS sede, r.puesto, r.socio, r.clases_asistidas
FROM ranking r
JOIN sedes se USING (sede_id)
WHERE r.puesto <= 3
ORDER BY se.nombre, r.puesto;


-- 14. Valor de vida del cliente (LTV): ¿cuánto pagó en promedio un socio
--     según el plan con el que empezó, y cuántos meses se quedó?
WITH primer_plan AS (
    SELECT DISTINCT ON (socio_id)
           socio_id, plan_id
    FROM membresias
    ORDER BY socio_id, fecha_inicio
),
por_socio AS (
    SELECT m.socio_id,
           count(DISTINCT c.periodo)   AS meses_facturados,
           COALESCE(sum(p.monto), 0)   AS total_pagado
    FROM membresias m
    JOIN cuotas c USING (membresia_id)
    LEFT JOIN pagos p USING (cuota_id)
    GROUP BY m.socio_id
)
SELECT pl.nombre                                  AS plan_inicial,
       count(*)                                   AS socios,
       round(avg(ps.meses_facturados), 1)         AS meses_promedio,
       round(avg(ps.total_pagado))                AS ltv_promedio
FROM primer_plan pp
JOIN por_socio ps USING (socio_id)
JOIN planes pl USING (plan_id)
GROUP BY pl.nombre
ORDER BY ltv_promedio DESC;


-- 15. Clases que se llenan seguido: ¿en cuántas fechas se agotó el cupo
--     en los últimos 3 meses? Sirve para decidir dónde abrir otro horario.
SELECT actividad,
       sede,
       hora_inicio,
       count(*)                                       AS fechas_dictadas,
       count(*) FILTER (WHERE reservas >= cupo)       AS fechas_agotadas,
       round(avg(pct_ocupacion), 0)                   AS ocupacion_promedio_pct
FROM v_ocupacion_clases
WHERE fecha > hoy() - INTERVAL '3 months'
GROUP BY clase_id, actividad, sede, hora_inicio
HAVING count(*) FILTER (WHERE reservas >= cupo) > 0
ORDER BY fechas_agotadas DESC, ocupacion_promedio_pct DESC;
