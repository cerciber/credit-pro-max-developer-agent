PRS_LOG=$1

[ -z "$PRS_LOG" ] && { echo "ERROR: No se proporcionó PRS_LOG" >&2; exit 1; }

PRS_LINES=$(echo "$PRS_LOG")

if [ $(echo "$PRS_LINES" | wc -l) -eq 1 ]; then
  HEADER='<p class="editor-paragraph">Hola team!<br><br>Ayuda con el siguiente PR:</p><br>'
else
  HEADER='<p class="editor-paragraph">Hola team!<br><br>Ayuda con los siguientes PR&apos;s:</p><br>'
fi

MSG="$HEADER"

while IFS= read -r line; do
  if [[ "$line" =~ ^([^:]+):[[:space:]]*(.+)$ ]]; then
    NAME="${BASH_REMATCH[1]}"
    URL="${BASH_REMATCH[2]}"
    MSG+="<p class=\"editor-paragraph\">${NAME}: <a href=\"${URL}\" class=\"editor-link\">${URL}</a></p><br>"
  fi
done <<< "$PRS_LINES"

echo "$MSG"

