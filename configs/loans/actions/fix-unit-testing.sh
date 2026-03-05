LAST_LOG=$1

FIX_UNIT_TESTING_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/fix-unit-testing.md")
make-cursor-task "$FIX_UNIT_TESTING_PROMPT. $LAST_LOG" 
