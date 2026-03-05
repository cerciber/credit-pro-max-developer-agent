#!/bin/bash

ENVIRONMENT="$1"
PRS_LOG="$2"

if [ -z "$ENVIRONMENT" ]; then
    echo "ERROR: No se proporcionó el ambiente (DEV o QA)" >&2
    exit 1
fi

if [ -z "$PRS_LOG" ]; then
    echo "ERROR: No se proporcionó el archivo PRS_LOG" >&2
    exit 1
fi

# Validar que el ambiente sea DEV o QA
if [ "$ENVIRONMENT" != "DEV" ] && [ "$ENVIRONMENT" != "QA" ]; then
    echo "ERROR: El ambiente debe ser DEV o QA" >&2
    exit 1
fi

# Convertir a minúsculas para usar en nombres
env_lower=$(echo "$ENVIRONMENT" | tr '[:upper:]' '[:lower:]')

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops &> /dev/null
fi

# Verificar que jq esté instalado
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq para procesar las respuestas" >&2
    exit 1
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
az devops configure --defaults organization="$AZURE_ORG_URL" project="$AZURE_PROJECT" &> /dev/null

# Función para extraer el nombre del microservicio desde la línea del PR
extract_ms_name() {
    local line="$1"
    echo "$line" | cut -d':' -f1 | xargs
}

# Función para verificar el estado del release
check_release_status() {
    local ms_name="$1"
    local pipeline_name
    
    # Determinar el nombre del pipeline según el ambiente
    if [ "$ENVIRONMENT" = "DEV" ]; then
        pipeline_name="bcs-loans-${ms_name}-dev-flow"
    else
        pipeline_name="bcs-loans-${ms_name}-release-flow"
    fi
    
    # Obtener el ID del pipeline
    local pipeline_id=$(az pipelines show \
        --name "$pipeline_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --query "id" \
        --output tsv 2>/dev/null)
    
    if [ -z "$pipeline_id" ] || [[ "$pipeline_id" =~ ^[^0-9] ]]; then
        echo "ERROR: No se pudo obtener el ID del pipeline $pipeline_name" >&2
        return 1
    fi
    
    # Obtener el último run del pipeline
    local run_json=$(az pipelines runs list \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --pipeline-ids "$pipeline_id" \
        --query-order QueueTimeDesc \
        --top 1 \
        --output json 2>/dev/null)
    
    if [ -z "$run_json" ] || [ "$run_json" == "[]" ]; then
        echo "ERROR: No se encontraron runs para el pipeline $pipeline_name" >&2
        return 1
    fi
    
    # Extraer el estado del último run
    echo "$run_json" | jq -r '.[0].status // ""' 2>/dev/null
}

# Procesar cada línea del PRS_LOG
while IFS= read -r line; do
    # Saltar líneas vacías
    [ -z "$line" ] && continue
    
    # Extraer nombre del microservicio (formato: "microservicio: URL")
    ms_name=$(extract_ms_name "$line")
    
    if [ -z "$ms_name" ]; then
        echo "ERROR: No se pudo extraer el nombre del microservicio de la línea: $line" >&2
        continue
    fi
    
    # Esperar a que el release esté completado
    while true; do
        # Capturar solo stdout (el estado), stderr va directamente a stderr
        temp_file=$(mktemp)
        status=$(check_release_status "$ms_name" 2>"$temp_file")
        status_exit=$?
        # Mostrar solo errores
        if [ $status_exit -ne 0 ] || [ -s "$temp_file" ]; then
            cat "$temp_file" >&2
        fi
        rm -f "$temp_file"
        
        if [ $status_exit -ne 0 ]; then
            sleep 10
            continue
        fi
        
        # Limpiar el status de espacios en blanco y saltos de línea
        status=$(echo "$status" | xargs)
        
        if [ "$status" = "completed" ]; then
            echo "✓ Pipeline de $ms_name completado"
            break
        fi
        
        sleep 10
    done
    
done <<< "$PRS_LOG"
