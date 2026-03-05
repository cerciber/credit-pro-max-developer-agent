CHANGED_MS_LOG="$1"
BRANCH_NAME="$2"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

if [ -z "$BRANCH_NAME" ]; then
    echo "ERROR: No se proporcionó el nombre de la rama"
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
    
    # Obtener la rama actual
    current_branch=$(git rev-parse --abbrev-ref HEAD)
    
    # Verificar si estamos en la rama objetivo
    if [ "$current_branch" != "$BRANCH_NAME" ]; then
        echo "No estamos en la rama $BRANCH_NAME (estamos en $current_branch)"
        
        # Verificar si hay cambios sin commitear
        if [ -n "$(git status --porcelain)" ]; then
            echo "Hay cambios sin commitear, guardándolos temporalmente..."
            # Guardar cambios temporalmente (stash)
            git stash push -m "Cambios temporales antes de cambiar a main" || {
                echo "ERROR: No se pudieron guardar los cambios en $ms_name"
                cd - > /dev/null || exit 1
                exit 1
            }
            has_stash=true
        else
            has_stash=false
        fi
        
        # Cambiar a main
        echo "Cambiando a la rama main..."
        git checkout main || {
            echo "ERROR: No se pudo cambiar a main en $ms_name"
            cd - > /dev/null || exit 1
            exit 1
        }
        
        # Actualizar main del remoto
        echo "Actualizando main del remoto..."
        git pull origin main || {
            echo "ERROR: No se pudo actualizar main del remoto en $ms_name"
            cd - > /dev/null || exit 1
            exit 1
        }
        
        # Crear la rama del parámetro si no existe
        if git show-ref --verify --quiet refs/heads/"$BRANCH_NAME"; then
            echo "La rama $BRANCH_NAME ya existe, cambiando a ella..."
            git checkout "$BRANCH_NAME" || {
                echo "ERROR: No se pudo cambiar a la rama $BRANCH_NAME en $ms_name"
                cd - > /dev/null || exit 1
                exit 1
            }
        else
            echo "Creando la rama $BRANCH_NAME..."
            git checkout -b "$BRANCH_NAME" || {
                echo "ERROR: No se pudo crear la rama $BRANCH_NAME en $ms_name"
                cd - > /dev/null || exit 1
                exit 1
            }
        fi
        
        # Restaurar cambios si los había
        if [ "$has_stash" = true ]; then
            echo "Restaurando cambios guardados..."
            git stash pop || {
                echo "ADVERTENCIA: Hubo conflictos al restaurar los cambios en $ms_name"
            }
        fi
    else
        echo "Ya estamos en la rama $BRANCH_NAME"
    fi
    
    # Descartar .npmrc y .npmrc.backup si existen
    if [ -f ".npmrc" ]; then
        echo "Descartando .npmrc..."
        git checkout -- .npmrc 2>/dev/null || rm -f .npmrc
    fi
    
    if [ -f ".npmrc.backup" ]; then
        echo "Descartando .npmrc.backup..."
        git checkout -- .npmrc.backup 2>/dev/null || rm -f .npmrc.backup
    fi
    
    cd - > /dev/null || exit 1
    echo "✓ Microservicio $ms_name actualizado correctamente"
done <<< "$CHANGED_MS_LOG"

echo "✓ Todos los microservicios fueron actualizados correctamente"

