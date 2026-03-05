IA_RESPONSE=$1
STORY_CODE=$2

# Validar parámetros
[ -z "$IA_RESPONSE" ] && { echo "ERROR: Se requiere IA_RESPONSE como primer parámetro"; exit 1; }
[ -z "$STORY_CODE" ] && { echo "ERROR: Se requiere STORY_CODE como segundo parámetro"; exit 1; }
[[ ! "$STORY_CODE" =~ ^[0-9]+$ ]] && { echo "ERROR: STORY_CODE debe ser un número válido"; exit 1; }

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops
fi

# Cargar credenciales
[ -f "$AGENT_DIR/configs/$CONFIG_NAME/.credentials" ] && source "$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
[ -n "$AZURE_TOKEN" ] && export AZURE_DEVOPS_EXT_PAT="$AZURE_TOKEN"

# Configurar organización
AZURE_ORG="EquipoInnovacionDigital"
az devops configure --defaults organization="https://dev.azure.com/$AZURE_ORG" &> /dev/null

# Obtener work item para obtener el nombre del proyecto
WORK_ITEM_JSON=$(az boards work-item show --id "$STORY_CODE" --organization "https://dev.azure.com/$AZURE_ORG" --expand all --output json 2>&1)
if [ $? -ne 0 ]; then
    echo "ERROR: No se pudo obtener el work item $STORY_CODE"
    echo "$WORK_ITEM_JSON"
    exit 1
fi

# Verificar que jq esté instalado
command -v jq &> /dev/null || { echo "ERROR: Se requiere jq para procesar el JSON"; exit 1; }

# Instalar pandoc si no existe
if ! command -v pandoc &> /dev/null; then
    sudo apt-get install -y pandoc
fi

# Obtener el nombre del proyecto
PROJECT=$(echo "$WORK_ITEM_JSON" | jq -r '.fields["System.TeamProject"] // ""')

if [ -n "$AZURE_TOKEN" ] && [ -n "$PROJECT" ] && [ -n "$IA_RESPONSE" ]; then
    PROJECT_ENCODED=$(echo "$PROJECT" | sed 's/ /%20/g')

    HTML_RESPONSE=$(echo -e "[AI:🤖]\n\n$IA_RESPONSE" | pandoc -f markdown+autolink_bare_uris+lists_without_preceding_blankline -t html --no-highlight --wrap=preserve --eol=lf)
    curl -s -X POST -u :"$AZURE_TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"text\": $(echo "$HTML_RESPONSE" | jq -Rs .)}" \
        "https://dev.azure.com/$AZURE_ORG/$PROJECT_ENCODED/_apis/wit/workItems/$STORY_CODE/comments?api-version=7.1-preview.3" > /dev/null 2>&1
fi
