CURRENT_MS_LOG="$1"

if [ -z "$CURRENT_MS_LOG" ]; then
    echo "ERROR: No se proporcionó el nombre del microservicio"
    exit 1
fi

# El nombre del microservicio viene sin el prefijo bcs-loans-
ms_name="$CURRENT_MS_LOG"

# Saltar líneas vacías
[ -z "$ms_name" ] && {
    echo "ERROR: Nombre de microservicio vacío"
    exit 1
}

# Construir el nombre completo del deployment
deployment_name="bcs-loans-${ms_name}"
namespace="bcs-loans"

echo "Validando estado de pods para: $deployment_name"

# Verificar que kubectl esté disponible
if ! command -v kubectl &> /dev/null; then
    echo "ERROR: kubectl no está instalado o no está en el PATH"
    exit 1
fi

# Verificar que el namespace exista
if ! kubectl get namespace "$namespace" &> /dev/null; then
    echo "ERROR: El namespace '$namespace' no existe"
    exit 1
fi

# Verificar que el deployment exista
if ! kubectl get deployment "$deployment_name" -n "$namespace" &> /dev/null; then
    echo "ERROR: El deployment '$deployment_name' no existe en el namespace '$namespace'"
    exit 1
fi

# Obtener el estado de los pods del deployment y esperar hasta que haya solo uno activo
max_wait_attempts=12
wait_attempt=1

