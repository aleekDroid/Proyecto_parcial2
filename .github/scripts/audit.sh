#!/usr/bin/env bash
set -u

warn() {
  echo "::warning title=Auditoria OpenObserve::$1 La auditoria no bloquea el pipeline."
  echo "- Auditoria OpenObserve no enviada: $1" >> "${GITHUB_STEP_SUMMARY:-/dev/null}" || true
}

if [[ -z "${EC2_HOST:-}" || -z "${EC2_USER:-}" || -z "${EC2_SSH_KEY:-}" ||
      -z "${EC2_SSH_HOST_KEY:-}" || -z "${OPENOBSERVE_ORG:-}" ||
      -z "${OPENOBSERVE_STREAM:-}" || -z "${OPENOBSERVE_AUTH_TOKEN:-}" ]]; then
  warn "Faltan secrets de EC2 o OpenObserve."
  exit 0
fi

if [[ ! "$EC2_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ||
      ! "$EC2_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ||
      ! "$EC2_SSH_HOST_KEY" =~ ^ssh-ed25519[[:space:]][A-Za-z0-9+/=]+([[:space:]].*)?$ ||
      ! "$OPENOBSERVE_ORG" =~ ^[a-zA-Z0-9_-]+$ ||
      ! "$OPENOBSERVE_STREAM" =~ ^[a-zA-Z0-9_-]+$ ||
      ! "$OPENOBSERVE_AUTH_TOKEN" =~ ^Basic\ [A-Za-z0-9+/]+=*$ ]]; then
  warn "El formato de un secret de EC2 o OpenObserve es invalido."
  exit 0
fi

payload=$(jq -n \
  --arg event "$1" --arg status "$2" --arg component "$3" --arg error_type "$4" \
  --arg message "$5" --arg sha "$GITHUB_SHA" --arg branch "$GITHUB_REF_NAME" \
  --arg author "$GITHUB_ACTOR" --arg timestamp "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg image "${AUDIT_IMAGE:-}" \
  '[{event: $event, status: $status, failed_component: $component, commit_sha: $sha,
     branch: $branch, author: $author, message: $message, timestamp: $timestamp}
    + (if $error_type == "" then {} else {error_type: $error_type} end)
    + (if $image == "" then {} else {image: $image} end)]') || {
  warn "No se pudo preparar el registro JSON."
  exit 0
}

workdir=$(mktemp -d "${RUNNER_TEMP:-/tmp}/openobserve-audit.XXXXXXXX") || {
  warn "No se pudo crear el directorio temporal para SSH."
  exit 0
}
control="$workdir/ssh.sock"
cleanup() {
  if [[ -S "$control" ]]; then
    ssh -S "$control" -O exit "$EC2_USER@$EC2_HOST" >/dev/null 2>&1 || true
  fi
  rm -f -- "$control" "$workdir/key" "$workdir/known_hosts"
  rmdir -- "$workdir" 2>/dev/null || true
}
trap cleanup EXIT

umask 077
printf '%s\n' "$EC2_SSH_KEY" > "$workdir/key"
printf '%s %s\n' "$EC2_HOST" "$EC2_SSH_HOST_KEY" > "$workdir/known_hosts"

if ! ssh -M -S "$control" -f -N \
  -i "$workdir/key" \
  -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes \
  -o ConnectTimeout=10 -o StrictHostKeyChecking=yes \
  -o "UserKnownHostsFile=$workdir/known_hosts" \
  -L 127.0.0.1:15080:127.0.0.1:5080 "$EC2_USER@$EC2_HOST"; then
  warn "No se pudo abrir el tunel SSH; compruebe el acceso y la clave publica del servidor."
  exit 0
fi

response=$(printf 'header = "Authorization: %s"\n' "$OPENOBSERVE_AUTH_TOKEN" | \
  curl --config - --noproxy '*' --fail --silent --show-error --max-time 15 \
    -H "Content-Type: application/json" \
    --data-binary "$payload" \
    "http://127.0.0.1:15080/api/$OPENOBSERVE_ORG/$OPENOBSERVE_STREAM/_json") || {
  warn "La solicitud a OpenObserve por el tunel SSH fallo."
  exit 0
}

if ! printf '%s' "$response" | jq -e \
  '.code == 200 and (.status | type == "array" and length > 0) and all(.status[]; .failed == 0 and .successful > 0)' \
  >/dev/null; then
  warn "OpenObserve no confirmo la ingestion del registro."
  exit 0
fi

echo "Auditoria enviada a OpenObserve mediante SSH."
