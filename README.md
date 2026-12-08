# 🏋️ Base de datos para una cadena de gimnasios

Proyecto de modelado e implementación de una base de datos relacional en **PostgreSQL** para una cadena de gimnasios ficticia con 3 sedes en Buenos Aires. Incluye diseño del modelo, carga de datos, reglas de negocio implementadas en la base (triggers y procedimientos) y consultas de análisis que responden preguntas reales del negocio: ingresos, morosidad, bajas, retención y ocupación de clases.

**Tecnologías:** PostgreSQL 16 · SQL · PL/pgSQL · Python (generación de datos) · Docker

---

## El problema

El gimnasio necesita responder preguntas como:

- ¿Cuántos socios activos hay en cada sede y con qué plan?
- ¿Quién debe cuotas y cuánto?
- ¿Qué porcentaje de los socios nuevos sigue viniendo a los 3 y 6 meses?
- ¿Qué clases se llenan y en qué horarios conviene abrir más turnos?
- ¿Qué socios pagan pero dejaron de venir (y probablemente se den de baja)?

Además, la base tiene que **impedir errores**: reservar una clase sin cupo, superar el límite de clases del plan, cobrar mal una cuota o tener dos membresías superpuestas.

## Modelo de datos

```mermaid
erDiagram
    SEDES ||--o{ SOCIOS : tiene
    SEDES ||--o{ INSTRUCTORES : emplea
    SEDES ||--o{ CLASES : dicta
    PLANES ||--o{ PRECIOS_PLANES : "historial de precios"
    PLANES ||--o{ MEMBRESIAS : ""
    SOCIOS ||--o{ MEMBRESIAS : contrata
    MEMBRESIAS ||--o{ CUOTAS : genera
    CUOTAS ||--o| PAGOS : "se paga con"
    INSTRUCTORES ||--o{ INSTRUCTOR_ACTIVIDADES : ""
    ACTIVIDADES ||--o{ INSTRUCTOR_ACTIVIDADES : ""
    INSTRUCTOR_ACTIVIDADES ||--o{ CLASES : ""
    CLASES ||--o{ RESERVAS : recibe
    SOCIOS ||--o{ RESERVAS : hace

    SOCIOS { int socio_id PK
             varchar email UK
             date fecha_alta
             int sede_id FK }
    MEMBRESIAS { int membresia_id PK
                 int socio_id FK
                 int plan_id FK
                 date fecha_inicio
                 date fecha_fin "NULL = vigente" }
    CUOTAS { int cuota_id PK
             int membresia_id FK
             date periodo
             numeric monto }
    PAGOS { int pago_id PK
            int cuota_id FK
            date fecha_pago
            varchar medio_pago }
    CLASES { int clase_id PK
             int dia_semana
             time hora_inicio
             int cupo }
    RESERVAS { int reserva_id PK
               int clase_id FK
               int socio_id FK
               date fecha
               bool asistio }
```

### Decisiones de diseño

| Decisión | Por qué |
|---|---|
| **Precios en una tabla aparte con fecha de vigencia** | Los precios suben varias veces por año. Guardar el historial permite saber cuánto valía un plan en cualquier fecha y calcular correctamente ingresos pasados. |
| **Membresías con fecha de inicio y fin** | Un socio puede cambiar de plan, darse de baja y volver. Cada etapa es una fila, así no se pierde historia. |
| **Restricción `EXCLUDE` con rangos de fechas** | Garantiza a nivel base de datos que un socio no tenga dos membresías superpuestas en el tiempo. |
| **Cuotas separadas de pagos** | Permite distinguir lo facturado de lo cobrado y detectar morosidad (cuotas sin pago). |
| **Tabla intermedia instructor–actividad (N:M) + FK compuesta en clases** | Un instructor da varias actividades; la FK compuesta impide asignarle una clase de una actividad que no da. |
| **Triggers creados después de la carga masiva** | Los datos históricos ya vienen validados. Crear los triggers al final hace la carga mucho más rápida, una práctica común en procesos de carga de datos. |

## Reglas de negocio implementadas en la base

Con **triggers** (`sql/03_funciones_triggers.sql`):

- Una reserva solo es válida si la fecha coincide con el día de la clase, el socio tiene una membresía vigente, su plan incluye clases, no superó su límite semanal, la clase es de su sede y queda cupo.
- El control de cupo usa `SELECT ... FOR UPDATE` para que dos reservas simultáneas no puedan ocupar el mismo último lugar.
- Las cuotas completan solas su monto según el precio vigente del plan.
- Un pago tiene que coincidir con el monto de la cuota.

Con **procedimientos almacenados**:

- `cambiar_plan(socio, plan, fecha)`: cierra la membresía actual y abre la nueva en una sola transacción.
- `generar_cuotas(mes)`: el proceso de facturación mensual. Se puede ejecutar varias veces sin duplicar cuotas (`ON CONFLICT DO NOTHING`).

