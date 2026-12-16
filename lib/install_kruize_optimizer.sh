#!/usr/bin/env bash

################################################################################
# Kruize Optimizer — Installation Functions
#
# Deploys the Kruize Optimizer from manifests/kruize_optimizer/deployment.yaml.
################################################################################

# Source guard
if [[ -n "${INSTALL_KRUIZE_OPTIMIZER_LIB_LOADED:-}" ]]; then return 0; fi
readonly INSTALL_KRUIZE_OPTIMIZER_LIB_LOADED=1

# Seconds to wait for Kruize Optimizer Deployment to become Available
KRUIZE_OPTIMIZER_DEPLOY_TIMEOUT="${KRUIZE_OPTIMIZER_DEPLOY_TIMEOUT:-300}"

# ---------------------------------------------------------------------------
# Global variable defaults — safe to source standalone or from other entrypoints
# ---------------------------------------------------------------------------
SCRIPT_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
INSTALL_NAMESPACE="${INSTALL_NAMESPACE:-causa-rca}"
KUBE_CLI="${KUBE_CLI:-kubectl}"
DRY_RUN="${DRY_RUN:-false}"
KRUIZE_OPTIMIZER_IMAGE="${KRUIZE_OPTIMIZER_IMAGE:-}"
export SCRIPT_DIR INSTALL_NAMESPACE KUBE_CLI DRY_RUN KRUIZE_OPTIMIZER_IMAGE

# _kruize_optimizer_manifest — returns the manifest path
_kruize_optimizer_manifest() {
    echo "${SCRIPT_DIR}/manifests/kruize_optimizer/deployment.yaml"
}

################################################################################
# install_kruize_optimizer
################################################################################
install_kruize_optimizer() {
    log_section_silent "Installing Kruize Optimizer"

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

    local manifest; manifest=$(_kruize_optimizer_manifest)
    local img="${KRUIZE_OPTIMIZER_IMAGE:-quay.io/runtimesintelligence/kruize-optimizer:0.0.2-rc1}"

    write_to_log_file "INFO" "Using image: ${img}"
    write_to_log_file "INFO" "Manifest:    ${manifest}"

    if ! apply_manifest "${manifest}" "${INSTALL_NAMESPACE}" \
        "image: .*kruize-optimizer.*" "${img}"; then
        log_error "Failed to apply Kruize Optimizer manifest"
        return 1
    fi

    wait_for_deployment "kruize-optimizer" "${INSTALL_NAMESPACE}" "${KRUIZE_OPTIMIZER_DEPLOY_TIMEOUT}" || return 1

    write_to_log_file "SUCCESS" "Kruize Optimizer installed"
    return 0
}

################################################################################
# uninstall_kruize_optimizer
################################################################################
uninstall_kruize_optimizer() {
    log_section_silent "Uninstalling Kruize Optimizer"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping delete"
        return 0
    fi

    local manifest; manifest=$(_kruize_optimizer_manifest)
    delete_manifest "${manifest}" "${INSTALL_NAMESPACE}"

    write_to_log_file "SUCCESS" "Kruize Optimizer uninstalled"
    return 0
}

################################################################################
# kruize_optimizer_health — post-install health check used by registry_check_health
################################################################################
kruize_optimizer_health() {
    check_deployment_healthy "kruize-optimizer"
}

export -f install_kruize_optimizer
export -f uninstall_kruize_optimizer
export -f kruize_optimizer_health
