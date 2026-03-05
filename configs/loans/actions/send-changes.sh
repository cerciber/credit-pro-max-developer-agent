CHANGED_MS_LOG="$1"
BRANCH_NAME="$2"
COMMIT_MS="$3"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

if [ -z "$BRANCH_NAME" ]; then
    echo "ERROR: No se proporcionó el nombre de la rama"
    exit 1
fi

if [ -z "$COMMIT_MS" ]; then
    echo "ERROR: No se proporcionó el mensaje de commit"
    exit 1
fi

# Cargar credenciales de git desde .credentials
if [ -f "$AGENT_DIR/configs/$CONFIG_NAME/.credentials" ]; then
    echo "Cargando credenciales desde $AGENT_DIR/configs/$CONFIG_NAME/.credentials" >&2
    source "$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
else
    echo "ADVERTENCIA: Archivo de credenciales no encontrado: $AGENT_DIR/configs/$CONFIG_NAME/.credentials" >&2
fi

# Configurar git user.name y user.email si están definidos en las credenciales
if [ -n "${GIT_NAME:-}" ]; then
    echo "Configurando git user.name: $GIT_NAME" >&2
    git config --global user.name "$GIT_NAME"
fi

if [ -n "${GIT_EMAIL:-}" ]; then
    echo "Configurando git user.email: $GIT_EMAIL" >&2
    git config --global user.email "$GIT_EMAIL"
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
    
    # Verificar si hay cambios para commitear
    if [ -z "$(git status --porcelain)" ]; then
        echo "No hay cambios en $ms_name, saltando..."
        cd - > /dev/null || exit 1
        continue
    fi

    # Borrar docker-compose.yaml si existe
    if [ -f "docker-compose.yaml" ]; then
        echo "Borrando docker-compose.yaml..."
        rm docker-compose.yaml
    fi
    
    # Crear o cambiar a la rama
    echo "Creando/cambiando a la rama: $BRANCH_NAME"
    if git show-ref --verify --quiet refs/heads/"$BRANCH_NAME"; then
        # La rama ya existe, hacer checkout
        git checkout "$BRANCH_NAME" || {
            echo "ERROR: No se pudo cambiar a la rama $BRANCH_NAME en $ms_name"
            cd - > /dev/null || exit 1
            exit 1
        }
    else
        # La rama no existe, crearla
        git checkout -b "$BRANCH_NAME" || {
            echo "ERROR: No se pudo crear la rama $BRANCH_NAME en $ms_name"
            cd - > /dev/null || exit 1
            exit 1
        }
    fi
    
    # Agregar todos los cambios
    echo "Agregando cambios al staging..."
    git add . || {
        echo "ERROR: No se pudieron agregar los cambios en $ms_name"
        cd - > /dev/null || exit 1
        exit 1
    }
    
    # Hacer commit
    echo "Haciendo commit con mensaje: $COMMIT_MS"
    git commit -m "$COMMIT_MS" || {
        echo "ERROR: No se pudo hacer commit en $ms_name"
        cd - > /dev/null || exit 1
        exit 1
    }
    
    # Hacer push
    echo "Haciendo push de la rama $BRANCH_NAME..."
    git push origin "$BRANCH_NAME" || {
        echo "ERROR: No se pudo hacer push en $ms_name"
        cd - > /dev/null || exit 1
        exit 1
    }
    
    cd - > /dev/null || exit 1
    echo "✓ Cambios de $ms_name enviados correctamente"
done <<< "$CHANGED_MS_LOG"

echo "✓ Todos los cambios fueron enviados correctamente"

