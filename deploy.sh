#!/usr/bin/env bash
#
# Deployment driver for AgentCore (Harness + Gateway MCP) → Oracle EBS stack.
# Builds the Lambda bundle, runs Terraform, wires Gateway + Harness.
#
# Usage:
#   ./deploy.sh [--env <name>] [--action <action>] [--skip-build] [--auto-approve] [--dry-run]
#
# --dry-run prints the bedrock-agentcore-control commands instead of running them.
#
# Actions:
#   apply    build Lambda + terraform apply            (default)
#   plan     build Lambda + terraform plan
#   secret   store EBS ISG credentials in Secrets Manager
#   gateway  (re)create the AgentCore MCP Gateway + Lambda tool target (also run by apply)
#   harness  create/update the AgentCore Harness (deploy.sh / agentcore_ops.py)
#   verify   test-invoke a tool Lambda through a simulated Gateway call (checks EBS path)
#   invoke       end-to-end invoke via AgentCore Harness
#   delete-classic-agent  remove the old Bedrock Agents Classic agent from AWS
#   output   print terraform outputs
#   destroy  tear the env down
#
# Typical first run:
#   ./deploy.sh --action apply && ./deploy.sh --action secret \
#     && ./deploy.sh --action verify && ./deploy.sh --action invoke
#
set -eu
(set -o pipefail 2>/dev/null) && set -o pipefail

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
DRY_RUN="false"

MIN_AWS_CLI="2.19.0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)          ENV="$2"; shift 2 ;;
    --action)       ACTION="$2"; shift 2 ;;
    --skip-build)   SKIP_BUILD="true"; shift ;;
    --auto-approve) AUTO_APPROVE="-auto-approve"; shift ;;
    --dry-run)      DRY_RUN="true"; shift ;;
    -h|--help)      grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

TFVARS="${CONFIG_DIR}/${ENV}.tfvars"
GATEWAY_TOOLS_FILE="${CONFIG_DIR}/gateway-tools.json"
GATEWAY_NAME="ebs-mcp-gateway-${ENV}"
TARGET_NAME="EbsTools"
GATEWAY_AUTH_TYPE="AWS_IAM"

CLASSIC_AGENT_NAME="ebs-mcp-agent-${ENV}"
HARNESS_NAME="ebs_mcp_harness_${ENV}"
HARNESS_MODEL_ID="${HARNESS_MODEL_ID:-apac.anthropic.claude-3-haiku-20240307-v1:0}"
HARNESS_PROMPT_FILE="${ROOT_DIR}/config/harness-prompt.txt"

# --------------------------------------------------------------------------
# Helpers.
# --------------------------------------------------------------------------
log()  { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "Required tool not found on PATH: $1"
}

check_aws_cli_version() {
  local ver
  ver="$(aws --version 2>&1 | sed -E 's|.*aws-cli/([0-9.]+).*|\1|')"
  local lowest
  lowest="$(printf '%s\n%s\n' "$MIN_AWS_CLI" "$ver" | sort -V | head -1)"
  if [[ "$ver" != "$MIN_AWS_CLI" && "$lowest" != "$MIN_AWS_CLI" ]]; then
    log "WARNING: aws-cli ${ver} < ${MIN_AWS_CLI}; gateway/harness actions may fail."
    printf '  Upgrade the AWS CLI or use boto3 via scripts/agentcore_ops.py.\n'
  fi
}

