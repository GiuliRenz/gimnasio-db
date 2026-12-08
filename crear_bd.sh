#!/usr/bin/env bash
# Crea la base de datos completa: esquema, datos, funciones y vistas.
#
# Uso:
#   ./crear_bd.sh            -> usa el psql instalado en tu máquina (base "gimnasio")
#   ./crear_bd.sh --docker   -> usa el contenedor de docker-compose.yml
#
# Con psql local podés cambiar la conexión con las variables estándar:
#   PGHOST, PGPORT, PGUSER, PGPASSWORD, PGDATABASE
set -euo pipefail
cd "$(dirname "$0")"

if [[ "${1:-}" == "--docker" ]]; then
    PSQL=(docker compose exec -T -w /proyecto db psql -U postgres -d gimnasio)
else
    PSQL=(psql -d "${PGDATABASE:-gimnasio}")
fi

for archivo in sql/01_esquema.sql sql/02_carga_datos.sql sql/03_funciones_triggers.sql sql/04_vistas.sql; do
    echo ">> Ejecutando $archivo"
    "${PSQL[@]}" -v ON_ERROR_STOP=1 -q -f "$archivo" > /dev/null
done

echo
echo "Base creada. Resumen:"
"${PSQL[@]}" -c "SELECT 'socios' AS tabla, count(*) FROM gimnasio.socios
                 UNION ALL SELECT 'membresias', count(*) FROM gimnasio.membresias
                 UNION ALL SELECT 'cuotas', count(*) FROM gimnasio.cuotas
                 UNION ALL SELECT 'pagos', count(*) FROM gimnasio.pagos
                 UNION ALL SELECT 'reservas', count(*) FROM gimnasio.reservas;"
