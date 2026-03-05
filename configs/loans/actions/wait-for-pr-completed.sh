#!/bin/bash

PRS_LOG="$1"

if [ -z "$PRS_LOG" ]; then
    echo "ERROR: No se proporcionó el archivo PRS_LOG"
    exit 1
fi

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops
fi

# Verificar que jq esté instalado
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq para procesar las respuestas"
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
az devops configure --defaults organization="https://dev.azure.com/$AZURE_ORG" project="$AZURE_PROJECT" &> /dev/null

# Función para extraer el ID del PR desde la URL
extract_pr_id() {
    local url="$1"
    echo "$url" | grep -oE 'pullrequest/[0-9]+' | cut -d'/' -f2
}

# Función para verificar el estado del PR
check_pr_status() {
    local pr_id="$1"
    az repos pr show --id "$pr_id" --output json 2>/dev/null | jq -r '.status // ""' 2>/dev/null
}

# Procesar cada línea del PRS_LOG
while IFS= read -r line; do
    # Saltar líneas vacías
    [ -z "$line" ] && continue
    
    # Extraer URL del PR (formato: "microservicio: URL")
    pr_url=$(echo "$line" | sed 's/^[^:]*:[[:space:]]*//')
    
    if [ -z "$pr_url" ]; then
        echo "ERROR: No se pudo extraer la URL del PR de la línea: $line" >&2
        continue
    fi
    
    # Extraer ID del PR
    pr_id=$(extract_pr_id "$pr_url")
    
    if [ -z "$pr_id" ]; then
        echo "ERROR: No se pudo extraer el ID del PR de: $pr_url" >&2
        continue
    fi
    
    # Esperar a que el PR esté completado
    while true; do
        status=$(check_pr_status "$pr_id" 2>&1)
        status_exit=$?
        
        if [ $status_exit -ne 0 ]; then
            echo "ERROR: No se pudo verificar el estado del PR #$pr_id: $status" >&2
            sleep 10
            continue
        fi
        
        if [ "$status" = "completed" ]; then
            echo "✓ PR #$pr_id completado"
            break
        fi
        
        sleep 10
    done
    
done <<< "$PRS_LOG"
