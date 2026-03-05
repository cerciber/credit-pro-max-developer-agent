#!/bin/bash

# Crea el tag de producción en cada microservicio de la lista.
# El tag que se pasa es el que se usa literalmente (sin prefijo QA ni validación).

CHANGED_MS_LOG="$1"
PROD_TAG="$2"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios" >&2
    exit 1
fi

if [ -z "$PROD_TAG" ]; then
    echo "ERROR: No se proporcionó el tag de producción" >&2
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

GIT_NAME_FOR_TAG="${GIT_NAME:-$GIT_USER}"
if [ -z "$GIT_NAME_FOR_TAG" ]; then
    echo "ERROR: No se encontraron GIT_NAME ni GIT_USER en las credenciales" >&2
    exit 1
fi

declare -a MS_NAMES
declare -a TAGS_CREATED

while IFS= read -r ms_name; do
    [ -z "$ms_name" ] && continue
    [ "$ms_name" = "core-mock" ] && continue

    repo_dir="bcs-loans-${ms_name}"

    if [ ! -d "$repo_dir" ]; then
        echo "ERROR: Directorio $repo_dir no encontrado" >&2
        exit 1
    fi

    if ! cd "$repo_dir" 2>/dev/null; then
        echo "ERROR: No se pudo cambiar al directorio $repo_dir para $ms_name" >&2
        exit 1
    fi

    target_branch=""
    if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
        target_branch="main"
    elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
        target_branch="master"
    else
        if command -v timeout &> /dev/null; then
            fetch_output=$(timeout 10 git fetch origin --dry-run 2>&1)
            fetch_exit_code=$?
        else
            fetch_output=$(git fetch origin --dry-run 2>&1)
            fetch_exit_code=$?
        fi
        if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
            target_branch="main"
        elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
            target_branch="master"
        fi
    fi

    if [ -z "$target_branch" ]; then
        if git show-ref --verify --quiet refs/remotes/origin/main 2>/dev/null; then
            target_branch="main"
        elif git show-ref --verify --quiet refs/remotes/origin/master 2>/dev/null; then
            target_branch="master"
        fi
    fi

    if [ -n "$target_branch" ]; then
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

    # Tag exacto pasado como argumento (sin prefijo QA ni sufijos)
    TAG_TO_USE="$PROD_TAG"

    if git rev-parse "$TAG_TO_USE" >/dev/null 2>&1; then
        git tag -d "$TAG_TO_USE" >/dev/null 2>&1 || true
    fi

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

    current_commit=$(git rev-parse HEAD 2>&1)
    rev_parse_exit_code=$?
    if [ $rev_parse_exit_code -ne 0 ] || [ -z "$current_commit" ]; then
        echo "ERROR: No se pudo obtener el commit actual en $ms_name (código: $rev_parse_exit_code): $current_commit" >&2
        cd - > /dev/null || true
        exit 1
    fi

    tag_create_output=$(git tag -a "$TAG_TO_USE" "$current_commit" -m "$TAG_TO_USE" 2>&1)
    tag_create_exit_code=$?
    if [ $tag_create_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo crear el tag $TAG_TO_USE en $ms_name (código: $tag_create_exit_code): $tag_create_output" >&2
        cd - > /dev/null || true
        exit 1
    fi

    push_output=$(git push origin "$TAG_TO_USE" 2>&1)
    push_exit_code=$?
    if [ $push_exit_code -ne 0 ]; then
        echo "ERROR: No se pudo hacer push del tag $TAG_TO_USE en $ms_name (código: $push_exit_code): $push_output" >&2
        cd - > /dev/null || true
        exit 1
    fi

    MS_NAMES+=("$ms_name")
    TAGS_CREATED+=("$TAG_TO_USE")

    cd - > /dev/null || true
done <<< "$CHANGED_MS_LOG"

for i in "${!MS_NAMES[@]}"; do
    echo "${MS_NAMES[$i]}: ${TAGS_CREATED[$i]}"
done
