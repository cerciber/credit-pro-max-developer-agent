BRANCH_NAME=$1

declare -A FILE_EXCEPTIONS=(
    ["gateway"]="src/common/middleware/recaptcha/validate-token.middleware.ts"
)

no-exception() {
    local ms_name="$1"
    local changed_files="$2"
    local exception="${FILE_EXCEPTIONS[$ms_name]}"
    if [ -z "$exception" ]; then
        return 0
    fi
    if echo "$changed_files" | grep -q "$exception" && [ $(echo "$changed_files" | wc -l) -eq 1 ]; then
        return 1
    fi
    return 0
}

declare -A found_ms

for repo_dir in bcs-loans-*/; do
    repo_name="${repo_dir%/}"
    ms_name="${repo_name#bcs-loans-}"
    cd "$repo_dir" || continue
    
    # Verificar si hay cambios locales
    unstaged_files=$(git diff --name-only 2>/dev/null)
    staged_files=$(git diff --cached --name-only 2>/dev/null)
    untracked_files=$(git ls-files --others --exclude-standard 2>/dev/null)
    all_changed=$(echo -e "$unstaged_files\n$staged_files\n$untracked_files" | grep -v '^$' | sort -u)
    if [ -n "$all_changed" ]; then
        if no-exception "$ms_name" "$all_changed"; then
            found_ms["$ms_name"]=1
        fi
    fi
    
    # Verificar si existe rama remota con el nombre de la rama (usando referencias locales)
    if [ -n "$BRANCH_NAME" ]; then
        if git rev-parse --verify "origin/$BRANCH_NAME" >/dev/null 2>&1; then
            found_ms["$ms_name"]=1
        fi
    fi
    
    cd - > /dev/null || exit 1
done

# Mostrar todos los microservicios encontrados
for ms in "${!found_ms[@]}"; do
    echo "$ms"
done | sort

