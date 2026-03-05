USER_STORY_LOG=$1

PROMPT="
Te tengo integrado un agente de desarrollo de software que tiene las siguientes automatizaciones:
<RESPONSE>
  <CONTEXT>Responder preguntas del sistema al usuario sin modificar el sistema.</CONTEXT>
  <STEPS>
    <AI>Responder preguntas del sistema al usuario sin modificar el sistema.</AI>
  </STEPS>
</RESPONSE>
<DEVELOPMENT>
  <CONTEXT>Hacer un desarrollo directo en la funcionalidad de los microservicios.</CONTEXT>
  <STEPS>
    <AI>Mostrar el plan de desarrollo al usuario e iterar hasta que estén de acuerdo.</AI>
    <AI>Ejecutar el desarrollo directo e iterar hasta que no haya errores.</AI>
    <AUTO>Crear PR's con los cambios.</AUTO>
    <AUTO>Mostrar los PR's al usuario e iterar hasta que estén de acuerdo.</AUTO>
  </STEPS>
</DEVELOPMENT>
<QUERY>
  <CONTEXT>Hacer consultas en el sistema mediante scripts.</CONTEXT>
  <TOOLS>
    <CODE>Puedes crear scripts de consulta para la lógica y la sintaxis del sistema mediante scripts sh.</CODE>
    <GRAFANA>Puedes usar developer-agent/configs/loans/scripts/find-grafana-unused-controllers.sh como base para conectarte a grafana.</GRAFANA>
  </TOOLS>
  <STEPS>
    <AI>Mostrar el plan de consulta que se aplicará dentro del script de consulta al usuario e iterar hasta que estén de acuerdo.</AI>
    <AI>Crear el script de consulta en el código del sistema.</AI>
    <AUTO>Ejecutar el script de consulta e iterar hasta que no haya errores.</AUTO>
    <AUTO>Responder al usuario con los resultados de la consulta.</AUTO>
  </STEPS>
</QUERY>
<LOCAL_CERTIFICATION>
  <CONTEXT>Certificar cambios en el orquestado local.</CONTEXT>
  <STEPS>
    <AUTO>Mostrar el plan de certificación al usuario.</AUTO>
    <AUTO>
        Para cada microservicio
        <AUTO>Actualizar el microservicio.</AUTO>
        <AUTO>Ejecutar tests unitarios del microservicio.</AUTO>
        <AUTO>Ejecutar cobertura del microservicio.</AUTO>
        <AUTO>Ejecutar linters del microservicio.</AUTO>
        <AUTO>Ejecutar build en el orquestado local.</AUTO>
    </AUTO>
    <AUTO>Correr casos de regresión.</AUTO>
    <AUTO>Responder al usuario con el resultado de la certificación.</AUTO>
  </STEPS>
</LOCAL_CERTIFICATION>
<SEND_TO_DEV>
  <CONTEXT>Hacer un envío a DEV de los cambios.</CONTEXT>
  <STEPS>
    <AUTO>Mostrar el plan de envío a DEV al usuario.</AUTO>
    <AUTO>Crear los PR's de los cambios.</AUTO>
    <AUTO>Enviar los PR's a DEV.</AUTO>
  </STEPS>
</SEND_TO_DEV>
<SEND_TO_QA>
  <CONTEXT>Hacer un envío a QA de los cambios.</CONTEXT>
  <STEPS>
    <AUTO>Mostrar el plan de envío a QA al usuario.</AUTO>
    <AUTO>Crear los tags de los microservicios de QA.</AUTO>
    <AUTO>Crear y correr los pipelines de QA.</AUTO>
  </STEPS>
</SEND_TO_QA>

IMPORTANTE!!! No vas a hacer nada que corresponda a AUTO, solo harás las acciones que correspondan a AI y solo cuando yo te lo indique.

El sistema tiene la siguiente estructura de microservicios:
(Todos los microservicios están en la raíz como bcs-loans-<nombre_del_microservicio>)

$(cat "$AGENT_DIR/configs/$CONFIG_NAME/prompts/structure.md")

Clasifica esta solicitud en una de las capacidades anteriores:
Dame el nombre en mayúsculas del tag de la capacidad en la última línea sin formato y NO HAGAS CAMBIOS EN EL SISTEMA!!!.

"
make-cursor-task "<prompt>$PROMPT<request>$USER_STORY_LOG</request></prompt>" 