while [ $wait_attempt -le $max_wait_attempts ]; do
    # Obtener todos los pods
    all_pods=$(kubectl get pods -n "$namespace" -l app="$deployment_name" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    
    if [ -z "$all_pods" ]; then
        echo "ERROR: No se encontraron pods para el deployment '$deployment_name'"
        exit 1
    fi
    
    # Filtrar pods activos (sin deletionTimestamp)
    pods=""
    for pod_name in $all_pods; do
        deletion_timestamp=$(kubectl get pod "$pod_name" -n "$namespace" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null)
        if [ -z "$deletion_timestamp" ]; then
            pods="${pods}${pod_name} "
        fi
    done
    
    pods=$(echo "$pods" | xargs)
    
    if [ -z "$pods" ]; then
        echo "ERROR: No se encontraron pods activos para el deployment '$deployment_name'"
        exit 1
    fi
    
    # Contar pods activos
    pod_count=$(echo "$pods" | wc -w)
    
    if [ "$pod_count" -eq 1 ]; then
        echo "Pod activo encontrado: $pods"
        break
    elif [ "$pod_count" -gt 1 ]; then
        if [ $wait_attempt -eq 1 ]; then
            echo "Se encontraron $pod_count pods activos. Esperando a que el rollout termine..."
            echo "Pods encontrados: $pods"
        fi
        if [ $wait_attempt -lt $max_wait_attempts ]; then
            echo "  Esperando 10 segundos antes del siguiente intento ($wait_attempt/$max_wait_attempts)..."
            sleep 10
        fi
    fi
    
    wait_attempt=$((wait_attempt + 1))
done

# Si después de todos los intentos todavía hay más de un pod, usar solo el primero
pod_count=$(echo "$pods" | wc -w)
if [ "$pod_count" -gt 1 ]; then
    echo "⚠ ADVERTENCIA: Después de $max_wait_attempts intento(s) todavía hay $pod_count pods activos"
    echo "Validando solo el primer pod: $(echo "$pods" | cut -d' ' -f1)"
    pods=$(echo "$pods" | cut -d' ' -f1)
fi

# Verificar el estado de cada pod
all_pods_healthy=true
for pod in $pods; do
    echo "Verificando pod: $pod"
    
    # Obtener el estado del pod
    pod_status=$(kubectl get pod "$pod" -n "$namespace" -o jsonpath='{.status.phase}' 2>/dev/null)
    pod_ready=$(kubectl get pod "$pod" -n "$namespace" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    
    echo "  Estado: $pod_status"
    echo "  Ready: $pod_ready"
    
    # Verificar que el pod esté en estado Running
    if [ "$pod_status" != "Running" ]; then
        echo "  ✗ ERROR: El pod '$pod' no está en estado Running (estado actual: $pod_status)"
        echo "  Mostrando logs disponibles del pod:"
        pod_logs=$(kubectl logs "$pod" -n "$namespace" --tail=100 2>&1)
        if [ -n "$pod_logs" ]; then
            echo "$pod_logs" | sed 's/^/    /'
        else
            echo "    (No hay logs disponibles aún)"
        fi
        all_pods_healthy=false
        continue
    fi
    
    # Verificar que el pod esté Ready
    if [ "$pod_ready" != "True" ]; then
        echo "  ✗ ERROR: El pod '$pod' no está Ready (estado: $pod_ready)"
        echo "  Mostrando logs disponibles del pod:"
        pod_logs=$(kubectl logs "$pod" -n "$namespace" --tail=100 2>&1)
        if [ -n "$pod_logs" ]; then
            echo "$pod_logs" | sed 's/^/    /'
        else
            echo "    (No hay logs disponibles aún)"
        fi
        all_pods_healthy=false
        continue
    fi
    
    # Verificar estados de error comunes en los contenedores
    waiting_reason=$(kubectl get pod "$pod" -n "$namespace" -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}' 2>/dev/null)
    if [ -n "$waiting_reason" ]; then
        echo "  ✗ ERROR: El pod '$pod' está en estado de espera: $waiting_reason"
        echo "  Mostrando logs disponibles del pod:"
        pod_logs=$(kubectl logs "$pod" -n "$namespace" --tail=100 2>&1)
        if [ -n "$pod_logs" ]; then
            echo "$pod_logs" | sed 's/^/    /'
        else
            echo "    (No hay logs disponibles aún)"
        fi
        all_pods_healthy=false
        continue
    fi
    
    # Verificar estados de error específicos
    error_states=("CrashLoopBackOff" "ImagePullBackOff" "ErrImagePull" "CreateContainerConfigError" "InvalidImageName")
    for error_state in "${error_states[@]}"; do
        if [ "$waiting_reason" = "$error_state" ] || [ "$pod_status" = "$error_state" ]; then
            echo "  ✗ ERROR: El pod '$pod' está en estado de error: $error_state"
            all_pods_healthy=false
            continue 2
        fi
    done
    
    # Verificar si hay restarts recientes
    restart_count=$(kubectl get pod "$pod" -n "$namespace" -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>/dev/null)
    if [ -n "$restart_count" ] && [ "$restart_count" -gt 0 ]; then
        echo "  ⚠ ADVERTENCIA: El pod '$pod' ha reiniciado $restart_count vez(ces)"
    fi
    
    # Verificar logs: primero buscar errores, luego el mensaje de inicio exitoso
    echo "  Revisando logs del pod: $pod"
    
    max_attempts=3
    attempt=1
    nest_started=false
    found_error_in_logs=false
    
    while [ $attempt -le $max_attempts ]; do
        # Obtener los logs del pod
        pod_logs=$(kubectl logs "$pod" -n "$namespace" --tail=100 2>&1)
        
        if [ -z "$pod_logs" ]; then
            if [ $attempt -eq 1 ]; then
                echo "  ⚠ ADVERTENCIA: No se pudieron obtener logs del pod '$pod'"
            fi
        else
            # Primero verificar si hay errores en los logs
            error_patterns=("error" "exception" "fatal" "failed" "crash" "panic")
            
            for pattern in "${error_patterns[@]}"; do
                if echo "$pod_logs" | grep -iE "\b${pattern}\b" > /dev/null; then
                    echo "  ✗ ERROR: Se encontró el patrón '$pattern' en los logs del pod '$pod'"
                    echo "  Líneas con '$pattern':"
                    echo "$pod_logs" | grep -iE "\b${pattern}\b" | head -10 | sed 's/^/    /'
                    found_error_in_logs=true
                    all_pods_healthy=false
                    break
                fi
            done
            
            # Si se encontró un error, salir del loop
            if [ "$found_error_in_logs" = true ]; then
                break
            fi
            
            # Si no hay errores, buscar el mensaje de inicio exitoso
            if echo "$pod_logs" | grep -i "Nest application successfully started" > /dev/null; then
                echo "  ✓ Mensaje de inicio exitoso encontrado: 'Nest application successfully started'"
                nest_started=true
                break
            fi
        fi
        
        # Si no se encontró el mensaje y no es el último intento, esperar 10 segundos
        if [ $attempt -lt $max_attempts ]; then
            echo "  Esperando 10 segundos antes del siguiente intento ($attempt/$max_attempts)..."
            sleep 10
        fi
        
        attempt=$((attempt + 1))
    done
    
    # Si después de todos los intentos no se encontró el mensaje y no hubo errores
    if [ "$nest_started" = false ] && [ "$found_error_in_logs" = false ]; then
        echo "  ✗ ERROR: No se encontró el mensaje 'Nest application successfully started' después de $max_attempts intento(s)"
        all_pods_healthy=false
    fi
done

# Verificar el estado del rollout del deployment
echo "Verificando estado del rollout del deployment..."
rollout_status=$(kubectl rollout status deployment "$deployment_name" -n "$namespace" --timeout=10s 2>&1)
rollout_exit_code=$?

if [ $rollout_exit_code -ne 0 ]; then
    echo "  ✗ ERROR: El rollout del deployment '$deployment_name' no está completo"
    echo "  Detalles: $rollout_status"
    all_pods_healthy=false
else
    echo "  ✓ El rollout del deployment está completo"
fi

# Resultado final
if [ "$all_pods_healthy" = true ]; then
    echo "✓ Todos los pods están corriendo correctamente sin errores"
    exit 0
else
    echo "✗ ERROR: Se encontraron problemas con los pods"
    exit 1
fi
