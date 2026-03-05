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

# Arrays para almacenar los microservicios y sus release URLs
declare -a MS_NAMES
declare -a RELEASE_URLS

# Función para codificar componentes de URL
url_encode() {
    local text="$1"
    echo -n "$text" | jq -sRr @uri
}

# Función para construir la URL del release
build_release_url() {
    local release_id="$1"
    local encoded_project=$(url_encode "$AZURE_PROJECT")
    echo "https://dev.azure.com/$AZURE_ORG/$encoded_project/_releaseProgress?_a=release-pipeline-progress&releaseId=$release_id"
}

# Función para extraer el nombre del microservicio desde la línea del PR
extract_ms_name() {
    local line="$1"
    echo "$line" | cut -d':' -f1 | xargs
}

# Función para obtener el ID de la definición de release
get_release_definition_id() {
    local ms_name="$1"
    local release_definition_name
    
    # Determinar el nombre de la definición según el ambiente
    if [ "$ENVIRONMENT" = "DEV" ]; then
        release_definition_name="bcs-loans-${ms_name}-dev-flow"
    else
        release_definition_name="bcs-loans-${ms_name}-release-flow"
    fi
    
    # Listar todas las definiciones de release y buscar por nombre
    local definitions_json=$(az pipelines release definition list \
        --organization "$AZURE_ORG_URL" \
        --project "$AZURE_PROJECT" \
        --output json 2>&1)
    
    local list_exit=$?
    if [ $list_exit -ne 0 ]; then
        echo "ERROR: Fallo al listar definiciones de release: $definitions_json" >&2
        return 1
    fi
    
    if [ -z "$definitions_json" ] || [ "$definitions_json" == "[]" ] || [ "$definitions_json" == "null" ]; then
        echo "ERROR: No se encontraron definiciones de release" >&2
        return 1
    fi
    
    # Buscar la definición por nombre
    local definition_id=$(echo "$definitions_json" | jq -r ".[] | select(.name == \"$release_definition_name\") | .id" 2>/dev/null | head -1)
    
    if [ -z "$definition_id" ] || [ "$definition_id" == "null" ]; then
        # Listar nombres disponibles para depuración
        local available_names=$(echo "$definitions_json" | jq -r '.[].name' 2>/dev/null | head -5)
        echo "ERROR: No se encontró la definición de release: $release_definition_name" >&2
        return 1
    fi
    
    echo "$definition_id"
}

# Función para obtener el último release ID de una definición
get_latest_release_id() {
    local definition_id="$1"
    
    # Listar los releases de la definición
    local releases_json=$(az pipelines release list \
        --definition-id "$definition_id" \
        --organization "$AZURE_ORG_URL" \
        --project "$AZURE_PROJECT" \
        --top 1 \
        --output json 2>&1)
    
    local list_exit=$?
    if [ $list_exit -ne 0 ]; then
        echo "ERROR: Fallo al listar releases: $releases_json" >&2
        return 1
    fi
    
    if [ -z "$releases_json" ] || [ "$releases_json" == "[]" ] || [ "$releases_json" == "null" ]; then
        echo "ERROR: No se encontraron releases para la definición ID: $definition_id" >&2
        return 1
    fi
    
    # Extraer el ID del último release
    local release_id=$(echo "$releases_json" | jq -r '.[0].id // ""' 2>/dev/null)
    
    if [ -z "$release_id" ] || [ "$release_id" == "null" ] || [ "$release_id" == "" ]; then
        echo "ERROR: No se pudo obtener el ID del release desde: $releases_json" >&2
        return 1
    fi
    
    echo "$release_id"
}

