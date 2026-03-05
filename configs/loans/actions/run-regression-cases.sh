ENVIRONMENT="$1"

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

# Cargar cli.sh para tener acceso a la función flow
source ./cli.sh || {
    echo "ERROR: No se pudo cargar cli.sh"
    exit 1
}

# Ejecutar los casos de regresión
echo "Ejecutando casos de regresión..."

echo "Ejecutando flow preaproval-1..."
FLOW_ENVIRONMENT=$ENVIRONMENT flow preaproval-1 || {
    echo "ERROR: Falló la ejecución de flow preaproval-1"
    exit 1
}

echo "Ejecutando flow vfc-1..."
FLOW_ENVIRONMENT=$ENVIRONMENT flow vfc-1 || {
    echo "ERROR: Falló la ejecución de flow vfc-1"
    exit 1
}

echo "Ejecutando flow vfnc-1..."
FLOW_ENVIRONMENT=$ENVIRONMENT flow vfnc-1 || {
    echo "ERROR: Falló la ejecución de flow vfnc-1"
    exit 1
}

echo "✓ Todos los casos de regresión se ejecutaron correctamente"

