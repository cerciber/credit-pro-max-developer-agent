#!/bin/bash

# Script para crear releases de todos los microservicios en Azure DevOps

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops
fi

# Cargar credenciales
CREDENTIALS_FILE="$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
if [ -f "$CREDENTIALS_FILE" ]; then
    source "$CREDENTIALS_FILE"
    [ -n "$AZURE_TOKEN" ] && export AZURE_DEVOPS_EXT_PAT="$AZURE_TOKEN"
fi

# Configurar organización y proyecto
AZURE_ORG="EquipoInnovacionDigital"
AZURE_PROJECT="Prestamo Digital"
AZURE_ORG_URL="https://dev.azure.com/$AZURE_ORG"
az devops configure --defaults organization="$AZURE_ORG_URL" &> /dev/null

# Cargar pipeline libraries
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIGS_DIR="$(dirname "$SCRIPT_DIR")/configs"
PIPELINE_LIBRARIES_FILE="$CONFIGS_DIR/pipeline_libraries.sh"
source "$PIPELINE_LIBRARIES_FILE"

# Verificar jq
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq"
    exit 1
fi

# Función para verificar si el pipeline existe
pipeline_exists() {
    local pipeline_name=$1
    local pipeline_info=$(az pipelines show \
        --name "$pipeline_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --output json 2>/dev/null)
    
    if [ -n "$pipeline_info" ] && [ "$pipeline_info" != "null" ]; then
        return 0  # Pipeline existe
    fi
    
    return 1  # Pipeline no existe
}

# Función para verificar si hay un release en curso
check_release_in_progress() {
    local pipeline_name=$1
    
    # Obtener el ID del pipeline primero
    local pipeline_id=$(az pipelines show \
        --name "$pipeline_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --query "id" \
        --output tsv 2>/dev/null)
    
    if [ -z "$pipeline_id" ]; then
        return 1  # No se pudo obtener el ID del pipeline
    fi
    
    # Obtener los últimos 5 runs para verificar si hay alguno en curso
    local releases_json=$(az pipelines runs list \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --pipeline-ids "$pipeline_id" \
        --query-order QueueTimeDesc \
        --top 5 \
        --output json 2>/dev/null)
    
    if [ -z "$releases_json" ] || [ "$releases_json" == "[]" ]; then
        return 1  # No hay releases
    fi
    
    # Verificar si alguno de los runs está en curso
    local in_progress=$(echo "$releases_json" | jq -r '.[] | select(.status == "inProgress" or .status == "notStarted" or .status == "queued") | .id' 2>/dev/null | head -1)
    
    if [ -n "$in_progress" ]; then
        return 0  # Hay un release en curso
    fi
    
    return 1  # No hay release en curso
}

# Procesar cada microservicio
for ms_name in "${!ALL_MS_LIBRARIES[@]}"; do
    release_name="bcs-loans-$ms_name-dev-flow"
    
    echo "----------------------------------------"
    echo "Microservicio: $ms_name"
    echo "Pipeline: $release_name"
    echo "----------------------------------------"
    
    # Verificar si el pipeline existe
    if ! pipeline_exists "$release_name"; then
        echo "  ⚠ Pipeline no existe: $release_name"
        echo "  → Saltando..."
        echo ""
        continue
    fi
    
    # Verificar si hay un release en curso
    echo "  → Verificando releases en curso..."
    if check_release_in_progress "$release_name"; then
        # Obtener información del release en curso para mostrarla
        pipeline_id=$(az pipelines show \
            --name "$release_name" \
            --project "$AZURE_PROJECT" \
            --organization "$AZURE_ORG_URL" \
            --query "id" \
            --output tsv 2>/dev/null)
        
        if [ -n "$pipeline_id" ]; then
            current_run=$(az pipelines runs list \
                --project "$AZURE_PROJECT" \
                --organization "$AZURE_ORG_URL" \
                --pipeline-ids "$pipeline_id" \
                --query-order QueueTimeDesc \
                --top 1 \
                --output json 2>/dev/null)
            
            if [ -n "$current_run" ] && [ "$current_run" != "[]" ]; then
                run_id=$(echo "$current_run" | jq -r '.[0].id // "N/A"' 2>/dev/null)
                run_status=$(echo "$current_run" | jq -r '.[0].status // "unknown"' 2>/dev/null)
                echo "  ⚠ Ya existe un release en curso (ID: $run_id, Estado: $run_status)"
            else
                echo "  ⚠ Ya existe un release en curso"
            fi
        else
            echo "  ⚠ Ya existe un release en curso"
        fi
        echo "  → Saltando creación de nuevo release"
        echo ""
        continue
    fi
    echo "  ✓ No hay releases en curso"
    
    # Crear nuevo release
    echo "  → Creando release..."
    
    result=$(az pipelines run \
        --name "$release_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --output json 2>/dev/null)
    
    if [ $? -eq 0 ] && [ -n "$result" ]; then
        run_id=$(echo "$result" | jq -r '.id // empty' 2>/dev/null)
        if [ -n "$run_id" ] && [ "$run_id" != "null" ]; then
            echo "  ✓ Release creado exitosamente (ID: $run_id)"
        else
            echo "  ✓ Release creado exitosamente"
        fi
    else
        echo "  ✗ Error al crear el release"
    fi
    echo ""
done

echo "========================================"
echo "Proceso completado"
echo "========================================"

