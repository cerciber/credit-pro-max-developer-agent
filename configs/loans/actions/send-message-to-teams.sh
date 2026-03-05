#!/bin/bash

MESSAGE=$1
TO_EMAIL="catorres@fgs.co"
SUBJECT="AI-AGENT-APPROVE-REQUEST"

[ -z "$MESSAGE" ] && { echo "ERROR: No se proporcionó el mensaje" >&2; exit 1; }

# Cargar credenciales
[ -f "$AGENT_DIR/configs/$CONFIG_NAME/.credentials" ] && source "$AGENT_DIR/configs/$CONFIG_NAME/.credentials"

[ -z "$GIT_EMAIL" ] && { echo "ERROR: GIT_EMAIL no está configurada" >&2; exit 1; }
[ -z "$SMTP_PASSWORD" ] && { echo "ERROR: SMTP_PASSWORD no está configurada" >&2; exit 1; }

FROM_EMAIL="${GIT_EMAIL}"
SMTP_PASSWORD="${SMTP_PASSWORD}"

# Usar Python con smtplib (más confiable que curl para SMTP)
python3 <<PYTHON_SCRIPT
import smtplib
from email.mime.text import MIMEText
import sys

try:
    from_email = "$FROM_EMAIL"
    to_email = "$TO_EMAIL"
    smtp_password = "$SMTP_PASSWORD"
    subject = "$SUBJECT"
    
    # Escapar el mensaje correctamente
    message = """$MESSAGE"""
    
    msg = MIMEText(message, 'plain', 'utf-8')
    msg['From'] = from_email
    msg['To'] = to_email
    msg['Subject'] = subject
    
    server = smtplib.SMTP('smtp.office365.com', 587, timeout=30)
    server.starttls()
    server.login(from_email, smtp_password)
    server.send_message(msg)
    server.quit()
    print("Correo enviado exitosamente a $TO_EMAIL")
    sys.exit(0)
except smtplib.SMTPAuthenticationError as e:
    print(f"ERROR: Fallo de autenticación SMTP: {e}", file=sys.stderr)
    print("Posibles causas:", file=sys.stderr)
    print("  - La contraseña SMTP es incorrecta o ha expirado", file=sys.stderr)
    print("  - Se requiere una contraseña de aplicación (app password) para Office365", file=sys.stderr)
    print("  - La cuenta puede tener autenticación de dos factores habilitada", file=sys.stderr)
    sys.exit(1)
except smtplib.SMTPException as e:
    print(f"ERROR: Error SMTP: {e}", file=sys.stderr)
    sys.exit(1)
except Exception as e:
    print(f"ERROR: No se pudo enviar el correo: {e}", file=sys.stderr)
    import traceback
    traceback.print_exc(file=sys.stderr)
    sys.exit(1)
PYTHON_SCRIPT