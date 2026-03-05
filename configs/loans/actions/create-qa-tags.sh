#!/bin/bash

# No usar set -e porque queremos manejar errores manualmente y continuar

CHANGED_MS_LOG="$1"
NEXT_TAG="$2"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios" >&2
    exit 1
fi

if [ -z "$NEXT_TAG" ]; then
    echo "ERROR: No se proporcionó el tag" >&2
    exit 1
fi

# Cargar credenciales para obtener GIT_USER y GIT_EMAIL
CREDENTIALS_FILE="$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
if [ -f "$CREDENTIALS_FILE" ]; then
    source "$CREDENTIALS_FILE"
fi

# Verificar que tenemos las credenciales de git
if [ -z "$GIT_EMAIL" ]; then
    echo "ERROR: No se encontró GIT_EMAIL en las credenciales" >&2
    exit 1
fi

# Usar GIT_NAME si está disponible (nombre completo), sino usar GIT_USER (username)
GIT_NAME_FOR_TAG="${GIT_NAME:-$GIT_USER}"
if [ -z "$GIT_NAME_FOR_TAG" ]; then
    echo "ERROR: No se encontraron GIT_NAME ni GIT_USER en las credenciales" >&2
    exit 1
fi

# Función para obtener el siguiente sufijo alfabético (A, B, C, ..., Z, AA, AB, ...)
get_next_suffix() {
    local current_suffix="$1"
    if [ -z "$current_suffix" ]; then
        echo "A"
    else
        # Usar Python para incrementar el sufijo alfabético de forma correcta
        python3 -c "
suffix = '$current_suffix'
if not suffix:
    print('A')
else:
    # Convertir a número base 26 (A=1, B=2, ..., Z=26, AA=27, etc.)
    num = 0
    for char in suffix:
        num = num * 26 + (ord(char) - ord('A') + 1)
    num += 1
    # Convertir de vuelta a letras
    result = ''
    while num > 0:
        num -= 1
        result = chr(ord('A') + (num % 26)) + result
        num //= 26
    print(result)
" 2>/dev/null || echo "A"  # Fallback si Python no está disponible
    fi
}

# Arrays para almacenar los resultados
declare -a MS_NAMES
declare -a TAGS_CREATED

