SCRIPT_NAME=$1
cd "$WORKING_DIR"
# Ejecutar script y capturar toda la salida (stdout y stderr) para que sea el último log
bash "$AGENT_DIR/configs/loans/scripts/$SCRIPT_NAME" 2>&1
