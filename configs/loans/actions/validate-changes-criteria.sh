CHANGED_MS_LOG="$1"

if [ -z "$CHANGED_MS_LOG" ]; then
    echo "ERROR: No se proporcionó la lista de microservicios"
    exit 1
fi

GIT_CHANGES_TEXT=""

while IFS= read -r ms_name; do
    [ -z "$ms_name" ] && continue

    repo_dir="bcs-loans-${ms_name}"

    if [ ! -d "$repo_dir" ]; then
        echo "ERROR: Directorio $repo_dir no encontrado"
        exit 1
    fi

    # Obtener diff y status de git dentro del microservicio
    cd "$repo_dir" || exit 1

    CHANGES="$(git status && git --no-pager diff)"
    GIT_CHANGES_TEXT="${GIT_CHANGES_TEXT}"$'\n\n'"===== Cambios en $repo_dir ====="$'\n'"${CHANGES}"

    cd - > /dev/null || exit 1
done <<< "$CHANGED_MS_LOG"

VALIDATE_CHANGES_CRITERIA_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/validate-changes-criteria.md")
make-cursor-task "$GIT_CHANGES_TEXT\n\n$VALIDATE_CHANGES_CRITERIA_PROMPT" 