`sql/06_pruebas.sql` demuestra cada regla intentando operaciones válidas e inválidas:

```
[OK] Reserva válida  →  se ejecutó bien
[OK] Reserva de un socio con plan Musculación  →  rechazado: El plan del socio 10 no incluye clases grupales
[OK] Reserva n° 3 de la semana  →  rechazado: El socio 50 ya usó sus 2 clases de esta semana
[OK] Reserva en una clase sin cupo  →  rechazado: La clase 1 del 2026-12-07 no tiene cupo (máximo 1)
[OK] Crear una membresía que se superpone con la vigente  →  rechazado: conflicting key value violates exclusion constraint
```

## Análisis de negocio

`sql/05_consultas.sql` tiene 15 consultas organizadas en tres niveles:

| Nivel | Técnicas | Ejemplos |
|---|---|---|
| Básico | `JOIN`, `GROUP BY`, `ORDER BY` | Socios activos por sede y plan, medios de pago más usados |
| Intermedio | `CASE`, `FILTER`, `HAVING`, `LEFT JOIN`, fechas | Morosos, ausentismo por actividad, ocupación por franja horaria, socios inactivos |
| Avanzado | CTE, funciones de ventana (`LAG`, `RANK`, `SUM OVER`), cohortes | Variación de ingresos mes a mes, churn mensual, retención por cohorte, valor de vida del cliente (LTV) |

**Algunos resultados:**

Ocupación de clases por franja horaria: las clases de la tarde-noche tienen más de un 50 % más de ocupación que las de la mañana y concentran casi todas las clases agotadas.

| franja | clases dictadas | ocupación promedio | clases llenas |
|---|---|---|---|
| Mañana | 1682 | 24,7 % | 3 |
| Mediodía | 718 | 19,6 % | 1 |
| Tarde-noche | 2117 | 38,7 % | 34 |

Valor de vida del cliente según el plan con que empezó: los socios de Pase Libre se quedan más tiempo y dejan más del 60 % más de ingresos que los de planes más baratos.

| plan inicial | socios | meses promedio | LTV promedio |
|---|---|---|---|
| Pase Libre | 217 | 9,3 | $ 532.818 |
| Pase Libre Estudiante | 121 | 8,1 | $ 383.777 |
| Musculación | 157 | 7,8 | $ 316.506 |
| Clases 2x semana | 142 | 7,1 | $ 313.722 |

Vistas disponibles: `v_socios_estado`, `v_cuotas_pendientes`, `v_ocupacion_clases` y la vista materializada `mv_resumen_mensual` (indicadores mensuales listos para un dashboard).

## Datos

Los datos son **ficticios** y se generan con `scripts/generar_datos.py` (solo usa la biblioteca estándar de Python, con semilla fija para que siempre salgan iguales). Simulan dos años de operación (enero 2025 – noviembre 2026) con comportamientos realistas:

- Estacionalidad: más altas en enero y marzo, más bajas en diciembre.
- Aumentos de precio trimestrales.
- Apertura de una sede nueva en septiembre 2025.
- Pagos atrasados, cuotas impagas, socios que vuelven después de irse y socios que pagan pero dejan de venir.

| Tabla | Filas |
|---|---|
| socios | 637 |
| membresias | 819 |
| cuotas | 5.240 |
| pagos | 5.083 |
| reservas | 24.527 |

## Cómo ejecutarlo

**Opción A, con Docker** (no hace falta instalar PostgreSQL):

```bash
docker compose up -d
./crear_bd.sh --docker
docker compose exec -w /proyecto db psql -U postgres -d gimnasio -f sql/05_consultas.sql
```

**Opción B, con PostgreSQL instalado:**

```bash
createdb gimnasio
./crear_bd.sh
psql -d gimnasio -f sql/05_consultas.sql      # consultas de análisis
psql -d gimnasio -f sql/06_pruebas.sql        # pruebas de reglas de negocio
```

Para regenerar los datos: `python3 scripts/generar_datos.py`.

## Estructura

```
├── sql/
│   ├── 01_esquema.sql             Tablas, claves, restricciones e índices
│   ├── 02_carga_datos.sql         Carga de los CSV
│   ├── 03_funciones_triggers.sql  Funciones, triggers y procedimientos
│   ├── 04_vistas.sql              Vistas y vista materializada
│   ├── 05_consultas.sql           15 consultas de negocio
│   └── 06_pruebas.sql             Pruebas de las reglas de negocio
├── scripts/generar_datos.py       Generador de datos ficticios
├── datos/                         CSV generados
├── crear_bd.sh                    Crea la base completa
└── docker-compose.yml
```

## Próximos pasos

- Dashboard en Power BI o Looker Studio conectado a `mv_resumen_mensual`.
- Pipeline en Python que cargue los datos de forma incremental.
- Roles y permisos (por ejemplo, un usuario de recepción que solo pueda registrar pagos y reservas).
