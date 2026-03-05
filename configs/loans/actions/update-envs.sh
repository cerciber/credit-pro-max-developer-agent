#!/bin/bash

# Script para comparar variables de entorno locales con las de Azure DevOps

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
ENVS_DIR="$CONFIGS_DIR/dev-envs"
source "$PIPELINE_LIBRARIES_FILE"

# Verificar jq
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq"
    exit 1
fi

# Función para cargar variables locales desde archivo .env
load_local_envs() {
    local env_file=$1
    declare -A local_vars
    
    if [ ! -f "$env_file" ]; then
        return 1
    fi
    
    while IFS= read -r line || [ -n "$line" ]; do
        # Saltar líneas vacías y comentarios
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        
        # Dividir solo en el primer =
        key="${line%%=*}"
        value="${line#*=}"
        
        # Limpiar espacios en blanco de la clave
        key=$(echo "$key" | xargs)
        
        # Limpiar espacios al final del valor (preservar espacios internos y =)
        value=$(echo "$value" | sed 's/[[:space:]]*$//')
        
        # Eliminar comillas dobles al inicio y al final si están presentes
        if [[ "$value" =~ ^\".*\"$ ]]; then
            value="${value#\"}"
            value="${value%\"}"
        fi
        
        if [ -n "$key" ]; then
            local_vars["$key"]="$value"
        fi
    done < "$env_file"
    
    # Devolver el array (usando una técnica de "retorno" mediante variables globales)
    for key in "${!local_vars[@]}"; do
        echo "$key=${local_vars[$key]}"
    done
}

# Procesar cada microservicio
for ms_name in "${!ALL_MS_LIBRARIES[@]}"; do
    group_name="${ALL_MS_LIBRARIES[$ms_name]}"
    local_env_file="$ENVS_DIR/.env.$ms_name"
    
    # Verificar si existe el archivo local
    if [ ! -f "$local_env_file" ]; then
        continue
    fi
    
    # Cargar variables locales
    declare -A local_vars
    while IFS= read -r line || [ -n "$line" ]; do
        # Saltar líneas vacías y comentarios
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        
        # Dividir solo en el primer =
        key="${line%%=*}"
        value="${line#*=}"
        
        # Limpiar espacios en blanco de la clave
        key=$(echo "$key" | xargs)
        
        # Limpiar espacios al final del valor (preservar espacios internos y =)
        value=$(echo "$value" | sed 's/[[:space:]]*$//')
        
        # Eliminar comillas dobles al inicio y al final si están presentes
        if [[ "$value" =~ ^\".*\"$ ]]; then
            value="${value#\"}"
            value="${value%\"}"
        fi
        
        if [ -n "$key" ]; then
            local_vars["$key"]="$value"
        fi
    done < "$local_env_file"
    
    # Obtener variables de Azure
    group_info=$(az pipelines variable-group list \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --query "[?name=='$group_name']" \
        --output json 2>/dev/null)
    
    if [ -z "$group_info" ] || [ "$group_info" == "[]" ]; then
        # Si no existe en Azure, mostrar todas las variables locales como diferentes
        if [ ${#local_vars[@]} -gt 0 ]; then
            echo "----------------------------------------"
            echo "Microservicio: $ms_name (no existe en Azure)"
            echo "----------------------------------------"
            for key in "${!local_vars[@]}"; do
                echo "$key"
                echo "  -> LOC: ${local_vars[$key]}"
                echo "  -> DEV: [NO EXISTE]"
                echo ""
            done
        fi
        continue
    fi
    
    # Obtener ID del grupo
    group_id=$(echo "$group_info" | jq -r '.[0].id // empty' 2>/dev/null)
    
    if [ -z "$group_id" ] || [ "$group_id" == "null" ]; then
        continue
    fi
    
    # Obtener variables de Azure
    variables_json=$(az pipelines variable-group show \
        --id "$group_id" \
        --project "$AZURE_PROJECT" \
        --organization "$AZURE_ORG_URL" \
        --output json 2>/dev/null)
    
    if [ -z "$variables_json" ]; then
        continue
    fi
    
    # Cargar variables de Azure en un array asociativo
    declare -A azure_vars
    var_keys=$(echo "$variables_json" | jq -r '.variables | keys[]' 2>/dev/null)
    
    while IFS= read -r key; do
        [ -z "$key" ] && continue
        var_value=$(echo "$variables_json" | jq -r ".variables.\"$key\".value // \"\"" 2>/dev/null)
        is_secret=$(echo "$variables_json" | jq -r ".variables.\"$key\".isSecret // false" 2>/dev/null)
        
        # Limpiar espacios al final del valor de Azure
        var_value=$(echo "$var_value" | sed 's/[[:space:]]*$//')
        
        # Eliminar comillas dobles al inicio y al final si están presentes
        if [[ "$var_value" =~ ^\".*\"$ ]]; then
            var_value="${var_value#\"}"
            var_value="${var_value%\"}"
        fi
        
        # Si es secreto y no tenemos el valor, usar marcador especial
        if [ "$is_secret" == "true" ] && [ -z "$var_value" ]; then
            azure_vars["$key"]="[SECRET]"
        else
            azure_vars["$key"]="$var_value"
        fi
    done <<< "$var_keys"
    
    # Comparar variables locales con Azure y actualizar
    has_differences=false
    
    # Mostrar encabezado del microservicio
    echo "----------------------------------------"
    echo "Microservicio: $ms_name"
    echo "----------------------------------------"
    
    for local_key in "${!local_vars[@]}"; do
        local_value="${local_vars[$local_key]}"
        
        if [ -z "${azure_vars[$local_key]}" ]; then
            # Variable local no existe en Azure - crear
            has_differences=true
            echo "$local_key"
            echo "  -> LOC: $local_value"
            echo "  -> DEV: [NO EXISTE] -> CREANDO..."
            
            # Crear variable en Azure
            az pipelines variable-group variable create \
                --group-id "$group_id" \
                --name "$local_key" \
                --value "$local_value" \
                --project "$AZURE_PROJECT" \
                --organization "$AZURE_ORG_URL" &>/dev/null
            
            if [ $? -eq 0 ]; then
                echo "  -> ✓ Actualizado en Azure"
            else
                echo "  -> ✗ Error al actualizar"
            fi
            echo ""
        elif [ "${azure_vars[$local_key]}" != "$local_value" ]; then
            # Valores diferentes - actualizar
            azure_value="${azure_vars[$local_key]}"
            has_differences=true
            echo "$local_key"
            echo "  -> LOC: $local_value"
            echo "  -> DEV: $azure_value -> ACTUALIZANDO..."
            
            # Actualizar variable en Azure
            az pipelines variable-group variable update \
                --group-id "$group_id" \
                --name "$local_key" \
                --value "$local_value" \
                --project "$AZURE_PROJECT" \
                --organization "$AZURE_ORG_URL" &>/dev/null
            
            if [ $? -eq 0 ]; then
                echo "  -> ✓ Actualizado en Azure"
            else
                echo "  -> ✗ Error al actualizar"
            fi
            echo ""
        fi
    done
    
    # Si no hubo diferencias, mostrar mensaje
    if [ "$has_differences" = false ]; then
        echo "  ✓ Todas las variables están sincronizadas"
        echo ""
    fi
    
    # Limpiar arrays
    unset local_vars
    unset azure_vars
done
