source ./config/functions.sh

# Run graph
log "Running agent..."
cd "$WORKING_DIR"
chmod +x "$AGENT_DIR/configs/$CONFIG_NAME/graph.sh"
source "$AGENT_DIR/configs/$CONFIG_NAME/graph.sh" "$@"
log "Agent process finished"
