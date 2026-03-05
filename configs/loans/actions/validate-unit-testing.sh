CHANGED_MS_LOG="$1"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

# Iterar sobre cada microservicio
while IFS= read -r ms_name; do
    # Saltar líneas vacías
    [ -z "$ms_name" ] && continue
    
    # Agregar prefijo bcs-loans-
    repo_dir="bcs-loans-${ms_name}"
    
    if [ ! -d "$repo_dir" ]; then
        echo "ERROR: Directorio $repo_dir no encontrado"
        exit 1
    fi
    
    echo "Procesando microservicio: $ms_name"
    cd "$repo_dir" || exit 1
    
    # Instalar dependencias
    echo "Ejecutando npm ci..."
    npm ci || {
        echo "ERROR: npm ci falló en $ms_name"
        cd - > /dev/null || exit 1
        exit 1
    }
    
    # Ejecutar tests unitarios
    echo "Ejecutando tests unitarios de $ms_name..."
    npm run test || {
        echo "ERROR: Tests unitarios fallaron en $ms_name"
        cd - > /dev/null || exit 1
        exit 1
    }
    
    cd - > /dev/null || exit 1
    echo "✓ Tests unitarios de $ms_name pasaron correctamente"
done <<< "$CHANGED_MS_LOG"

echo "✓ Todos los tests unitarios pasaron correctamente"
