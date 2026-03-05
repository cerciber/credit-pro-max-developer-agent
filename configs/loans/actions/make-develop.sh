USER_STORY_LOG=$1

STRUCTURE_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/structure.md")
DEVELOP_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/make-develop.md")
make-cursor-task "$STRUCTURE_PROMPT\n\n$DEVELOP_PROMPT\n\n$USER_STORY_LOG" 