# Función para verificar si el release está completado
check_release_completed() {
    local release_id="$1"
    
    # Obtener detalles del release
    local release_json=$(az pipelines release show \
        --id "$release_id" \
        --organization "$AZURE_ORG_URL" \
        --project "$AZURE_PROJECT" \
        --output json 2>&1)
    
    local show_exit=$?
    if [ $show_exit -ne 0 ]; then
        echo "ERROR: Fallo al obtener información del release: $release_json" >&2
        return 1
    fi
    
    if [ -z "$release_json" ] || [ "$release_json" == "null" ] || [ "$release_json" == "[]" ]; then
        echo "ERROR: No se pudo obtener información del release ID: $release_id" >&2
        return 1
    fi
    
    # Verificar el estado general del release
    local release_status=$(echo "$release_json" | jq -r '.status // ""' 2>/dev/null)
    
    # Si el release está abandonado o en draft, no está completado
    if [ "$release_status" = "abandoned" ] || [ "$release_status" = "draft" ]; then
        echo "incomplete"
        return 0
    fi
    
    # Obtener el número de environments
    local env_count=$(echo "$release_json" | jq -r '.environments | length' 2>/dev/null)
    
    if [ -z "$env_count" ] || [ "$env_count" == "null" ] || [ "$env_count" == "0" ]; then
        echo "incomplete"
        return 0
    fi
    
    # Determinar qué environment buscar según el ambiente
    local target_env_name
    if [ "$ENVIRONMENT" = "DEV" ]; then
        target_env_name="DEV"
    else
        target_env_name="QA"
    fi
    
    # Buscar específicamente el environment según el ambiente
    local target_env=$(echo "$release_json" | jq ".environments[]? | select(.name == \"$target_env_name\")" 2>/dev/null)
    
    if [ -z "$target_env" ] || [ "$target_env" == "null" ] || [ "$target_env" == "" ]; then
        # Intentar buscar con diferentes nombres posibles (case insensitive)
        target_env=$(echo "$release_json" | jq ".environments[]? | select(.name | ascii_upcase == \"$target_env_name\")" 2>/dev/null)
        if [ -z "$target_env" ] || [ "$target_env" == "null" ] || [ "$target_env" == "" ]; then
            # Intentar buscar cualquier environment que contenga el nombre
            target_env=$(echo "$release_json" | jq ".environments[]? | select(.name | contains(\"$target_env_name\") or contains(\"$(echo $target_env_name | tr '[:upper:]' '[:lower:]')\"))" 2>/dev/null)
        fi
        
        if [ -z "$target_env" ] || [ "$target_env" == "null" ] || [ "$target_env" == "" ]; then
            echo "ERROR: No se encontró el environment '$target_env_name' en el release $release_id" >&2
            echo "incomplete"
            return 0
        fi
    fi
    
    # Obtener el estado del environment objetivo
    local env_status=$(echo "$target_env" | jq -r '.status // ""' 2>/dev/null)
    local env_deployment_status=$(echo "$target_env" | jq -r '.deploymentStatus // ""' 2>/dev/null)
    
    # Verificar si el environment está completado (succeeded o partiallySucceeded)
    if [ "$env_status" = "succeeded" ] || [ "$env_status" = "partiallySucceeded" ] || \
       [ "$env_deployment_status" = "succeeded" ] || [ "$env_deployment_status" = "partiallySucceeded" ]; then
        # Verificar que no haya tareas fallidas
        local failed_tasks=$(echo "$target_env" | jq -r '.deploySteps[].releaseDeployPhases[].deploymentJobs[].tasks[]? | select(.status == "failed") | .name' 2>/dev/null)
        
        if [ -z "$failed_tasks" ]; then
            # Intentar otra ruta
            failed_tasks=$(echo "$target_env" | jq -r '.deployPhasesSnapshot[].deploymentJobs[].tasks[]? | select(.status == "failed") | .name' 2>/dev/null)
        fi
        
        if [ -n "$failed_tasks" ]; then
            echo "ERROR: Tareas fallidas encontradas en $target_env_name: $failed_tasks" >&2
            echo "failed"
            return 0
        fi
        
        echo "completed"
        return 0
    fi
    
    # Si el environment no está completado
    echo "incomplete"
    return 0
}

# Validar que PRS_LOG no esté vacío
if [ -z "$PRS_LOG" ] || [ "$PRS_LOG" == "" ]; then
    echo "ERROR: PRS_LOG está vacío" >&2
    exit 1
fi

