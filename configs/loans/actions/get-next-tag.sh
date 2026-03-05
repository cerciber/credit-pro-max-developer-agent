#!/bin/bash

# Script para obtener el nombre de la última subpágina (tag) creada en la wiki de Azure DevOps

# Verificar extensión de Azure DevOps
if ! az extension show --name azure-devops &> /dev/null; then
    az extension add --name azure-devops &> /dev/null
fi

# Cargar credenciales
CREDENTIALS_FILE="$AGENT_DIR/configs/$CONFIG_NAME/.credentials"
if [ -f "$CREDENTIALS_FILE" ]; then
    source "$CREDENTIALS_FILE"
    [ -n "$AZURE_TOKEN" ] && export AZURE_DEVOPS_EXT_PAT="$AZURE_TOKEN"
fi

# Verificar que jq esté instalado
if ! command -v jq &> /dev/null; then
    echo "ERROR: Se requiere jq para procesar las respuestas" >&2
    exit 1
fi

# Configurar variables
AZURE_ORG="EquipoInnovacionDigital"
AZURE_PROJECT="Prestamo Digital"
WIKI_IDENTIFIER="Prestamo-Digital.wiki"
PAGE_ID="545"

# Verificar que tenemos el token
if [ -z "$AZURE_TOKEN" ]; then
    echo "ERROR: No se encontró AZURE_TOKEN en las credenciales" >&2
    exit 1
fi

# Codificar el proyecto para la URL
if command -v python3 &> /dev/null; then
    ENCODED_PROJECT=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$AZURE_PROJECT', safe=''))")
else
    ENCODED_PROJECT=$(echo "$AZURE_PROJECT" | sed 's| |%20|g')
fi

# Obtener la página por ID
API_URL="https://dev.azure.com/$AZURE_ORG/$ENCODED_PROJECT/_apis/wiki/wikis/$WIKI_IDENTIFIER/pages/$PAGE_ID?recursionLevel=OneLevel&includeContent=false&api-version=7.1"
RESPONSE=$(curl -s -u :"$AZURE_TOKEN" "$API_URL")

# Verificar si la respuesta es válida
if [ $? -ne 0 ]; then
    echo "ERROR: No se pudo conectar a la API de Azure DevOps" >&2
    exit 1
fi

# Verificar si hay errores en la respuesta
ERROR_MESSAGE=$(echo "$RESPONSE" | jq -r '.message // empty')
if [ -n "$ERROR_MESSAGE" ]; then
    echo "ERROR: $ERROR_MESSAGE" >&2
    exit 1
fi

# Verificar si tiene subPages
if ! echo "$RESPONSE" | jq -e '.subPages' > /dev/null 2>&1; then
    echo "ERROR: La respuesta no contiene subPages" >&2
    exit 1
fi

# Verificar si hay subpáginas
SUBPAGE_COUNT=$(echo "$RESPONSE" | jq -r '[.subPages[] | select(.isParentPage != true)] | length')
if [ "$SUBPAGE_COUNT" -eq 0 ]; then
    echo "ERROR: No se encontraron subpáginas" >&2
    exit 1
fi

# Obtener la última subpágina (menor order = más reciente) y extraer el nombre del tag
LAST_SUBPAGE_PATH=$(echo "$RESPONSE" | jq -r '.subPages[] | select(.isParentPage != true) | [.order, .path] | @tsv' | sort -n | head -n 1 | cut -f2)

if [ -z "$LAST_SUBPAGE_PATH" ] || [ "$LAST_SUBPAGE_PATH" == "null" ]; then
    echo "ERROR: No se pudo determinar la última subpágina" >&2
    exit 1
fi

# Extraer el nombre del tag (última parte del path) y quitar el "v" inicial si existe
TAG_NAME=$(echo "$LAST_SUBPAGE_PATH" | sed 's|.*/||' | sed 's|^v||')

# Sumar 1 al último dígito de la versión (ej: 5.4.17 -> 5.4.18)
NEXT_VERSION=$(echo "$TAG_NAME" | awk -F. '{print $1"."$2"."($3+1)}')

# Imprimir la siguiente versión (ej: 5.4.18)
echo "$NEXT_VERSION"
