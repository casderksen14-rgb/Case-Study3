#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
k=(sudo k3s kubectl)
ns=guacamole-sso
read -r client_id client_secret issuer
issuer=${issuer%$'\r'}
[[ $client_id =~ ^[[:alnum:]]+$ && $client_secret =~ ^[[:alnum:]+/_=-]+$ &&
    $issuer =~ ^https://cognito-idp\.eu-central-1\.amazonaws\.com/eu-central-1_[[:alnum:]]+$ ]]

"${k[@]}" create namespace "$ns" --dry-run=client -o yaml | "${k[@]}" apply -f -
if ! "${k[@]}" -n "$ns" get secret postgres-config >/dev/null 2>&1; then
    printf 'password=%s\n' "$(openssl rand -hex 32)" |
        "${k[@]}" -n "$ns" create secret generic postgres-config --from-env-file=/dev/stdin
fi

if ! "${k[@]}" -n "$ns" get secret oauth2-config >/dev/null 2>&1; then
    cookie=$(openssl rand -base64 32 | tr '+/' '-_')
    printf 'OAUTH2_PROXY_CLIENT_ID=%s\nOAUTH2_PROXY_CLIENT_SECRET=%s\nOAUTH2_PROXY_OIDC_ISSUER_URL=%s\nOAUTH2_PROXY_COOKIE_SECRET=%s\n' \
        "$client_id" "$client_secret" "$issuer" "$cookie" |
        "${k[@]}" -n "$ns" create secret generic oauth2-config --from-env-file=/dev/stdin
fi

"${k[@]}" apply -f deployment.yaml
"${k[@]}" -n "$ns" rollout status deployment/guacamole --timeout=300s