# Procesar cada línea del PRS_LOG
line_count=0
while IFS= read -r line; do
    # Saltar líneas vacías
    [ -z "$line" ] && continue
    
    line_count=$((line_count + 1))
    
    # Extraer nombre del microservicio (formato: "microservicio: URL")
    ms_name=$(extract_ms_name "$line")
    
    if [ -z "$ms_name" ]; then
        echo "ERROR: No se pudo extraer el nombre del microservicio de la línea: $line" >&2
        continue
    fi
    
    # Obtener el ID de la definición de release
    temp_file=$(mktemp)
    definition_id=$(get_release_definition_id "$ms_name" 2>"$temp_file")
    definition_exit=$?
    if [ $definition_exit -ne 0 ] || [ -s "$temp_file" ]; then
        cat "$temp_file" >&2
        rm -f "$temp_file"
        continue
    fi
    rm -f "$temp_file"
    
    if [ -z "$definition_id" ]; then
        echo "ERROR: No se pudo obtener el ID de la definición de release para $ms_name" >&2
        continue
    fi
    
    # Esperar a que el release esté completado
    iteration=0
    max_iterations=360  # Máximo 1 hora (360 * 10 segundos)
    last_release_id=""
    
    while [ $iteration -lt $max_iterations ]; do
        iteration=$((iteration + 1))
        
        # Obtener el último release ID
        temp_file=$(mktemp)
        release_id=$(get_latest_release_id "$definition_id" 2>"$temp_file")
        release_id_exit=$?
        if [ $release_id_exit -ne 0 ] || [ -s "$temp_file" ]; then
            # Solo mostrar errores
            cat "$temp_file" >&2
            rm -f "$temp_file"
            sleep 10
            continue
        fi
        rm -f "$temp_file"
        
        if [ -z "$release_id" ]; then
            sleep 10
            continue
        fi
        
        # Si el release ID cambió, actualizar
        if [ "$release_id" != "$last_release_id" ]; then
            last_release_id="$release_id"
        fi
        
        # Verificar el estado del release
        temp_file=$(mktemp)
        status=$(check_release_completed "$release_id" 2>"$temp_file")
        status_exit=$?
        # Mostrar solo errores
        if [ $status_exit -ne 0 ] && [ -s "$temp_file" ]; then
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
            # Construir la URL del release
            release_url=$(build_release_url "$release_id")
            # Obtener el nombre del release (ej. "Release-807") desde la API
            release_name=$(az pipelines release show \
                --id "$release_id" \
                --organization "$AZURE_ORG_URL" \
                --project "$AZURE_PROJECT" \
                --output json 2>/dev/null | jq -r '.name // ""')
            [ -z "$release_name" ] && release_name="Release-$release_id"
            # Guardar en los arrays
            MS_NAMES+=("$ms_name")
            RELEASE_URLS+=("$release_url")
            # Salida: ms_name: release_url: release_name
            echo "$ms_name: $release_url: $release_name"
            break
        elif [ "$status" = "failed" ]; then
            if [ $((iteration % 6)) -eq 0 ]; then  # Log cada minuto
                echo "  [Iteración $iteration] Release $release_id falló, esperando nuevo release..." >&2
            fi
            # Continuar esperando por si se crea un nuevo release
            sleep 10
            continue
        fi
        
        # Si está incompleto, seguir esperando
        sleep 10
    done
    
    # Si se alcanzó el máximo de iteraciones
    if [ $iteration -ge $max_iterations ]; then
        echo "ERROR: Timeout esperando release completado para $ms_name después de $max_iterations iteraciones" >&2
        echo "ERROR: Último release ID verificado: $last_release_id" >&2
        echo "ERROR: Último estado: $status" >&2
        exit 1
    fi
    
done <<< "$PRS_LOG"

# Validar que se procesó al menos un microservicio
if [ $line_count -eq 0 ]; then
    echo "ERROR: No se encontraron líneas válidas en PRS_LOG" >&2
    exit 1
fi

# Validar que se completó al menos un release
if [ ${#MS_NAMES[@]} -eq 0 ]; then
    echo "ERROR: No se completó ningún release" >&2
    exit 1
fi
