SESSION_FILE="./.cursor-session-id"
PROJECT_ROOT="$(cd "$AGENT_DIR/.." && pwd)"
NEW_SESSION_ID=$(agent --workspace "$PROJECT_ROOT" create-chat)
echo "$NEW_SESSION_ID" > "$SESSION_FILE"
echo "Nueva sesión creada con ID: $NEW_SESSION_ID"
