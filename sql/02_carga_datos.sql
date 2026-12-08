-- =====================================================================
-- 02_carga_datos.sql
-- Carga los CSV de la carpeta datos/ (generados por scripts/generar_datos.py).
-- Ejecutar con psql desde la raíz del proyecto: \copy lee rutas relativas
-- a la carpeta desde donde se ejecuta psql.
--
-- Los triggers de validación se crean DESPUÉS (archivo 03): en una carga
-- masiva de datos históricos ya validados conviene no dispararlos fila por fila.
-- =====================================================================
SET search_path TO gimnasio;

BEGIN;

\copy sedes                  FROM 'datos/sedes.csv'                  WITH (FORMAT csv, HEADER true)
\copy planes                 FROM 'datos/planes.csv'                 WITH (FORMAT csv, HEADER true)
\copy precios_planes         FROM 'datos/precios_planes.csv'         WITH (FORMAT csv, HEADER true)
\copy actividades            FROM 'datos/actividades.csv'            WITH (FORMAT csv, HEADER true)
\copy instructores           FROM 'datos/instructores.csv'           WITH (FORMAT csv, HEADER true)
\copy instructor_actividades FROM 'datos/instructor_actividades.csv' WITH (FORMAT csv, HEADER true)
\copy clases                 FROM 'datos/clases.csv'                 WITH (FORMAT csv, HEADER true)
\copy socios                 FROM 'datos/socios.csv'                 WITH (FORMAT csv, HEADER true)
\copy membresias             FROM 'datos/membresias.csv'             WITH (FORMAT csv, HEADER true)
\copy cuotas                 FROM 'datos/cuotas.csv'                 WITH (FORMAT csv, HEADER true)
\copy pagos                  FROM 'datos/pagos.csv'                  WITH (FORMAT csv, HEADER true)
\copy reservas               FROM 'datos/reservas.csv'               WITH (FORMAT csv, HEADER true)

-- Como cargamos los IDs a mano, hay que avanzar cada secuencia
-- para que el próximo INSERT no choque con un ID existente.
SELECT setval(pg_get_serial_sequence('sedes', 'sede_id'),               (SELECT max(sede_id) FROM sedes));
SELECT setval(pg_get_serial_sequence('planes', 'plan_id'),              (SELECT max(plan_id) FROM planes));
SELECT setval(pg_get_serial_sequence('actividades', 'actividad_id'),    (SELECT max(actividad_id) FROM actividades));
SELECT setval(pg_get_serial_sequence('instructores', 'instructor_id'),  (SELECT max(instructor_id) FROM instructores));
SELECT setval(pg_get_serial_sequence('clases', 'clase_id'),             (SELECT max(clase_id) FROM clases));
SELECT setval(pg_get_serial_sequence('socios', 'socio_id'),             (SELECT max(socio_id) FROM socios));
SELECT setval(pg_get_serial_sequence('membresias', 'membresia_id'),     (SELECT max(membresia_id) FROM membresias));
SELECT setval(pg_get_serial_sequence('cuotas', 'cuota_id'),             (SELECT max(cuota_id) FROM cuotas));
SELECT setval(pg_get_serial_sequence('pagos', 'pago_id'),               (SELECT max(pago_id) FROM pagos));
SELECT setval(pg_get_serial_sequence('reservas', 'reserva_id'),         (SELECT max(reserva_id) FROM reservas));

COMMIT;

-- Actualiza las estadísticas que usa el planificador de consultas
ANALYZE;
