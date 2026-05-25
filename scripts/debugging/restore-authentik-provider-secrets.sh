#!/bin/bash
# Restore Authentik provider secrets after a bad patch (DOMAIN must match flux-substitutions).
set -eu
DOMAIN="${DOMAIN:-tail1345c.ts.net}"
KUBECTL="sudo /usr/local/bin/k3s kubectl"
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

for pair in gitea-provider:gitea-provider.yaml nextcloud-provider:nextcloud-provider.yaml; do
  secret=${pair%%:*}
  file=${pair##*:}
  cat > "$TMPDIR/$file" <<EOF
# yaml-language-server: \$schema=https://goauthentik.io/blueprints/schema.json
version: 1
metadata:
  name: PLACEHOLDER
entries: []
EOF
done

# gitea
cat > "$TMPDIR/gitea-provider.yaml" <<'YAML'
# yaml-language-server: $schema=https://goauthentik.io/blueprints/schema.json
version: 1
metadata:
  name: Gitea OAuth Provider
entries:
  - model: authentik_providers_oauth2.oauth2provider
    state: present
    identifiers:
      name: gitea
    attrs:
      name: gitea
      client_id: "u4QfKMnaRrcfipiNKOnrihhhA5U9Ik8shlhTviL6"
      client_secret: "UuWVUFWxY2Z9CA2F9BLNSnw4zpY46V84MTXMSGe6Tslx8h2y8rWefZIspMsvVQ97zKH0UnJlVepU2RmGdhiMjzMeY1i9AuKZzMrAIAKqBFGYqnT1nxUuT1GANDWds1RP"
      authorization_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
      invalidation_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
      redirect_uris:
        - url: https://gitea.DOMAIN_PLACEHOLDER/user/oauth2/authentik/callback
          matching_mode: strict
      signing_key: !Find [authentik_crypto.certificatekeypair, [name, default]]
      access_token_validity: hours=1
      refresh_token_validity: days=1
      include_in_api: true
      token_validity: hours=1
      include_claims_in_id_token: true
      sub_mode: hashed_user_id
      property_mappings:
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'email'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'profile'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'openid'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik gitea OAuth Mapping: OpenID 'gitea'"]]
YAML
sed -i "s/DOMAIN_PLACEHOLDER/${DOMAIN}/g" "$TMPDIR/gitea-provider.yaml"

cat > "$TMPDIR/nextcloud-provider.yaml" <<'YAML'
# yaml-language-server: $schema=https://goauthentik.io/blueprints/schema.json
version: 1
metadata:
  name: Nextcloud OAuth Provider
entries:
  - model: authentik_providers_oauth2.oauth2provider
    state: present
    identifiers:
      name: nextcloud
    attrs:
      name: nextcloud
      client_id: "nextcloud-6f9a3b1b2d"
      client_secret: "UuWVUFWxY2Z9CA2F9BLNSnw4zpY46V84MTXMSGe6Tslx8h2y8rWefZIspMsvVQ97zKH0UnJlVepU2RmGdhiMjzMeY1i9AuKZzMrAIAKqBFGYqnT1nxUuT1GANDWds1RP"
      authorization_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
      invalidation_flow: !Find [authentik_flows.flow, [slug, default-provider-authorization-implicit-consent]]
      redirect_uris:
        - url: https://nextcloud.DOMAIN_PLACEHOLDER/user/oauth2/authentik/callback
          matching_mode: strict
      signing_key: !Find [authentik_crypto.certificatekeypair, [name, default]]
      access_token_validity: hours=1
      refresh_token_validity: days=1
      include_in_api: true
      token_validity: hours=1
      include_claims_in_id_token: true
      sub_mode: hashed_user_id
      property_mappings:
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'email'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'profile'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "authentik default OAuth Mapping: OpenID 'openid'"]]
        - !Find [authentik_providers_oauth2.scopemapping, [name, "Nextcloud Profile"]]
YAML
sed -i "s/DOMAIN_PLACEHOLDER/${DOMAIN}/g" "$TMPDIR/nextcloud-provider.yaml"

$KUBECTL create secret generic gitea-provider -n authentik \
  --from-file=gitea-provider.yaml="$TMPDIR/gitea-provider.yaml" \
  --dry-run=client -o yaml | $KUBECTL apply -f -
$KUBECTL create secret generic nextcloud-provider -n authentik \
  --from-file=nextcloud-provider.yaml="$TMPDIR/nextcloud-provider.yaml" \
  --dry-run=client -o yaml | $KUBECTL apply -f -
$KUBECTL rollout restart -n authentik deploy/authentik-worker
echo "Restored gitea-provider and nextcloud-provider secrets."
