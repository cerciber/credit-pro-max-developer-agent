STORY_CODE=$1
get-values "$STORY_CODE"

response_action() {
  # Preguntar a la IA
  run "ask-to-cursor.sh" "Responde a la siguiente solicitud sin hacer preguntas y sin cambios en el sistema: <request>$USER_STORY_LOG</request>" || exit
  IA_RESPONSE=$LAST_LOG

  # Reponder al usuario
  run "respond-to-user.sh" "$IA_RESPONSE" "$STORY_CODE" || exit
}

query_action() {
  # Preguntar a la IA
  run "ask-to-cursor.sh" "Dame el plan que aplicarás dentro del script de consulta para la siguiente solicitud sin pedir confirmación ni hacer preguntas y di que se está creando el script de consulta: <request>$USER_STORY_LOG</request>" || exit
  IA_RESPONSE=$LAST_LOG

  # Reponder al usuario
  run "respond-to-user.sh" "$IA_RESPONSE" "$STORY_CODE" || exit

  # Crear script
  run "create-script.sh" "$IA_RESPONSE" || exit

  LAST_LOG=""
  while true; do

    # Fixear error si existe
    ERROR_LOG=$LAST_LOG
    run "fix-error.sh" "$ERROR_LOG" || exit

    # Obtener nombre del script
    run "get-script-name.sh" || exit
    SCRIPT_NAME=$(echo "$LAST_LOG" | tail -n 1)

    # Ejecutar script
    run -nt "run-script.sh" "$SCRIPT_NAME" || continue
    SCRIPT_RESPONSE=$LAST_LOG

    break
  done

  # Reponder al usuario
  run "respond-to-user.sh" "$SCRIPT_RESPONSE" "$STORY_CODE" || exit
}

development_action() {
  # Preguntar a la IA
  run "ask-to-cursor.sh" "Dame el plan de desarrollo que aplicarás sin modificar el sistema, IMPORTANTE: NO HAGAS CAMBIOS EN EL SISTEMA!!!: <request>$USER_STORY_LOG</request>" || exit
  IA_RESPONSE=$LAST_LOG

  # Validar si hay preguntas pendientes
  run "validate-pending-questions.sh" "$IA_RESPONSE" || exit
  IA_PENDING_QUESTIONS_RESPONSE="$(echo "$LAST_LOG" | tail -n 1)"

  # Reponder al usuario
  run "respond-to-user.sh" "$IA_RESPONSE" "$STORY_CODE" || exit

  # Si hay preguntas pendientes
  if [ "$IA_PENDING_QUESTIONS_RESPONSE" = "true" ]; then
    return
  fi
  
  # Obtener nombre de la rama y mensaje de commit
  if [ -z "$BRANCH_NAME" ] || [ -z "$COMMIT_MS" ]; then
    run "get-branch-and-commit-message.sh" "$USER_STORY_LOG" || exit
    save-value "$STORY_CODE" "BRANCH_NAME" "$(echo "$LAST_LOG" | jq -r '.branch')"
    save-value "$STORY_CODE" "COMMIT_MS" "$(echo "$LAST_LOG" | jq -r '.commit_message')"
  fi

  # Hacer el desarrollo
  run "make-develop.sh" "$USER_STORY_LOG" || exit

  # Obtener los microservicios con cambios 
  run "get-changed-ms.sh" "$BRANCH_NAME" || exit
  save-value "$STORY_CODE" "CHANGED_MS_LOG" "$LAST_LOG"

  # Enviar cambios al remoto
  run "send-changes.sh" "$CHANGED_MS_LOG" "$BRANCH_NAME" "$COMMIT_MS" || exit

  # TODO: crear los prs con toda la información necesaria
  # Crear PR's con los cambios
  run "create-prs.sh" "$CHANGED_MS_LOG" "$BRANCH_NAME" "$COMMIT_MS" "$USER_STORY_LOG" || exit
  save-value "$STORY_CODE" "PRS_LOG" "$LAST_LOG"

  # Preguntar a la IA
  run "ask-to-cursor.sh" "Dame un mensaje de respuesta para el usuario con los links de esos prs creados y un resumen de los cambios: $PRS_LOG" || exit
  IA_RESPONSE=$LAST_LOG

  # Reponder al usuario
  run "respond-to-user.sh" "$IA_RESPONSE" "$STORY_CODE" || exit
}