preflight() {
  log "Preflight checks"
  require_tool terraform
  require_tool node
  require_tool npm
  require_tool aws
  require_tool python
  [[ -f "$TFVARS" ]] || die "Missing var file: $TFVARS (copy from an example and fill it in)"
  if grep -q "REPLACE_ME" "$TFVARS"; then
    die "$TFVARS still contains REPLACE_ME placeholders — fill them in first"
  fi
  echo "  env=${ENV}  action=${ACTION}  tfvars=${TFVARS}  dry_run=${DRY_RUN}"
  check_aws_cli_version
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

tf_init() {
  local backend_args=()
  if [[ -f "${CONFIG_DIR}/backend.hcl" ]]; then
    backend_args+=(-backend-config="${CONFIG_DIR}/backend.hcl")
    log "Using remote S3 backend (config/backend.hcl)"
  fi
  tf init -input=false "${backend_args[@]}"
}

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

create_gateway() {
  local profile region role_arn lambda_arn gateway_id
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  [[ -f "$GATEWAY_TOOLS_FILE" ]] || die "Missing tool schema file: $GATEWAY_TOOLS_FILE"

  role_arn="$(tf output -raw gateway_invocation_role_arn)"
  lambda_arn="$(tf output -raw mcp_lambda_arn)"
  local id_file="${INFRA_DIR}/build/gateway-id.txt"

  log "Creating AgentCore MCP Gateway '${GATEWAY_NAME}'"
  python "${ROOT_DIR}/scripts/agentcore_ops.py" create-gateway \
    --gateway-name "$GATEWAY_NAME" \
    --role-arn "$role_arn" \
    --lambda-arn "$lambda_arn" \
    --tools-file "$GATEWAY_TOOLS_FILE" \
    --id-file "$id_file" \
    --target-name "$TARGET_NAME" \
    --authorizer-type "$GATEWAY_AUTH_TYPE" \
    --region "$region" \
    --profile "$profile"

  gateway_id="$(cat "$id_file")"
  echo "  gatewayId=${gateway_id}"
}

create_harness() {
  local profile region role_arn guardrail_id guardrail_ver
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  [[ -f "$HARNESS_PROMPT_FILE" ]] || die "Missing harness prompt file: $HARNESS_PROMPT_FILE"

  local gateway_id_file="${INFRA_DIR}/build/gateway-id.txt"
  [[ -f "$gateway_id_file" ]] || die "Gateway not deployed — run ./deploy.sh --action gateway first"

  role_arn="$(tf output -raw harness_execution_role_arn)"
  guardrail_id="$(tf output -raw guardrail_id)"
  guardrail_ver="$(tf output -raw guardrail_version)"
  local id_file="${INFRA_DIR}/build/harness-id.txt"

  log "Creating AgentCore Harness '${HARNESS_NAME}' (model ${HARNESS_MODEL_ID})"
  python "${ROOT_DIR}/scripts/agentcore_ops.py" create-harness \
    --harness-name "$HARNESS_NAME" \
    --role-arn "$role_arn" \
    --gateway-id-file "$gateway_id_file" \
    --gateway-tool-name "$TARGET_NAME" \
    --model-id "$HARNESS_MODEL_ID" \
    --guardrail-id "$guardrail_id" \
    --guardrail-version "$guardrail_ver" \
    --prompt-file "$HARNESS_PROMPT_FILE" \
    --id-file "$id_file" \
    --region "$region" \
    --profile "$profile"

  echo "  harnessId=$(cat "$id_file")"
  if [[ -f "${INFRA_DIR}/build/harness-arn.txt" ]]; then
    echo "  harnessArn=$(cat "${INFRA_DIR}/build/harness-arn.txt")"
  fi
}

verify_tool() {
  local profile region fn tool args client_ctx out
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  fn="$(tf output -raw lambda_function_name)"
  tool="${TOOL:-get_supplier}"
  args="${ARGS:-{\"supplierName\":\"ACME\"}}"

  log "Invoking '${fn}' as tool '${tool}' (simulated Gateway call)"
  client_ctx="$(printf '{"custom":{"bedrockAgentCoreToolName":"%s___%s"}}' "$TARGET_NAME" "$tool" | base64)"
  out="$(mktemp)"
  aws lambda invoke \
    --profile "$profile" --region "$region" \
    --function-name "$fn" \
    --client-context "$client_ctx" \
    --payload "$args" --cli-binary-format raw-in-base64-out \
    "$out" >/dev/null
  echo "  Response:"; cat "$out"; echo; rm -f "$out"
}

invoke_harness() {
  local profile region prompt
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"
  prompt="${PROMPT:-Look up supplier ACME and summarize what you find.}"

  log "Invoking AgentCore Harness end-to-end"
  python "${ROOT_DIR}/scripts/agentcore_ops.py" invoke-harness \
    --id-file "${INFRA_DIR}/build/harness-id.txt" \
    --prompt "$prompt" \
    --region "$region" \
    --profile "$profile" \
    ${SHOW_TRACE:+--show-trace}
}

delete_classic_agent() {
  local profile region
  profile="$(tfvar aws_profile)"
  region="$(tfvar aws_region)"

  log "Deleting Bedrock Agents Classic '${CLASSIC_AGENT_NAME}'"
  python "${ROOT_DIR}/scripts/agentcore_ops.py" delete-classic-agent \
    --agent-name "$CLASSIC_AGENT_NAME" \
    --region "$region" \
    --profile "$profile"
}

# --------------------------------------------------------------------------
# Main.
# --------------------------------------------------------------------------
preflight

case "$ACTION" in
  plan)
    build_lambda
    tf_init
    tf plan -var-file="$TFVARS"
    ;;
  apply)
    build_lambda
    tf_init
    tf apply -var-file="$TFVARS" $AUTO_APPROVE
    log "Outputs"
    tf output
    cat <<EOF

Next steps:
  1. ./deploy.sh --env ${ENV} --action harness     # create AgentCore Harness
  2. ./deploy.sh --env ${ENV} --action apply       # second apply: cloud UI if enable_cloud_ui=true
  3. ./deploy.sh --env ${ENV} --action secret      # store EBS credentials (when using real EBS)
  4. If enable_vpc=true, give ALL 'nat_allowlist_ips' to the EBS/ISG firewall team.
  5. ./deploy.sh --env ${ENV} --action verify      # test the Lambda → EBS path
  6. ./deploy.sh --env ${ENV} --action invoke      # end-to-end AgentCore test
  7. scripts/deploy-cloud-ui.ps1                   # build + upload React UI (cloud dev)
  8. ./deploy.sh --env ${ENV} --action delete-classic-agent  # remove old Classic agent (if any)
EOF
    ;;
  destroy)
    tf_init
    tf destroy -var-file="$TFVARS" $AUTO_APPROVE
    ;;
  output)
    tf output
    ;;
  secret)
    put_secret
    ;;
  gateway)
    tf_init
    if tf state list 2>/dev/null | grep -q 'null_resource.gateway'; then
      tf apply -var-file="$TFVARS" -target='null_resource.gateway[0]' $AUTO_APPROVE
    else
      create_gateway
    fi
    ;;
  harness)
    tf_init
    create_harness
    ;;
  verify)
    verify_tool
    ;;
  invoke)
    invoke_harness
    ;;
  delete-classic-agent)
    delete_classic_agent
    ;;
  *)
    die "Unknown action: ${ACTION} (use plan|apply|destroy|output|secret|gateway|harness|verify|invoke|delete-classic-agent)"
    ;;
esac

log "Done."
