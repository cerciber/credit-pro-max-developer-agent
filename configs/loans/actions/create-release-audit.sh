#!/bin/bash

# Genera el release audit a partir del template, reemplazando las etiquetas
# por valores (release URLs y valores de prueba).
# Uso: create-release-audit.sh <PROD_RELEASE_URLS_LOG>
# Salida: contenido del release audit (se guarda en PROD_RELEASE_AUDIT_LOG)

PROD_RELEASE_URLS_LOG="$1"

if [ -z "$PROD_RELEASE_URLS_LOG" ]; then
    echo "ERROR: No se proporcionó el log de URLs de release (PROD_RELEASE_URLS_LOG)" >&2
    exit 1
fi

TEMPLATE_FILE="$AGENT_DIR/configs/$CONFIG_NAME/prompts/release-audit-template.md"
if [ ! -f "$TEMPLATE_FILE" ]; then
    echo "ERROR: No se encontró el template: $TEMPLATE_FILE" >&2
    exit 1
fi

# Fecha DD/MM/YYYY y hora actual + 2 horas después
CURRENT_DATE=$(date +%d/%m/%Y)
START_HOUR=$(date +%H:%M)
END_HOUR=$(date -d "+2 hours" +%H:%M)

# Valores de prueba
RELEASE_GOAL="Objetivo del release PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"
HISTORY_USER="- Historias de usuario PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"
SPECIAL_TASK="- Tareas especiales PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"
TEST_POST_RELEASE_HU="- Tarea de certificación post-release PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"
MONITORING="Screenshot del monitoreo post-release PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"
ROLLBACK_COMPONENTS="- Componentes del rollback PENDIENTE!!!!!!!!!!!!!!!!!!!!!!"

# Componentes: formato "- bcs-loans-{ms} [{release_name}](url)"
# Entrada: "ms_name: release_url: release_name" (wait-for-dev-release-completed) o "ms_name: url" (legacy)
COMPONENTS=""
while IFS= read -r line; do
    [ -z "$line" ] && continue
    # ¿Formato "ms_name: url: release_name"? (tercer campo = nombre del release, ej. Release-807)
    release_name="${line##*: }"
    release_name=$(echo "$release_name" | xargs)
    if [[ "$release_name" = Release-* ]]; then
        rest="${line%: $release_name}"
        ms_name="${rest%%: *}"
        ms_name=$(echo "$ms_name" | xargs)
        url="${rest#*: }"
        url=$(echo "$url" | xargs)
    else
        ms_name=$(echo "$line" | cut -d':' -f1 | xargs)
        url=$(echo "$line" | cut -d':' -f2- | xargs)
        url=$(echo "$url" | xargs)
        release_name=$(echo "$url" | sed -n 's/.*[?&]releaseId=\([0-9]*\).*/\1/p')
        [ -n "$release_name" ] && release_name="Release-$release_name" || release_name="Release-?"
    fi
    COMPONENTS="${COMPONENTS}- bcs-loans-${ms_name} [${release_name}](${url})"$'\n'
done <<< "$PROD_RELEASE_URLS_LOG"
[ -z "$COMPONENTS" ] && COMPONENTS="- (sin componentes en el log)"

# Leer template y reemplazar etiquetas de una línea
content=$(cat "$TEMPLATE_FILE")
content=$(echo "$content" | sed "s|<CURRENT_DATE>|$CURRENT_DATE|g")
content=$(echo "$content" | sed "s|<START_HOUR>|$START_HOUR|g")
content=$(echo "$content" | sed "s|<END_HOUR>|$END_HOUR|g")
content=$(echo "$content" | sed "s|<RELEASE_GOAL>|$RELEASE_GOAL|g")
content=$(echo "$content" | sed "s|<HISTORY_USER>|$HISTORY_USER|g")
content=$(echo "$content" | sed "s|<SPECIAL_TASK>|$SPECIAL_TASK|g")
content=$(echo "$content" | sed "s|<TEST_POST_RELEASE_HU>|$TEST_POST_RELEASE_HU|g")
content=$(echo "$content" | sed "s|<MONITORING>|$MONITORING|g")
content=$(echo "$content" | sed "s|<ROLLBACK_COMPONENTS>|$ROLLBACK_COMPONENTS|g")

# <COMPONENTS>: reemplazar la línea que contiene solo <COMPONENTS> por el listado (varias líneas)
content=$(
    echo "$content" | while IFS= read -r line; do
        if [ "$line" = "<COMPONENTS>" ]; then
            printf '%s' "$COMPONENTS"
        else
            echo "$line"
        fi
    done
)

echo "$content"
