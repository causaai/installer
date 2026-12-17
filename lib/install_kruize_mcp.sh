#!/usr/bin/env bash

################################################################################
# Kruize MCP Server — Installation Functions
#
# Deploys the Kruize MCP Server from manifests/kruize_mcp/deployment.yaml.
################################################################################

# Source guard
if [[ -n "${INSTALL_KRUIZE_MCP_LIB_LOADED:-}" ]]; then return 0; fi
readonly INSTALL_KRUIZE_MCP_LIB_LOADED=1

# Seconds to wait for Kruize MCP Server Deployment to become Available
KRUIZE_MCP_DEPLOY_TIMEOUT="${KRUIZE_MCP_DEPLOY_TIMEOUT:-300}"

# ---------------------------------------------------------------------------
# Global variable defaults — safe to source standalone or from other entrypoints
# ---------------------------------------------------------------------------
SCRIPT_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
INSTALL_NAMESPACE="${INSTALL_NAMESPACE:-causa-rca}"
KUBE_CLI="${KUBE_CLI:-kubectl}"
DRY_RUN="${DRY_RUN:-false}"
KRUIZE_MCP_IMAGE="${KRUIZE_MCP_IMAGE:-}"
export SCRIPT_DIR INSTALL_NAMESPACE KUBE_CLI DRY_RUN KRUIZE_MCP_IMAGE

# _kruize_mcp_manifest — returns the manifest path
_kruize_mcp_manifest() {
    echo "${SCRIPT_DIR}/manifests/kruize_mcp/deployment.yaml"
}

################################################################################
# install_kruize_mcp
################################################################################
install_kruize_mcp() {
    log_section_silent "Installing Kruize MCP Server"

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

    local manifest; manifest=$(_kruize_mcp_manifest)
    local img="${KRUIZE_MCP_IMAGE:-quay.io/runtimesintelligence/kruize-mcp-server:0.0.1}"

    write_to_log_file "INFO" "Using image: ${img}"
    write_to_log_file "INFO" "Manifest:    ${manifest}"

    if ! apply_manifest "${manifest}" "${INSTALL_NAMESPACE}" \
        "image: .*kruize-mcp-server.*" "${img}"; then
        log_error "Failed to apply Kruize MCP Server manifest"
        return 1
    fi

    wait_for_deployment "kruize-mcp-server" "${INSTALL_NAMESPACE}" "${KRUIZE_MCP_DEPLOY_TIMEOUT}" || return 1

    write_to_log_file "SUCCESS" "Kruize MCP Server installed"
    return 0
}

################################################################################
# uninstall_kruize_mcp
################################################################################
uninstall_kruize_mcp() {
    log_section_silent "Uninstalling Kruize MCP Server"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping delete"
        return 0
    fi

    local manifest; manifest=$(_kruize_mcp_manifest)
    delete_manifest "${manifest}" "${INSTALL_NAMESPACE}"

    write_to_log_file "SUCCESS" "Kruize MCP Server uninstalled"
    return 0
}

################################################################################
# kruize_mcp_health — post-install health check used by registry_check_health
################################################################################
kruize_mcp_health() {
    check_deployment_healthy "kruize-mcp-server"
}

export -f install_kruize_mcp
export -f uninstall_kruize_mcp
export -f kruize_mcp_health
