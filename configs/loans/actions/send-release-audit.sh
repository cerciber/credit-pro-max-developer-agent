#!/bin/bash

# Envía el release audit (markdown) a la wiki de Azure DevOps.
# Crea una página con nombre "v{TAG}" (ej. v3.4.5) o la actualiza si ya existe.
# Uso: send-release-audit.sh <NEXT_PROD_TAG> <PROD_RELEASE_AUDIT_LOG>

NEXT_PROD_TAG="$1"
PROD_RELEASE_AUDIT_LOG="$2"

if [ -z "$NEXT_PROD_TAG" ]; then
    echo "ERROR: No se proporcionó el tag (ej. 3.4.5)" >&2
    exit 1
fi

if [ -z "$PROD_RELEASE_AUDIT_LOG" ]; then
    echo "ERROR: No se proporcionó el contenido del release audit (markdown)" >&2
    exit 1
fi

# Nombre de la página = tag con "v" al inicio
PAGE_NAME="v${NEXT_PROD_TAG}"

# Cargar credenciales y config (misma que get-next-tag)
CREDENTIALS_FILE="$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
if [ -f "$CREDENTIALS_FILE" ]; then
    source "$CREDENTIALS_FILE"
    [ -n "$AZURE_TOKEN" ] && export AZURE_DEVOPS_EXT_PAT="$AZURE_TOKEN"
fi

if [ -z "$AZURE_TOKEN" ]; then
    echo "ERROR: No se encontró AZURE_TOKEN en las credenciales" >&2
    exit 1
fi

if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq" >&2
    exit 1
fi

AZURE_ORG="EquipoInnovacionDigital"
AZURE_PROJECT="Prestamo Digital"
WIKI_IDENTIFIER="Prestamo-Digital.wiki"
PAGE_ID="545"

# Codificar proyecto y path para URLs
url_encode() {
    local text="$1"
    if command -v python3 &> /dev/null; then
        python3 -c "import urllib.parse; print(urllib.parse.quote('$text', safe=''))"
    else
        echo -n "$text" | jq -sRr @uri
    fi
}

ENCODED_PROJECT=$(url_encode "$AZURE_PROJECT")

# Obtener path del padre (página 545) para crear la subpágina en el mismo lugar que los demás release audits
BASE_URL="https://dev.azure.com/$AZURE_ORG/$ENCODED_PROJECT/_apis/wiki/wikis/$WIKI_IDENTIFIER"
GET_PARENT_URL="${BASE_URL}/pages/$PAGE_ID?recursionLevel=0&includeContent=false&api-version=7.1"
PARENT_RESPONSE=$(curl -s -u :"$AZURE_TOKEN" "$GET_PARENT_URL")
ERROR_MSG=$(echo "$PARENT_RESPONSE" | jq -r '.message // empty')
if [ -n "$ERROR_MSG" ]; then
    echo "ERROR: No se pudo obtener la página padre: $ERROR_MSG" >&2
    exit 1
fi
PARENT_PATH=$(echo "$PARENT_RESPONSE" | jq -r '.path // ""')
if [ -z "$PARENT_PATH" ] || [ "$PARENT_PATH" = "null" ]; then
    echo "ERROR: No se pudo obtener el path de la página padre (ID $PAGE_ID)" >&2
    exit 1
fi

# Path de la página del release audit (subpágina del padre). La API espera path con / inicial.
PAGE_PATH="${PARENT_PATH}/${PAGE_NAME}"
PAGE_PATH="${PAGE_PATH//\/\//\/}"
[[ "$PAGE_PATH" != /* ]] && PAGE_PATH="/$PAGE_PATH"
ENCODED_PATH=$(url_encode "$PAGE_PATH")

# Comprobar si la página ya existe (GET devuelve 200 y ETag en cabecera)
GET_PAGE_URL="${BASE_URL}/pages?path=${ENCODED_PATH}&api-version=7.1"
HEADERS_FILE=$(mktemp)
trap 'rm -f "$HEADERS_FILE"' EXIT
HTTP_CODE=$(curl -s -w "%{http_code}" -o /dev/null -D "$HEADERS_FILE" -u :"$AZURE_TOKEN" "$GET_PAGE_URL")
ETAG=$(grep -i "^eTag:" "$HEADERS_FILE" 2>/dev/null | sed 's/^[Ee][Tt][Aa][Gg]:[[:space:]]*//' | tr -d '\r\n')

# Construir body JSON (el contenido se pasa por stdin para escapar correctamente)
BODY=$(printf '%s' "$PROD_RELEASE_AUDIT_LOG" | jq -R -s '{content: .}')

PUT_URL="${BASE_URL}/pages?path=${ENCODED_PATH}&api-version=7.1"
if [ "$HTTP_CODE" = "200" ] && [ -n "$ETAG" ]; then
    # Editar página existente (If-Match obligatorio)
    RESPONSE=$(curl -s -w "\n%{http_code}" -X PUT -u :"$AZURE_TOKEN" \
        -H "Content-Type: application/json" \
        -H "If-Match: $ETAG" \
        -d "$BODY" \
        "$PUT_URL")
else
    # Crear página nueva
    RESPONSE=$(curl -s -w "\n%{http_code}" -X PUT -u :"$AZURE_TOKEN" \
        -H "Content-Type: application/json" \
        -d "$BODY" \
        "$PUT_URL")
fi

HTTP_BODY=$(echo "$RESPONSE" | sed '$d')
HTTP_CODE_LAST=$(echo "$RESPONSE" | tail -n 1)

if [ "$HTTP_CODE_LAST" = "201" ] || [ "$HTTP_CODE_LAST" = "200" ]; then
    REMOTE_URL=$(echo "$HTTP_BODY" | jq -r '.remoteUrl // empty')
    if [ -n "$REMOTE_URL" ]; then
        echo "OK: Página $PAGE_NAME creada/actualizada: $REMOTE_URL"
    else
        echo "OK: Página $PAGE_NAME creada/actualizada en la wiki."
    fi
else
    ERROR_MSG=$(echo "$HTTP_BODY" | jq -r '.message // .')
    echo "ERROR: Wiki API devolvió $HTTP_CODE_LAST: ${ERROR_MSG:-$HTTP_BODY}" >&2
    exit 1
fi
