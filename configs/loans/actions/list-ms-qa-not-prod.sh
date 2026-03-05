#!/bin/bash

# Script para listar microservicios que están en QA pero aún no en Prod.
# Revisa cada release-flow y comprueba si el último release tiene
# ReleaseNotesAsignacion = Succeeded. Si no, se considera "en QA pero no en prod".

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops
fi

# Directorio del script y config del config (loans)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_ROOT="$(dirname "$SCRIPT_DIR")"

# Cargar credenciales: desde agente (AGENT_DIR/configs/CONFIG_NAME) o local (CONFIG_ROOT/.credentials)
if [ -n "$AGENT_DIR" ] && [ -n "$CONFIG_NAME" ]; then
    CREDENTIALS_FILE="$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
else
    CREDENTIALS_FILE="$CONFIG_ROOT/.credentials"
fi
if [ -f "$CREDENTIALS_FILE" ]; then
    source "$CREDENTIALS_FILE"
    [ -n "$AZURE_TOKEN" ] && export AZURE_DEVOPS_EXT_PAT="$AZURE_TOKEN"
fi

# Buscar configs (mismo nivel que actions: configs/loans/configs)
CONFIGS_DIR="$CONFIG_ROOT/configs"
PIPELINE_LIBRARIES_FILE="$CONFIGS_DIR/pipeline_libraries.sh"

if [ ! -f "$PIPELINE_LIBRARIES_FILE" ]; then
    CONFIGS_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")/configs/loans/configs"
    PIPELINE_LIBRARIES_FILE="$CONFIGS_DIR/pipeline_libraries.sh"
fi

if [ ! -f "$PIPELINE_LIBRARIES_FILE" ]; then
    echo "ERROR: No se encontró pipeline_libraries.sh" >&2
    exit 1
fi

source "$PIPELINE_LIBRARIES_FILE"

# Configurar organización y proyecto
AZURE_ORG="EquipoInnovacionDigital"
AZURE_PROJECT="Prestamo Digital"
AZURE_ORG_URL="https://dev.azure.com/$AZURE_ORG"
az devops configure --defaults organization="$AZURE_ORG_URL" project="$AZURE_PROJECT" &> /dev/null

# Verificar jq
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq" >&2
    exit 1
fi

# Blacklist: ms_name a ignorar (no se listan aunque estén en QA y no en Prod)
BLACKLIST_MS=(
    authentication
    frontend
)

# Nombres de environment/phase que indican "en Prod": debe tener al menos uno en Succeeded
PRD_ENV_ASIG="PRD Asignación DevOps"
PRD_ENV_AUTO="PRD Autónomo"

# Proyecto codificado para URL (vsrm API)
PROJECT_ENC=$(echo -n "$AZURE_PROJECT" | jq -sRr @uri)
# Base URL del Release Management API (igual que la web, una sola llamada para todo)
VSRM_URL="https://vsrm.dev.azure.com/$AZURE_ORG/$PROJECT_ENC/_apis/release"
API_VERSION="api-version=7.1"

DEFINITIONS_JSON=$(az pipelines release definition list \
    --organization "$AZURE_ORG_URL" \
    --project "$AZURE_PROJECT" \
    --output json 2>&1)
if [ $? -ne 0 ] || [ -z "$DEFINITIONS_JSON" ] || [ "$DEFINITIONS_JSON" = "[]" ] || [ "$DEFINITIONS_JSON" = "null" ]; then
    echo "ERROR: No se pudo listar definiciones de release" >&2
    exit 1
fi

RELEASES_JSON=""
if [ -n "$AZURE_DEVOPS_EXT_PAT" ]; then
    RELEASES_JSON=$(curl -sS -L -u ":$AZURE_DEVOPS_EXT_PAT" \
        "$VSRM_URL/releases?\$top=1000&\$expand=environments&$API_VERSION" 2>&1)
else
    RELEASES_JSON=$(az rest --method get \
        --url "$VSRM_URL/releases?\$top=1000&\$expand=environments&$API_VERSION" \
        --resource "499b84ac-1321-427f-aa17-267ca6975798" \
        --output json 2>&1)
fi
if [ -z "$RELEASES_JSON" ] || ! echo "$RELEASES_JSON" | jq -e '.value' &>/dev/null; then
    echo "ERROR: No se pudo obtener la lista de releases (revisa PAT o permisos)" >&2
    exit 1
fi

# Considerar "en Prod" (no listar) si el último release tiene alguno de estos environments en Succeeded
PROCESSED=$(echo "$RELEASES_JSON" | jq -c '
  .value
  | group_by(.releaseDefinition.id)
  | map(sort_by(.createdOn) | reverse | .[0])
  | map(
      . as $r
      | ($r.environments // []) as $envs
      | (any($envs[]?; ((.name == "PRD Asignación DevOps" or .name == "PRD Autónomo") and (.status == "succeeded" or .status == "Succeeded")))) as $ok
      | {
          definitionName: .releaseDefinition.name,
          definitionId: .releaseDefinition.id,
          releaseId: .id,
          hasReleaseNotesSucceeded: $ok
        }
    )
')

declare -a PENDING_MS

is_blacklisted() {
    local name="$1"
    local b
    for b in "${BLACKLIST_MS[@]}"; do
        if [ "$name" = "$b" ]; then return 0; fi
    done
    return 1
}

for ms_name in "${!ALL_MS_LIBRARIES[@]}"; do
    is_blacklisted "$ms_name" && continue
    release_definition_name="bcs-loans-$ms_name-release-flow"
    row=$(echo "$PROCESSED" | jq -c --arg name "$release_definition_name" '.[] | select(.definitionName == $name)' 2>/dev/null | head -1)
    if [ -z "$row" ] || [ "$row" = "null" ]; then
        continue
    fi
    has_ok=$(echo "$row" | jq -r '.hasReleaseNotesSucceeded')
    if [ "$has_ok" != "true" ]; then
        PENDING_MS+=("$ms_name")
    fi
done

printf '%s\n' "${PENDING_MS[@]}"
 