local_certification_action() {
  # Reponder al usuario
  run "respond-to-user.sh" "Realizando certificación local..." "$STORY_CODE" || exit

  # Obtener nombre de la rama y mensaje de commit
  if [ -z "$BRANCH_NAME" ] || [ -z "$COMMIT_MS" ]; then
    run "get-branch-and-commit-message.sh" "$USER_STORY_LOG" || exit
    save-value "$STORY_CODE" "BRANCH_NAME" "$(echo "$LAST_LOG" | jq -r '.branch')"
    save-value "$STORY_CODE" "COMMIT_MS" "$(echo "$LAST_LOG" | jq -r '.commit_message')"
  fi

  # Obtener los microservicios con cambios 
  run "get-changed-ms.sh" "$BRANCH_NAME" || exit
  save-value "$STORY_CODE" "CHANGED_MS_LOG" "$LAST_LOG"

  # Iterar sobre cada microservicio individualmente
  while IFS= read -r CURRENT_MS_LOG; do
    
    # Iterar sobre el estado
    LAST_LOG=""
    while true; do

      # Fixear error si existe
      ERROR_LOG=$LAST_LOG
      run "fix-error.sh" "$ERROR_LOG" "$CHANGED_MS_LOG" || exit

      # Actualizar el microservicio
      run "update-repos.sh" "$CURRENT_MS_LOG" "$BRANCH_NAME" || continue

      # Correr tests unitarios del microservicio
      run "validate-unit-testing.sh" "$CURRENT_MS_LOG" || continue
      
      # Correr cobertura del microservicio
      run "run-coverage.sh" "$CURRENT_MS_LOG" || continue

      # Correr linters del microservicio
      run "apply-linters.sh" "$CURRENT_MS_LOG" || continue

      # Correr microservicios modificados en el orquestado local
      run "run-changed-services.sh" "$CURRENT_MS_LOG" || continue 

      # Validar estado de los pods
      run "validate-pods-status.sh" "$CURRENT_MS_LOG" || continue

      break
    done
  done <<< "$CHANGED_MS_LOG"

  # Si no pasaron los casos de regresión
  if ! run "run-regression-cases.sh"; then
    # Obtener error de los casos de regresión
    REGRESSION_ERROR_LOG=$(echo "$LAST_LOG" | tail -n 10)

    # Obtener mensaje
    run "ask-to-cursor.sh" "Dame un mensaje de respuesta para el usuario indicando que se presentó el siguiente error, y preguntale como proceder: $REGRESSION_ERROR_LOG" || exit
    IA_RESPONSE=$LAST_LOG

    # Reponder al usuario
    run "respond-to-user.sh" "$IA_RESPONSE" "$STORY_CODE" || exit

    return
  fi

  # Obtener los microservicios con cambios 
  run "get-changed-ms.sh" "$BRANCH_NAME" || exit
  save-value "$STORY_CODE" "CHANGED_MS_LOG" "$LAST_LOG"

  # Enviar cambios al remoto
  run "send-changes.sh" "$CHANGED_MS_LOG" "$BRANCH_NAME" "$COMMIT_MS" || exit

  # TODO: crear los prs con toda la información necesaria
  # Crear PR's con los cambios
  run "create-prs.sh" "$CHANGED_MS_LOG" "$BRANCH_NAME" "$COMMIT_MS" "$USER_STORY_LOG" || exit
  save-value "$STORY_CODE" "PRS_LOG" "$LAST_LOG"

  # Formatear PR's a markdown con links bien formateados
  FORMATTED_PRS_LOG="### Se han certificado los siguientes cambios en el orquestado local:\n$(echo "$PRS_LOG" | sed 's/^/- /')"

  # Reponder al usuario
  run "respond-to-user.sh" "$FORMATTED_PRS_LOG" "$STORY_CODE" || exit
}

send-to-dev-action() {
  # Formatear PR's a markdown con links bien formateados
  FORMATTED_PRS_LOG="### Enviando los siguientes cambios a DEV:\n$(echo "$PRS_LOG" | sed 's/^/- /')"

  # Reponder al usuario
  run "respond-to-user.sh" "$FORMATTED_PRS_LOG" "$STORY_CODE" || exit

  # Formatear PR's a texto para Teams
  run "format-teams-pr-text.sh" "$PRS_LOG" || exit
  FORMATTED_TEAMS_MESSAGE=$LAST_LOG

  # Enviar PR a teams para aprobación del equipo
  run "send-message-to-teams.sh" "$FORMATTED_TEAMS_MESSAGE" || exit

  # Esperar a que el PR esté completado
  run "wait-for-pr-completed.sh" "$PRS_LOG"

  # Esperar a que se complete el pipeline de dev
  run "wait-for-dev-pipeline-completed.sh" "DEV" "$PRS_LOG"

  # Esperar a que se complete el release de dev
  run "wait-for-dev-release-completed.sh" "DEV" "$PRS_LOG"
  save-value "$STORY_CODE" "DEV_RELEASE_URLS_LOG" "$LAST_LOG"

  # Formatear releases a markdown con links bien formateados
  FORMATTED_DEV_RELEASES_LOG="### Se han completado los siguientes releases en DEV...\n$(echo "$DEV_RELEASE_URLS_LOG" | sed 's/^/- /')"

  # # Reponder al usuario
  run "respond-to-user.sh" "$FORMATTED_DEV_RELEASES_LOG" "$STORY_CODE" || exit
}

