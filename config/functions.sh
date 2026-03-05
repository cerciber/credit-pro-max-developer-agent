CONFIG_NAME=$1
export CONFIG_NAME
shift


PROJECT_REALTIVE_PATH=""

WORKING_DIR="$(pwd)/../$PROJECT_REALTIVE_PATH"
export WORKING_DIR	

AGENT_DIR="$(pwd)"
export AGENT_DIR

log() {
  echo -e "\033[34m###############################################################"
  echo -e "➜  $1\033[0m"
}

filter_cursor_output() {
  while IFS= read -r line; do
    # Ignorar mensajes del usuario
    (echo "$line" | jq -e '.message.role == "user"' > /dev/null 2>&1) && continue
    # Extraer el texto del mensaje
    extracted_text=$(echo "$line" | jq -r '.message.content[0].text // empty' 2>/dev/null)
    # Filtrar espacios y saltos de línea del inicio y final
    extracted_text=$(printf '%s' "$extracted_text" | sed -z 's/^[[:space:]\n\r]*//;s/[[:space:]\n\r]*$//')
    [ -n "$extracted_text" ] && printf "%s" "$extracted_text"
  done
  echo
}
export -f filter_cursor_output

LAST_LOG=""

run() {
  local no_truncate=false
  [ "$1" == "-nt" ] && no_truncate=true && shift 1
  
  log "Running $1..."

  # Give execute permissions to script
  chmod +x "$AGENT_DIR/configs/$CONFIG_NAME/actions/$1"
  
  # Run script, show output in real time and capture it
  set -o pipefail
  if [ "$no_truncate" == "true" ]; then
    LAST_LOG=$(bash -e "$AGENT_DIR/configs/$CONFIG_NAME/actions/$1" "${@:2}" 2>&1 | tee /dev/tty)
  else
    LAST_LOG=$(bash -e "$AGENT_DIR/configs/$CONFIG_NAME/actions/$1" "${@:2}" 2>&1 | tee /dev/tty | tail -n 100)
  fi
  local exit_code=${PIPESTATUS[0]}
  set +o pipefail
  return $exit_code
}

make-cursor-task() {
  # Set CURSOR_API_KEY with a fixed value at the beginning
  export CURSOR_API_KEY="key_0cda2f03d8f9299f3f88b0fbe7cfc6a346b0bafeb586dc09e085498c58ecadc6"

  # Create session if no exists
  if [ ! -f "$AGENT_DIR/.cursor-session-id" ]; then
    source $AGENT_DIR/actions/new-chat.sh
  fi
  SESSION_ID=$(cat $AGENT_DIR/.cursor-session-id)

  # Calculate project root (where .cursorignore is located)
  # AGENT_DIR is developer-agent, so project root is one level up
  PROJECT_ROOT="$(cd "$AGENT_DIR/.." && pwd)"
  export PROJECT_ROOT

  (set -o pipefail; CURSOR_API_KEY="$CURSOR_API_KEY" agent --workspace "$PROJECT_ROOT" --resume "$SESSION_ID" --print --force --output-format stream-json chat "$1" | filter_cursor_output) || exit
}
export -f make-cursor-task

# Función para cargar todas las llaves y valores como variables
get-values() {
  local story_code="$1"
  
  if [ -z "$story_code" ]; then
    echo "Error: Se requiere STORY_CODE como primer parámetro" >&2
    return 1
  fi
  
  local session_dir="$AGENT_DIR/configs/$CONFIG_NAME/sessions/${story_code}"
  
  if [ ! -d "$session_dir" ]; then
    return 0
  fi
  
  # Iterar sobre todos los archivos .txt en la carpeta de sesión
  for key_file in "$session_dir"/*.txt; do
    # Verificar que el archivo existe (por si no hay archivos .txt)
    [ -f "$key_file" ] || continue
    
    # Extraer el nombre de la variable (nombre del archivo sin .txt)
    local key=$(basename "$key_file" .txt)
    
    # Leer el contenido del archivo
    local value=$(cat "$key_file")
    
    # Exportar como variable
    export "$key"="$value"
  done
}
export -f get-values

# Función para guardar una llave-valor en la sesión
save-value() {
  local story_code="$1"
  local key="$2"
  local value="$3"
  
  if [ -z "$story_code" ]; then
    echo "Error: Se requiere STORY_CODE como primer parámetro" >&2
    return 1
  fi
  
  if [ -z "$key" ]; then
    echo "Error: Se requiere una llave para guardar" >&2
    return 1
  fi
  
  local session_dir="$AGENT_DIR/configs/$CONFIG_NAME/sessions/${story_code}"
  local key_file="$session_dir/${key}.txt"
  
  # Crear directorio de sesión para el STORY_CODE si no existe
  mkdir -p "$session_dir"
  
  # Guardar el valor en el archivo (el nombre del archivo es la key)
  echo -n "$value" > "$key_file"

  # Exportar como variable
  export "$key"="$value"
}
export -f save-value

log "Initializing cursor agent..."

# Add ~/.local/bin to your PATH
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
