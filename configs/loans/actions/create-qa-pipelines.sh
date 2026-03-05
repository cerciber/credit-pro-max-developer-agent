#!/bin/bash

QA_TAGS_LOG="$1"

if [ -z "$QA_TAGS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de tags QA" >&2
    exit 1
fi

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops &> /dev/null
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

# Verificar que jq esté instalado
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq para procesar las respuestas" >&2
    exit 1
fi

# Función para codificar componentes de URL
url_encode() {
    local text="$1"
    echo -n "$text" | jq -sRr @uri
}

# Arrays para almacenar los resultados
declare -a MS_NAMES
declare -a PIPELINE_URLS

# Procesar cada línea del log de tags
while IFS= read -r line; do
    # Saltar líneas vacías
    [ -z "$line" ] && continue
    
    # Extraer ms_name y tag (formato: <ms_name>: <tag>)
    ms_name=$(echo "$line" | cut -d':' -f1 | xargs)
    tag=$(echo "$line" | cut -d':' -f2 | xargs)
    
    # Validar que tenemos ambos valores
    if [ -z "$ms_name" ] || [ -z "$tag" ]; then
        echo "ERROR: Formato inválido en línea: $line" >&2
        continue
    fi
    
    # Ignorar core-mock
    [ "$ms_name" = "core-mock" ] && continue
    
    # Nombre del pipeline
    pipeline_name="bcs-loans-${ms_name}-release-flow"
    
    # Verificar si el pipeline existe
    pipeline_info=$(az pipelines show \
        --name "$pipeline_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --output json 2>/dev/null)
    
    if [ -z "$pipeline_info" ] || [ "$pipeline_info" == "null" ]; then
        echo "ERROR: Pipeline $pipeline_name no encontrado para $ms_name" >&2
        continue
    fi
    
    # Obtener el ID del pipeline
    pipeline_id=$(echo "$pipeline_info" | jq -r '.id // empty')
    
    if [ -z "$pipeline_id" ] || [ "$pipeline_id" == "null" ]; then
        echo "ERROR: No se pudo obtener el ID del pipeline $pipeline_name" >&2
        continue
    fi
    
    # Ejecutar el pipeline desde el tag especificado
    # Usamos --branch para especificar la referencia del tag
    result=$(az pipelines run \
        --name "$pipeline_name" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --branch "refs/tags/$tag" \
        --output json 2>/dev/null)
    
    if [ $? -ne 0 ] || [ -z "$result" ]; then
        echo "ERROR: No se pudo ejecutar el pipeline $pipeline_name para $ms_name" >&2
        continue
    fi
    
    # Obtener el ID del run
    run_id=$(echo "$result" | jq -r '.id // empty')
    
    if [ -z "$run_id" ] || [ "$run_id" == "null" ]; then
        echo "ERROR: No se pudo obtener el ID del run del pipeline $pipeline_name" >&2
        continue
    fi
    
    # Construir la URL del pipeline
    ENCODED_PROJECT=$(url_encode "$AZURE_PROJECT")
    pipeline_url="https://dev.azure.com/$AZURE_ORG/$ENCODED_PROJECT/_build/results?buildId=$run_id"
    
    # Guardar el resultado
    MS_NAMES+=("$ms_name")
    PIPELINE_URLS+=("$pipeline_url")
    
done <<< "$QA_TAGS_LOG"

# Imprimir la lista de microservicios con sus URLs de pipeline
for i in "${!MS_NAMES[@]}"; do
    echo "${MS_NAMES[$i]}: ${PIPELINE_URLS[$i]}"
done

