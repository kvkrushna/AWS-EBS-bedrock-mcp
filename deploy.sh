#!/usr/bin/env bash
#
# Deployment driver for the Bedrock Agent → MCP Server → Oracle EBS stack.
# Builds the Lambda bundle, then runs Terraform against the chosen environment.
#
# Usage:
#   ./deploy.sh [--env <name>] [--action plan|apply|destroy|output|secret] [--skip-build] [--auto-approve]
#
# Examples:
#   ./deploy.sh                          # build + apply the dev env (prompts to approve)
#   ./deploy.sh --env dev --action plan  # preview changes only
#   ./deploy.sh --action secret          # store EBS ISG credentials in Secrets Manager
#   ./deploy.sh --action destroy         # tear the env down
#
set -euo pipefail

# --------------------------------------------------------------------------
# Resolve paths (script is repo root).
# --------------------------------------------------------------------------
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAMBDA_DIR="${ROOT_DIR}/lambdas"
INFRA_DIR="${ROOT_DIR}/infra"
CONFIG_DIR="${ROOT_DIR}/config"

# --------------------------------------------------------------------------
# Defaults + arg parsing.
# --------------------------------------------------------------------------
ENV="dev"
ACTION="apply"
SKIP_BUILD="false"
AUTO_APPROVE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)          ENV="$2"; shift 2 ;;
    --action)       ACTION="$2"; shift 2 ;;
    --skip-build)   SKIP_BUILD="true"; shift ;;
    --auto-approve) AUTO_APPROVE="-auto-approve"; shift ;;
    -h|--help)      grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

TFVARS="${CONFIG_DIR}/${ENV}.tfvars"

# --------------------------------------------------------------------------
# Helpers.
# --------------------------------------------------------------------------
log()  { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "Required tool not found on PATH: $1"
}

preflight() {
  log "Preflight checks"
  require_tool terraform
  require_tool node
  require_tool npm
  require_tool aws
  [[ -f "$TFVARS" ]] || die "Missing var file: $TFVARS (copy from an example and fill it in)"
  if grep -q "REPLACE_ME" "$TFVARS"; then
    die "$TFVARS still contains REPLACE_ME placeholders — fill them in first"
  fi
  echo "  env=${ENV}  action=${ACTION}  tfvars=${TFVARS}"
}

build_lambda() {
  if [[ "$SKIP_BUILD" == "true" ]]; then
    log "Skipping Lambda build (--skip-build)"
    return
  fi
  log "Building MCP server Lambda bundle"
  cd "$LAMBDA_DIR"
  if [[ -f package-lock.json ]]; then npm ci; else npm install; fi
  npm run build
  [[ -f "${LAMBDA_DIR}/dist/index.js" ]] || die "Build did not produce dist/index.js"
}

tf() {
  cd "$INFRA_DIR"
  terraform "$@"
}

# --------------------------------------------------------------------------
# Read AWS profile/region from the tfvars for aws-cli actions.
# --------------------------------------------------------------------------
# Extract a scalar value from the tfvars file (BSD/GNU-safe: no \s).
tfvar() { grep -E "^[[:space:]]*$1[[:space:]]*=" "$TFVARS" | head -1 | sed -E 's/.*=[[:space:]]*"?([^"#]+)"?.*/\1/' | xargs; }

put_secret() {
  local profile region secret_name
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  log "Populating EBS ISG credentials in Secrets Manager"
  secret_name="$(tf output -raw ebs_secret_name)"
  read -r -p "  EBS service-account username: " EBS_USER
  read -r -s -p "  EBS service-account password: " EBS_PASS; echo
  aws secretsmanager put-secret-value \
    --profile "$profile" --region "$region" \
    --secret-id "$secret_name" \
    --secret-string "$(printf '{"username":"%s","password":"%s"}' "$EBS_USER" "$EBS_PASS")" \
    >/dev/null
  echo "  Secret '${secret_name}' updated."
}

# --------------------------------------------------------------------------
# Main.
# --------------------------------------------------------------------------
preflight

case "$ACTION" in
  plan)
    build_lambda
    tf init -input=false
    tf plan -var-file="$TFVARS"
    ;;
  apply)
    build_lambda
    tf init -input=false
    tf apply -var-file="$TFVARS" $AUTO_APPROVE
    log "Outputs"
    tf output
    cat <<EOF

Next steps:
  1. ./deploy.sh --env ${ENV} --action secret     # store EBS credentials
  2. Give 'nat_allowlist_ip' (above) to the EBS/ISG firewall team to allow-list.
  3. Register 'mcp_endpoint' as an MCP target in Bedrock AgentCore Gateway.
EOF
    ;;
  destroy)
    tf init -input=false
    tf destroy -var-file="$TFVARS" $AUTO_APPROVE
    ;;
  output)
    tf output
    ;;
  secret)
    put_secret
    ;;
  *)
    die "Unknown action: ${ACTION} (use plan|apply|destroy|output|secret)"
    ;;
esac

log "Done."