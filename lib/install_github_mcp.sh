#!/usr/bin/env bash

################################################################################
# GitHub MCP Server — Installation Functions
#
# Deploys the official github/github-mcp-server (HTTP mode) from
# manifests/github_mcp/deployment.yaml.
#
# The server stores no GitHub token. Each caller sends its own token in the
# Authorization header, so the installer creates no Secret for it.
################################################################################

# Source guard
if [[ -n "${INSTALL_GITHUB_MCP_LIB_LOADED:-}" ]]; then return 0; fi
readonly INSTALL_GITHUB_MCP_LIB_LOADED=1

# Seconds to wait for an MCP server Deployment to become Available
MCP_DEPLOY_TIMEOUT="${MCP_DEPLOY_TIMEOUT:-300}"

# ---------------------------------------------------------------------------
# Global variable defaults — safe to source standalone or from other entrypoints
# ---------------------------------------------------------------------------
SCRIPT_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
INSTALL_NAMESPACE="${INSTALL_NAMESPACE:-causa-rca}"
KUBE_CLI="${KUBE_CLI:-kubectl}"
DRY_RUN="${DRY_RUN:-false}"
GITHUB_MCP_SERVER_IMAGE="${GITHUB_MCP_SERVER_IMAGE:-}"
export SCRIPT_DIR INSTALL_NAMESPACE KUBE_CLI DRY_RUN GITHUB_MCP_SERVER_IMAGE

_github_mcp_image_unset() {
    [[ -z "${GITHUB_MCP_SERVER_IMAGE:-}" ]]
}

# _github_mcp_manifest — returns the manifest path
_github_mcp_manifest() {
    echo "${SCRIPT_DIR}/manifests/github_mcp/deployment.yaml"
}

# _github_mcp_route_manifest — returns the OpenShift Route manifest path
_github_mcp_route_manifest() {
    echo "${SCRIPT_DIR}/manifests/openshift/github-mcp-route.yaml"
}

################################################################################
# install_github_mcp
################################################################################
install_github_mcp() {
    log_section_silent "Installing GitHub MCP Server"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping apply"
        return 0
    fi

    if _github_mcp_image_unset; then
        log_warn "GitHub MCP Server: image not set — skipping (set GITHUB_MCP_SERVER_IMAGE in lib/images.env to enable)"
        return 2   # nothing deployed: module runner must not report it as installed
    fi

    if ! create_namespace; then return 1; fi

    local manifest; manifest=$(_github_mcp_manifest)
    local img="${GITHUB_MCP_SERVER_IMAGE}"

    write_to_log_file "INFO" "Using image: ${img}"
    write_to_log_file "INFO" "Manifest:    ${manifest}"

    if ! apply_manifest "${manifest}" "${INSTALL_NAMESPACE}" \
        "image: .*github-mcp-server.*" "${img}"; then
        log_error "Failed to apply GitHub MCP Server manifest"
        return 1
    fi

    wait_for_deployment "github-mcp-server" "${INSTALL_NAMESPACE}" "${MCP_DEPLOY_TIMEOUT}" || return 1

    # On OpenShift, also apply the Route so the MCP server is externally reachable.
    if _is_openshift_target; then
        if ! apply_manifest "$(_github_mcp_route_manifest)" "${INSTALL_NAMESPACE}"; then
            log_error "Failed to apply GitHub MCP Server Route — rolling back deployment"
            delete_manifest "${manifest}" "${INSTALL_NAMESPACE}"
            return 1
        fi
        write_to_log_file "INFO" "OpenShift Route applied — access via https://<cluster-ingress>/mcp"
    else
        write_to_log_file "INFO" "In-cluster URL: http://github-mcp-server.${INSTALL_NAMESPACE}.svc:8082/mcp"
    fi

    write_to_log_file "SUCCESS" "GitHub MCP Server installed"
    return 0
}

################################################################################
# uninstall_github_mcp
################################################################################
uninstall_github_mcp() {
    log_section_silent "Uninstalling GitHub MCP Server"

    if [[ "${DRY_RUN}" == "true" ]]; then
        write_to_log_file "INFO" "Dry run — skipping delete"
        return 0
    fi

    # Always attempt deletion; delete_manifest uses --ignore-not-found=true so
    # this is safe even when the component was never deployed.
    delete_manifest "$(_github_mcp_manifest)" "${INSTALL_NAMESPACE}"

    if _is_openshift_target; then
        delete_manifest "$(_github_mcp_route_manifest)" "${INSTALL_NAMESPACE}"
    fi

    write_to_log_file "SUCCESS" "GitHub MCP Server uninstalled"
    return 0
}

################################################################################
# github_mcp_health — post-install health check used by registry_check_health
################################################################################
github_mcp_health() {
    check_deployment_healthy "github-mcp-server"
}

export -f install_github_mcp
export -f uninstall_github_mcp
export -f github_mcp_health