send-to-qa-action() {
  # Formatear PR's a markdown con links bien formateados
  FORMATTED_PRS_LOG="### Enviando los siguientes cambios a QA:\n$(echo "$PRS_LOG" | sed 's/^/- /')"

  # Reponder al usuario
  run "respond-to-user.sh" "$FORMATTED_PRS_LOG" "$STORY_CODE" || exit

  # Obtener la siguiente versión de la tag
  run "get-next-tag.sh" || exit 1
  NEXT_TAG=$LAST_LOG

  # Crear tags para QA
  run "create-qa-tags.sh" "$CHANGED_MS_LOG" "$NEXT_TAG" || exit 1
  save-value "$STORY_CODE" "QA_TAGS_LOG" "$LAST_LOG"

  # Crear pipelines para QA
  run "create-qa-pipelines.sh" "$QA_TAGS_LOG" || exit 1
  save-value "$STORY_CODE" "QA_PIPELINES_URLS_LOG" "$LAST_LOG"

  # Esperar a que se complete el pipeline de QA
  run "wait-for-dev-pipeline-completed.sh" "QA" "$PRS_LOG"

  # Esperar a que se complete el release de QA
  run "wait-for-dev-release-completed.sh" "QA" "$PRS_LOG"
  save-value "$STORY_CODE" "QA_RELEASE_URLS_LOG" "$LAST_LOG"

  # Formatear releases a markdown con links bien formateados
  FORMATTED_QA_RELEASES_LOG="### Se han completado los siguientes releases en QA:\n$(echo "$QA_RELEASE_URLS_LOG" | sed 's/^/- /')"

  # # Reponder al usuario
  run "respond-to-user.sh" "$FORMATTED_QA_RELEASES_LOG" "$STORY_CODE" || exit
}

send-to-prod-action() {
  # Listar microservicios en QA que aún no están en Prod
  if [ -z "$MS_QA_NOT_PROD_LOG" ]; then
    run "list-ms-qa-not-prod.sh" || exit
    save-value "$STORY_CODE" "MS_QA_NOT_PROD_LOG" "$LAST_LOG"
  else
    echo "$MS_QA_NOT_PROD_LOG"
  fi

  # Obtener la siguiente versión de la tag
  if [ -z "$NEXT_PROD_TAG" ]; then
    run "get-next-tag.sh" || exit 1
    save-value "$STORY_CODE" "NEXT_PROD_TAG" "$LAST_LOG"
  else
    echo "$NEXT_PROD_TAG"
  fi

  # Crear tags para PROD
  if [ -z "$PROD_TAGS_LOG" ]; then
    run "create-prod-tags.sh" "$MS_QA_NOT_PROD_LOG" "$NEXT_TAG" || exit 1
    save-value "$STORY_CODE" "PROD_TAGS_LOG" "$LAST_LOG"
  else
    echo "$PROD_TAGS_LOG"
  fi

  # Crear pipelines para PROD
  run "create-qa-pipelines.sh" "$PROD_TAGS_LOG" || exit 1
  save-value "$STORY_CODE" "PROD_PIPELINES_URLS_LOG" "$LAST_LOG"

  # Esperar a que se complete el pipeline de QA
  run "wait-for-dev-pipeline-completed.sh" "QA" "$PROD_PIPELINES_URLS_LOG"

  # Esperar a que se complete el release de QA
  run "wait-for-dev-release-completed.sh" "QA" "$PROD_PIPELINES_URLS_LOG"
  save-value "$STORY_CODE" "PROD_RELEASE_URLS_LOG" "$LAST_LOG"

  # Crear release audit para PROD
  run "create-release-audit.sh" "$PROD_RELEASE_URLS_LOG" || exit 1
  save-value "$STORY_CODE" "PROD_RELEASE_AUDIT_LOG" "$LAST_LOG"

  # Enviar release audit a Azure DevOps
  run "send-release-audit.sh" "$NEXT_PROD_TAG" "$PROD_RELEASE_AUDIT_LOG" || exit 1

  # PENDIENTE:
  # - Agregar objetivo del release
  # - Agregar historias de usuario
  # - Agregar Special task
  # - Agregar tarea de test post-release
  # - Agregar componentes del rollback
  # - Mandar release a PROD
  # - Agregar screenshot del monitoreo post-release
}

execute_action() {
  # Obtener la función del mapa de acciones
  local action_fn=${ACTION_MAP["$ACTION_TYPE"]}

  if [ -n "$action_fn" ]; then
    $action_fn "$IA_RESPONSE" "$STORY_CODE" || exit
  else
    echo "Acción no válida"
    exit 1
  fi
}

while true; do
  # Leer la historia del usuario
  run "read-user-story.sh" "$STORY_CODE" || exit
  USER_STORY_LOG=$LAST_LOG

  # Validar tipo de acción de la respuesta
  run "validate-action-type.sh" "$USER_STORY_LOG" "$IA_RESPONSE" || exit
  ACTION_TYPE=$(echo "$LAST_LOG" | tail -n 1 | sed 's/\*\{2\}//g')

  # Mapeo de acciones a ejecutar
  declare -A ACTION_MAP=(
    ["RESPONSE"]="response_action"
    ["QUERY"]="query_action"
    ["DEVELOPMENT"]="development_action"
    ["LOCAL_CERTIFICATION"]="local_certification_action"
    ["SEND_TO_DEV"]="send-to-dev-action"
    ["SEND_TO_QA"]="send-to-qa-action"
    ["SEND_TO_PROD"]="send-to-prod-action"
  )
  execute_action

done
