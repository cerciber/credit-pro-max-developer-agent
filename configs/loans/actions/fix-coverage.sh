LAST_LOG=$1

FIX_COVERAGE_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/fix-coverage.md")
make-cursor-task "$LAST_LOG. $FIX_COVERAGE_PROMPT" 