# Iterar sobre cada microservicio
while IFS= read -r ms_name; do
    # Saltar líneas vacías
    [ -z "$ms_name" ] && continue
    
    # Ignorar core-mock
    [ "$ms_name" = "core-mock" ] && continue
    
    # Agregar prefijo bcs-loans-
    repo_dir="bcs-loans-${ms_name}"
    
    if [ ! -d "$repo_dir" ]; then
        echo "ERROR: Directorio $repo_dir no encontrado" >&2
        exit 1
    fi
    
    if ! cd "$repo_dir" 2>/dev/null; then
        echo "ERROR: No se pudo cambiar al directorio $repo_dir para $ms_name" >&2
        exit 1
    fi
    
    # Determinar qué rama necesitamos
    target_branch=""
    if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
        target_branch="main"
    elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
        target_branch="master"
    else
        # Intentar un fetch rápido solo para actualizar referencias remotas
        if command -v timeout &> /dev/null; then
            fetch_output=$(timeout 10 git fetch origin --dry-run 2>&1)
            fetch_exit_code=$?
        else
            fetch_output=$(git fetch origin --dry-run 2>&1)
            fetch_exit_code=$?
        fi
        # Verificar nuevamente después del dry-run
        if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
            target_branch="main"
        elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
            target_branch="master"
        fi
    fi
    
    # Si no se determinó, intentar encontrarla ahora
    if [ -z "$target_branch" ]; then
        if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
            target_branch="main"
        elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
            target_branch="master"
        fi
    fi
    
    if [ -n "$target_branch" ]; then
        # Intentar checkout, si falla crear la rama desde origin
        checkout_output=$(git checkout -f "$target_branch" 2>&1)
        checkout_exit_code=$?
        if [ $checkout_exit_code -ne 0 ]; then
            checkout_output=$(git checkout -b "$target_branch" "origin/$target_branch" 2>&1)
            checkout_exit_code=$?
            if [ $checkout_exit_code -ne 0 ]; then
                echo "ERROR: No se pudo hacer checkout a $target_branch en $ms_name: $checkout_output" >&2
                cd - > /dev/null || true
                exit 1
            fi
        fi
        if command -v timeout &> /dev/null; then
            pull_output=$(timeout 15 git pull origin "$target_branch" 2>&1)
            pull_exit_code=$?
            if [ $pull_exit_code -eq 124 ]; then
                echo "ERROR: Timeout al hacer pull de $target_branch en $ms_name" >&2
                cd - > /dev/null || true
                exit 1
            fi
        else
            pull_output=$(git pull origin "$target_branch" 2>&1)
            pull_exit_code=$?
        fi
        if [ $pull_exit_code -ne 0 ]; then
            echo "ERROR: No se pudo hacer pull de $target_branch en $ms_name: $pull_output" >&2
            cd - > /dev/null || true
            exit 1
        fi
    else
        # Si no hay main ni master, hacer pull de la rama actual
        current_branch=$(git branch --show-current 2>/dev/null || echo "main")
        if command -v timeout &> /dev/null; then
            pull_output=$(timeout 15 git pull origin "$current_branch" 2>&1)
            pull_exit_code=$?
            if [ $pull_exit_code -eq 124 ]; then
                echo "ERROR: Timeout al hacer pull de $current_branch en $ms_name" >&2
                cd - > /dev/null || true
                exit 1
            fi
        else
            pull_output=$(git pull origin "$current_branch" 2>&1)
            pull_exit_code=$?
        fi
        if [ $pull_exit_code -ne 0 ]; then
            echo "ERROR: No se pudo hacer pull de $current_branch en $ms_name: $pull_output" >&2
            cd - > /dev/null || true
            exit 1
        fi
    fi
    
    # Empezar con el tag base sin sufijo
    BASE_TAG="QA${NEXT_TAG}"
    SUFFIX=""
    QA_TAG="$BASE_TAG"
    
    # Buscar un tag disponible agregando sufijos alfabéticos si es necesario
    # Usar ls-remote directamente sin hacer fetch completo
    if command -v timeout &> /dev/null; then
        remote_tags_output=$(timeout 10 git ls-remote --tags origin 2>&1)
        ls_remote_exit_code=$?
        if [ $ls_remote_exit_code -eq 124 ]; then
            echo "ERROR: Timeout al listar tags remotos en $ms_name" >&2
            cd - > /dev/null || true
            exit 1
        fi
    else
        remote_tags_output=$(git ls-remote --tags origin 2>&1)
        ls_remote_exit_code=$?
    fi
    
    if [ $ls_remote_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo listar tags remotos en $ms_name (código: $ls_remote_exit_code): $remote_tags_output" >&2
        cd - > /dev/null || true
        exit 1
    fi
    
    while echo "$remote_tags_output" | grep -q "refs/tags/$QA_TAG$"; do
        SUFFIX=$(get_next_suffix "$SUFFIX")
        QA_TAG="${BASE_TAG}${SUFFIX}"
    done
    
    # Borrar el tag local si existe (para evitar conflictos)
    if git rev-parse "$QA_TAG" >/dev/null 2>&1; then
        git tag -d "$QA_TAG" >/dev/null 2>&1 || true
    fi
    
    # Configurar usuario de git para este repositorio (usar nombre completo si está disponible)
    config_email_output=$(git config --local user.email "$GIT_EMAIL" 2>&1)
    config_email_exit_code=$?
    if [ $config_email_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo configurar user.email en $ms_name: $config_email_output" >&2
        cd - > /dev/null || true
        exit 1
    fi
    config_name_output=$(git config --local user.name "$GIT_NAME_FOR_TAG" 2>&1)
    config_name_exit_code=$?
    if [ $config_name_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo configurar user.name en $ms_name: $config_name_output" >&2
        cd - > /dev/null || true
        exit 1
    fi
    
    # Obtener el commit actual (HEAD) para crear el tag en ese commit específico
    current_commit=$(git rev-parse HEAD 2>&1)
    rev_parse_exit_code=$?
    if [ $rev_parse_exit_code -ne 0 ] || [ -z "$current_commit" ]; then
        echo "ERROR: No se pudo obtener el commit actual en $ms_name (código: $rev_parse_exit_code): $current_commit" >&2
        cd - > /dev/null || true
        exit 1
    fi
    
    # Crear el tag anotado en el commit actual (con autor y fecha)
    tag_create_output=$(git tag -a "$QA_TAG" "$current_commit" -m "$QA_TAG" 2>&1)
    tag_create_exit_code=$?
    if [ $tag_create_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo crear el tag $QA_TAG en $ms_name (código: $tag_create_exit_code): $tag_create_output" >&2
        cd - > /dev/null || true
        exit 1
    fi
    
    # Hacer push del tag
    push_output=$(git push origin "$QA_TAG" 2>&1)
    push_exit_code=$?
    if [ $push_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo hacer push del tag $QA_TAG en $ms_name (código: $push_exit_code): $push_output" >&2
        cd - > /dev/null || true
        exit 1
    fi
    
    # Guardar el resultado solo si todo fue exitoso
    MS_NAMES+=("$ms_name")
    TAGS_CREATED+=("$QA_TAG")
    
    cd - > /dev/null || true
done <<< "$CHANGED_MS_LOG"

# Imprimir la lista de microservicios con sus tags creados
for i in "${!MS_NAMES[@]}"; do
    echo "${MS_NAMES[$i]}: ${TAGS_CREATED[$i]}"
done
