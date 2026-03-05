CHANGED_MS_LOG="$1"
BRANCH_NAME="$2"
COMMIT_MS="$3"
USER_STORY_LOG="$4"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

if [ -z "$BRANCH_NAME" ]; then
    echo "ERROR: No se proporcionó el nombre de la rama"
    exit 1
fi

if [ -z "$COMMIT_MS" ]; then
    echo "ERROR: No se proporcionó el mensaje de commit"
    exit 1
fi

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
az devops configure --defaults organization="https://dev.azure.com/$AZURE_ORG" project="$AZURE_PROJECT" &> /dev/null

# Verificar que jq esté instalado (para parsear respuestas JSON)
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq para procesar las respuestas"
    exit 1
fi

# Arrays para almacenar los microservicios y sus PRs
declare -a MS_NAMES
declare -a PR_URLS

# Función para codificar componentes de URL
url_encode() {
    local text="$1"
    echo -n "$text" | jq -sRr @uri
}

# Función para generar la descripción del PR
generate_pr_description() {
    local repo_name="$1"
    local commit_message="$2"
    
    cat <<EOF
# $repo_name

## Pull request checklist

Please check if your PR fulfills the following requirements:

- [x] Tests for the changes have been added (for bug fixes / features)
- [ ] Docs have been reviewed and added / updated if needed (for bug fixes / features)
- [x] Build was run locally and any changes were pushed
- [x] Lint has passed locally and any fixes were made for failures

## Pull request type

<!-- Please do not submit updates to dependencies unless it fixes an issue. -->

<!-- Please try to limit your pull request to one type, submit multiple pull requests if needed. -->

Please check the type of change your PR introduces:

- [x] :sparkles: Feature
- [ ] :bug: Bugfix
- [ ] :pencil2: Fixing typos
- [ ] :lipstick: :art: Code style update (formatting, renaming)
- [ ] :recycle: Refactoring (no functional changes, no api changes)
- [ ] :zap: Performance
- [ ] :pencil: Documentation content changes
- [ ] :white_check_mark: Unit testing
- [ ] :green_apple: Fixing something on ios
- [ ] :robot: Fixing something on android
- [ ] :ok_hand: Updating due to code review suggest
- [ ] :rocket: Release: v

## What is the current module?

<!-- Please describe the current behavior that you are modifying, or link to a relevant issue. -->

- $commit_message

## What is the new behavior?

<!-- Please describe the behavior or changes that are being added by this PR. -->

- $commit_message

## Does this introduce a breaking change?

- [ ] Yes
- [x] No

<!-- If this introduces a breaking change, please describe the impact and migration path for existing applications below. -->

## Other information

<!-- Any other information that is important to this PR such as screenshots of how the component looks before and after the change. -->



$commit_message
EOF
}

# Iterar sobre cada microservicio
while IFS= read -r ms_name; do
    # Saltar líneas vacías
    [ -z "$ms_name" ] && continue
    
    # Agregar prefijo bcs-loans-
    repo_dir="bcs-loans-${ms_name}"
    repo_name="$repo_dir"
    
    if [ ! -d "$repo_dir" ]; then
        echo "ERROR: Directorio $repo_dir no encontrado"
        exit 1
    fi
    
    cd "$repo_dir" || exit 1
    
    # Verificar que la rama existe en el remoto
    if ! git rev-parse --verify "origin/$BRANCH_NAME" >/dev/null 2>&1; then
        echo "ERROR: La rama $BRANCH_NAME no existe en el remoto para $ms_name" >&2
        echo "Asegúrate de que los cambios hayan sido enviados con send-changes.sh primero" >&2
        cd - > /dev/null || exit 1
        exit 1
    fi
    
    # Obtener la rama base (normalmente main o master)
    base_branch="main"
    if ! git show-ref --verify --quiet refs/remotes/origin/main; then
        base_branch="master"
        if ! git show-ref --verify --quiet refs/remotes/origin/master; then
            echo "ERROR: No se encontró rama base (main o master) en $ms_name"
            cd - > /dev/null || exit 1
            exit 1
        fi
    fi
    
    # Verificar si ya existe un PR para esta rama
    EXISTING_PR=$(az repos pr list \
        --repository "$repo_name" \
        --source-branch "$BRANCH_NAME" \
        --status active \
        --query "[0].pullRequestId" \
        --output tsv 2>/dev/null)
    
    if [ -n "$EXISTING_PR" ] && [ "$EXISTING_PR" != "null" ]; then
        ENCODED_PROJECT=$(url_encode "$AZURE_PROJECT")
        EXISTING_PR_URL="https://dev.azure.com/$AZURE_ORG/$ENCODED_PROJECT/_git/$repo_name/pullrequest/$EXISTING_PR"
        # Guardar en los arrays
        MS_NAMES+=("$ms_name")
        PR_URLS+=("$EXISTING_PR_URL")
        cd - > /dev/null || exit 1
        continue
    fi
    
    # Generar la descripción del PR usando el mensaje de commit del parámetro
    PR_DESC_FILE=$(mktemp)
    generate_pr_description "$repo_name" "$COMMIT_MS" > "$PR_DESC_FILE"
    PR_DESCRIPTION=$(cat "$PR_DESC_FILE")
    rm -f "$PR_DESC_FILE"

    PR_RESPONSE=$(az repos pr create \
        --repository "$repo_name" \
        --source-branch "$BRANCH_NAME" \
        --target-branch "$base_branch" \
        --title "$BRANCH_NAME" \
        --description "$PR_DESCRIPTION" \
        --auto-complete true \
        --output json 2>&1)
    
    if [ $? -eq 0 ]; then
        PR_ID=$(echo "$PR_RESPONSE" | jq -r '.pullRequestId // ""' 2>/dev/null)
        
        if [ -n "$PR_ID" ] && [ "$PR_ID" != "null" ] && [ "$PR_ID" != "" ]; then
            # Construir siempre la URL del PR usando el formato correcto
            ENCODED_PROJECT=$(url_encode "$AZURE_PROJECT")
            FINAL_PR_URL="https://dev.azure.com/$AZURE_ORG/$ENCODED_PROJECT/_git/$repo_name/pullrequest/$PR_ID"
            # Guardar en los arrays
            MS_NAMES+=("$ms_name")
            PR_URLS+=("$FINAL_PR_URL")
        else
            echo "ERROR: PR creado pero no se pudo obtener el ID para $ms_name" >&2
            echo "$PR_RESPONSE" >&2
            cd - > /dev/null || exit 1
            exit 1
        fi
    else
        echo "ERROR: No se pudo crear el Pull Request para $ms_name" >&2
        echo "$PR_RESPONSE" >&2
        cd - > /dev/null || exit 1
        exit 1
    fi
    
    cd - > /dev/null || exit 1
done <<< "$CHANGED_MS_LOG"

# Mostrar la lista de microservicios con sus PRs
if [ ${#MS_NAMES[@]} -gt 0 ]; then
    for i in "${!MS_NAMES[@]}"; do
        echo "${MS_NAMES[$i]}: ${PR_URLS[$i]}"
    done
fi
