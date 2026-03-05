STORY_CODE=$1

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

# Obtener work item
WORK_ITEM_JSON=$(az boards work-item show --id "$STORY_CODE" --organization "https://dev.azure.com/$AZURE_ORG" --expand all --output json)

# Verificar que jq esté instalado
command -v jq &> /dev/null || { echo "ERROR: Se requiere jq para procesar el JSON"; exit 1; }

# Obtener comentarios desde la API
PROJECT=$(echo "$WORK_ITEM_JSON" | jq -r '.fields["System.TeamProject"] // ""')

if [ -n "$AZURE_TOKEN" ] && [ -n "$PROJECT" ]; then
    PROJECT_ENCODED=$(echo "$PROJECT" | sed 's/ /%20/g')
    
    # Iterar infinitamente hasta detectar nuevos comentarios
    while true; do
        COMMENTS_JSON=$(curl -s -u :"$AZURE_TOKEN" \
            "https://dev.azure.com/$AZURE_ORG/$PROJECT_ENCODED/_apis/wit/workItems/$STORY_CODE/comments?api-version=7.1-preview.3")
        
        # Verificar si hay comentarios con [AI]
        comment_count=$(echo "$COMMENTS_JSON" | jq '[.comments // [] | reverse | .[] | select(.text | contains("[AI]"))] | length' 2>/dev/null)
        
        if [ "$comment_count" -eq 0 ]; then
            sleep 10
            continue
        fi
        
        # Procesar cada comentario: mostrar los que tienen [AI] y marcarlos
        first=true
        echo "$COMMENTS_JSON" | jq -r '.comments // [] | reverse | .[] | select(.text | contains("[AI]")) | "\(.id)|\(.text)"' 2>/dev/null | \
        while IFS='|' read -r comment_id comment_text; do
            [ -z "$comment_id" ] && continue
            
            # Separador antes del comentario (excepto el primero)
            [ "$first" = false ] && echo "---"
            first=false
            
            echo "$comment_text"
            
            # Marcar como visto: reemplazar [AI] por [AI:✅]
            updated_text=$(echo "$comment_text" | sed 's/\[AI\]/[AI:✅]/g')
            curl -s -X PATCH -u :"$AZURE_TOKEN" \
                -H "Content-Type: application/json" \
                -d "{\"text\": $(echo "$updated_text" | jq -Rs .)}" \
                "https://dev.azure.com/$AZURE_ORG/$PROJECT_ENCODED/_apis/wit/workItems/$STORY_CODE/comments/$comment_id?api-version=7.1-preview.3" > /dev/null 2>&1
        done
        break
    done
fi
