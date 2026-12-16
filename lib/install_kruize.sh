#!/usr/bin/env bash

################################################################################
# Kruize — Installation Functions
#
# Deploys Kruize (Autotune, Kruize DB, and Kruize UI) from manifests/kruize/kruize.yaml.
################################################################################

# Source guard
if [[ -n "${INSTALL_KRUIZE_LIB_LOADED:-}" ]]; then return 0; fi
readonly INSTALL_KRUIZE_LIB_LOADED=1

# Seconds to wait for Kruize Deployments to become Available
KRUIZE_DEPLOY_TIMEOUT="${KRUIZE_DEPLOY_TIMEOUT:-300}"

# ---------------------------------------------------------------------------
# Global variable defaults — safe to source standalone or from other entrypoints
# ---------------------------------------------------------------------------
SCRIPT_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
INSTALL_NAMESPACE="${INSTALL_NAMESPACE:-causa-rca}"
KUBE_CLI="${KUBE_CLI:-kubectl}"
DRY_RUN="${DRY_RUN:-false}"
KRUIZE_AUTOTUNE_IMAGE="${KRUIZE_AUTOTUNE_IMAGE:-}"
KRUIZE_DB_IMAGE="${KRUIZE_DB_IMAGE:-}"
export SCRIPT_DIR INSTALL_NAMESPACE KUBE_CLI DRY_RUN KRUIZE_AUTOTUNE_IMAGE KRUIZE_DB_IMAGE

# _kruize_manifest — returns the manifest path
_kruize_manifest() {
    echo "${SCRIPT_DIR}/manifests/kruize/kruize.yaml"
}

################################################################################
# install_kruize
################################################################################
install_kruize() {
    log_section_silent "Installing Kruize"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping apply"
        return 0
    fi

    if [[ "${INSTALL_KRUIZE:-false}" != "true" ]]; then
        write_to_log_file "INFO" "Kruize installation not enabled (pass --kruize to enable) — skipping"
        return 2   # skipped on purpose
    fi

    if [[ "${INSTALL_TARGET:-kind}" != "kind" ]]; then
        log_warn "Kruize components currently support only 'kind' target — skipping"
        return 2
    fi

    if ! create_namespace; then return 1; fi

    local manifest; manifest=$(_kruize_manifest)
    local autotune_img="${KRUIZE_AUTOTUNE_IMAGE:-quay.io/runtimesintelligence/autotune_operator:0.12-rc1}"
    local db_img="${KRUIZE_DB_IMAGE:-quay.io/kruizehub/postgres:15.2}"

    write_to_log_file "INFO" "Using Kruize images: autotune=${autotune_img} db=${db_img}"
    write_to_log_file "INFO" "Manifest: ${manifest}"

    local tmp
    if ! tmp=$(make_temp kruize-manifest); then
        log_error "Failed to create temporary file for Kruize manifest"
        return 1
    fi

    sed -e "s/PLACEHOLDER_NAMESPACE/${INSTALL_NAMESPACE}/g" \
        -e "s/PLACEHOLDER_CLUSTER_TYPE/${INSTALL_TARGET:-kind}/g" \
        -e "s|quay.io/runtimesintelligence/autotune_operator:0.12-rc1|${autotune_img}|g" \
        -e "s|quay.io/kruizehub/postgres:15.2|${db_img}|g" \
        "${manifest}" > "${tmp}"

    if ! ${KUBE_CLI} apply -f "${tmp}" >>"${LOG_FILE}" 2>&1; then
        rm -f "${tmp}"
        log_error "Failed to apply Kruize manifests"
        return 1
    fi
    rm -f "${tmp}"

    if ! wait_for_deployment "kruize-db-deployment" "${INSTALL_NAMESPACE}" "${KRUIZE_DEPLOY_TIMEOUT}"; then
        log_error "Kruize database deployment failed to become ready"
        uninstall_kruize || true
        return 1
    fi

    if ! wait_for_deployment "kruize" "${INSTALL_NAMESPACE}" "${KRUIZE_DEPLOY_TIMEOUT}"; then
        log_error "Kruize deployment failed to become ready"
        uninstall_kruize || true
        return 1
    fi

    write_to_log_file "SUCCESS" "Kruize installed"
    return 0
}

################################################################################
# uninstall_kruize
################################################################################
uninstall_kruize() {
    log_section_silent "Uninstalling Kruize"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping delete"
        return 0
    fi

    local manifest; manifest=$(_kruize_manifest)
    delete_manifest "${manifest}" "${INSTALL_NAMESPACE}"

    # Cluster-scoped resources
    ${KUBE_CLI} delete clusterrolebinding "kruize-recommendation-updater-crb-${INSTALL_NAMESPACE}" "kruize-edit-ko-binding-${INSTALL_NAMESPACE}" --ignore-not-found=true >>"${LOG_FILE}" 2>&1 || true
    ${KUBE_CLI} delete clusterrole "kruize-recommendation-updater-${INSTALL_NAMESPACE}" "kruize-edit-ko-${INSTALL_NAMESPACE}" --ignore-not-found=true >>"${LOG_FILE}" 2>&1 || true

    write_to_log_file "SUCCESS" "Kruize uninstalled"
    return 0
}

################################################################################
# kruize_health — post-install health check used by registry_check_health
################################################################################
kruize_health() {
    check_deployment_healthy "kruize"
}

export -f install_kruize
export -f uninstall_kruize
export -f kruize_health
