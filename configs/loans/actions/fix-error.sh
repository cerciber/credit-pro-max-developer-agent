ERROR_LOG=$1
CHANGED_MS_LOG=$2

if [ -z "$ERROR_LOG" ]; then
    echo "No error log provided"
    exit 0
fi

FIX_ERROR_PROMPT=$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/fix-error.md")
make-cursor-task "$ERROR_LOG\n\n$FIX_ERROR_PROMPT\n\n$CHANGED_MS_LOG"
