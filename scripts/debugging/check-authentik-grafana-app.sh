#!/bin/bash
set -eu
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
KUBECTL="${KUBECTL:-kubectl}"
if ! $KUBECTL cluster-info >/dev/null 2>&1; then
  KUBECTL="sudo /usr/local/bin/k3s kubectl"
fi

$KUBECTL exec -n authentik deploy/authentik-worker -- ak shell -c "
from authentik.core.models import Application
from authentik.providers.oauth2.models import OAuth2Provider
p = OAuth2Provider.objects.get(name='grafana')
print('provider_id', p.pk)
try:
    print('application', p.application.name, p.application.slug)
except Exception as exc:
    print('no_application', exc)
print('apps', list(Application.objects.filter(name='grafana').values_list('pk', 'slug')))
" 2>&1 | tail -10
