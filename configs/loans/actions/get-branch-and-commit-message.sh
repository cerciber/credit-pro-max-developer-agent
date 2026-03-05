USER_STORY_LOG=$1

BRANCH_AND_COMMIT_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/get-branch-and-commit-message.md")

# Crear archivo temporal para capturar salida
TEMP_OUTPUT=$(mktemp)
trap "rm -f $TEMP_OUTPUT" EXIT

# Abrir descriptor 3 para mostrar salida en consola sin capturarla
exec 3>/dev/tty

# Ejecutar make-cursor-task, mostrar en consola y guardar en archivo temporal
make-cursor-task "$USER_STORY_LOG\n\n$BRANCH_AND_COMMIT_PROMPT" 2>&1 | tee "$TEMP_OUTPUT" >&3

# Cerrar descriptor 3
exec 3>&-

# Extraer el último JSON válido que contenga branch y commit_message
OUTPUT=$(cat "$TEMP_OUTPUT")
JSON_OUTPUT=$(echo "$OUTPUT" | jq -R 'fromjson? | select(.branch != null and .commit_message != null)' 2>/dev/null | jq -c '.' | tail -1)

# Si no se encontró, buscar en bloques de código markdown
if [ -z "$JSON_OUTPUT" ]; then
  JSON_OUTPUT=$(echo "$OUTPUT" | sed -n '/```json/,/```/p' | grep -v '```' | jq -c 'select(.branch != null and .commit_message != null)' 2>/dev/null | tail -1)
fi

# Validar que se obtuvo un JSON válido
if [ -z "$JSON_OUTPUT" ]; then
  echo "Error: No se pudo capturar un JSON válido con branch y commit_message" >&2
  exit 1
fi

# Validar que el JSON tiene la estructura correcta
if ! echo "$JSON_OUTPUT" | jq -e '.branch != null and .commit_message != null' >/dev/null 2>&1; then
  echo "Error: El JSON capturado no tiene la estructura correcta (branch y commit_message requeridos)" >&2
  exit 1
fi

# Imprimir solo el JSON a stdout (esto es lo que LAST_LOG capturará)
echo "$JSON_OUTPUT"
