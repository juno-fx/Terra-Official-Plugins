#!/bin/bash

set -e

ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-$(cat /var/run/secrets/kubernetes.io/serviceaccount/namespace)}"

# handle our ArgoCD sign in settings
if [[ "${REQUIRE_SIGN_IN:-true}" == "false" ]]; then
    DISABLE_AUTH="true"
    ANONYMOUS_ENABLED="true"
    DEFAULT_POLICY="role:admin"
else
    DISABLE_AUTH="false"
    ANONYMOUS_ENABLED="false"
    DEFAULT_POLICY=""  # ArgoCD's own default: no access without a role
fi

# Check if PREFIX is set and not empty
if [[ -z "${PREFIX:-}" ]]; then
    echo "ERROR: PREFIX environment variable must be set and not empty"
    exit 1
fi

patch_configmap() {
    local cm_name="$1"
    local key="$2"
    local value="$3"
    
    echo "Patching ConfigMap ${cm_name} with ${key}=${value}"
    
    kubectl patch configmap "${cm_name}" -n "${ARGOCD_NAMESPACE}" \
        --type merge \
        -p "{\"data\":{\"${key}\":\"${value}\"}}"
}

echo "Configuring ArgoCD ConfigMaps..."

echo "Updating argocd-cm..."
patch_configmap "argocd-cm" "admin.enabled" "true"
patch_configmap "argocd-cm" "users.anonymous.enabled" "${ANONYMOUS_ENABLED}"  # allows access without signing in to ArgoCD

echo "Updating argocd-cmd-params-cm..."
patch_configmap "argocd-cmd-params-cm" "server.rootpath" "${PREFIX}"
patch_configmap "argocd-cmd-params-cm" "server.disable.auth" "${DISABLE_AUTH}"  # turns ArgoCD authentication off or on
patch_configmap "argocd-cmd-params-cm" "server.x.frame.options" "allow-from *"

echo "Updating argocd-rbac-cm..."
patch_configmap "argocd-rbac-cm" "policy.default" "${DEFAULT_POLICY}"  # privileges for users without a specific ArgoCD role

echo "ArgoCD ConfigMaps configuration completed successfully!"

kubectl rollout restart deployment argocd-server -n "${ARGOCD_NAMESPACE}"
