#!/usr/bin/env bash
set -u

warn() {
  echo "::warning title=Auditoria OpenObserve::No se envio la notificacion; verifique los secrets y que OPENOBSERVE_URL use HTTPS. La auditoria no bloquea el pipeline."
  echo "- Auditoria OpenObserve no enviada; verifique los secrets y HTTPS. La auditoria no bloquea el pipeline." >> "$GITHUB_STEP_SUMMARY" || true
  return 0
}

if [[ -z "${OPENOBSERVE_URL:-}" || -z "${OPENOBSERVE_ORG:-}" || -z "${OPENOBSERVE_STREAM:-}" || -z "${OPENOBSERVE_AUTH_TOKEN:-}" ]]; then
  warn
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
  warn
  exit 0
}

if ! curl --fail --silent --proto '=https' --max-time 15 \
  --output /dev/null \
  -X POST "${OPENOBSERVE_URL%/}/api/${OPENOBSERVE_ORG}/${OPENOBSERVE_STREAM}/_json" \
  -H "Content-Type: application/json" \
  -H "Authorization: ${OPENOBSERVE_AUTH_TOKEN}" \
  -d "$payload" 2>/dev/null; then
  warn
fi
