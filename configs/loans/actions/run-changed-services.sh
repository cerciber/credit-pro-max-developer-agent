CHANGED_MS_LOG="$1"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

# Convertir la lista de microservicios (separados por líneas) a una lista separada por espacios
# Los nombres ya vienen sin el prefijo bcs-loans-
ms_names=""
while IFS= read -r ms_name; do
    # Saltar líneas vacías
    [ -z "$ms_name" ] && continue
    # Agregar el nombre a la lista separada por espacios
    ms_names="${ms_names}${ms_name} "
done <<< "$CHANGED_MS_LOG"

# Eliminar el espacio final
ms_names=$(echo "$ms_names" | xargs)

if [ -z "$ms_names" ]; then
    echo "ERROR: No se encontraron microservicios válidos"
    exit 1
fi

echo "Ejecutando microservicios: $ms_names"

# Validar que Docker esté corriendo (esperar infinitamente hasta que esté disponible)
echo "Verificando que Docker esté corriendo..."
while ! docker info > /dev/null 2>&1; do
    echo "Docker no está corriendo. Esperando 5 segundos antes de verificar nuevamente..."
    sleep 5
done
echo "✓ Docker está corriendo"

# Calcular la raíz del proyecto (donde está cli.sh y run.sh)
# AGENT_DIR es developer-agent, así que la raíz es un nivel arriba
PROJECT_ROOT="$(cd "$AGENT_DIR/.." && pwd)"

# Ir a la raíz del proyecto
cd "$PROJECT_ROOT" || exit 1

# Cargar cli.sh para tener acceso a la función run
source ./cli.sh || {
    echo "ERROR: No se pudo cargar cli.sh"
    exit 1
}

# Ejecutar run con los nombres de los microservicios separados por espacio
echo "Ejecutando run con microservicios: $ms_names"
run $ms_names || {
    echo "ERROR: Falló la ejecución de los microservicios"
    exit 1
}

echo "✓ Microservicios ejecutados correctamente"

