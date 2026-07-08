#!/usr/bin/env python3
"""Cross-platform AgentCore gateway + Bedrock agent helpers (Windows-safe)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import boto3
from botocore.exceptions import ClientError

ALLOWED_SCHEMA_KEYS = frozenset({"type", "properties", "required", "items", "description"})


def sanitize_schema(schema: dict) -> dict:
    out = {k: v for k, v in schema.items() if k in ALLOWED_SCHEMA_KEYS}
    if "properties" in out and isinstance(out["properties"], dict):
        out["properties"] = {
            k: sanitize_schema(v) if isinstance(v, dict) else v
            for k, v in out["properties"].items()
        }
    return out


def load_tools(tools_file: Path) -> list[dict]:
    tools = json.loads(tools_file.read_text(encoding="utf-8"))
    for tool in tools:
        tool["inputSchema"] = sanitize_schema(tool["inputSchema"])
    return tools


def session(profile: str | None, region: str):
    if profile:
        return boto3.Session(profile_name=profile, region_name=region)
    return boto3.Session(region_name=region)


def find_gateway(client, name: str) -> dict | None:
    for item in client.list_gateways().get("items", []):
        if item.get("name") == name:
            return item
    return None


def create_gateway(args: argparse.Namespace) -> None:
    sess = session(args.profile, args.region)
    client = sess.client("bedrock-agentcore-control")
    tools = load_tools(Path(args.tools_file))
    build_dir = Path(args.id_file).parent
    build_dir.mkdir(parents=True, exist_ok=True)

    existing = find_gateway(client, args.gateway_name)
    if existing:
        gateway_id = existing["gatewayId"]
        print(f"Gateway already exists: {gateway_id}")
    else:
        resp = client.create_gateway(
            name=args.gateway_name,
            roleArn=args.role_arn,
            protocolType="MCP",
            authorizerType=args.authorizer_type,
        )
        gateway_id = resp["gatewayId"]
        print(f"Created gateway: {gateway_id}")

    Path(args.id_file).write_text(gateway_id + "\n", encoding="utf-8")

    targets = client.list_gateway_targets(gatewayIdentifier=gateway_id).get("items", [])
    if any(t.get("name") == args.target_name for t in targets):
        print(f"Target '{args.target_name}' already registered on {gateway_id}")
        return

    client.create_gateway_target(
        gatewayIdentifier=gateway_id,
        name=args.target_name,
        targetConfiguration={
            "mcp": {
                "lambda": {
                    "lambdaArn": args.lambda_arn,
                    "toolSchema": {"inlinePayload": tools},
                }
            }
        },
        credentialProviderConfigurations=[{"credentialProviderType": "GATEWAY_IAM_ROLE"}],
    )
    print(f"Registered target '{args.target_name}' on gateway {gateway_id}")


def delete_gateway(args: argparse.Namespace) -> None:
    id_file = Path(args.id_file)
    if not id_file.exists():
        print("No gateway id file; nothing to delete.")
        return
    gateway_id = id_file.read_text(encoding="utf-8").strip()
    if not gateway_id:
        return
    client = session(args.profile, args.region).client("bedrock-agentcore-control")
    try:
        client.delete_gateway(gatewayIdentifier=gateway_id)
        print(f"Deleted gateway {gateway_id}")
    except ClientError as err:
        print(f"delete-gateway skipped: {err}", file=sys.stderr)


def find_agent(client, name: str) -> dict | None:
    for item in client.list_agents().get("agentSummaries", []):
        if item.get("agentName") == name:
            return item
    return None


def create_agent(args: argparse.Namespace) -> None:
    sess = session(args.profile, args.region)
    client = sess.client("bedrock-agent")
    instruction = Path(args.prompt_file).read_text(encoding="utf-8")

    existing = find_agent(client, args.agent_name)
    if existing:
        print(f"Agent already exists: {existing['agentId']} ({existing.get('agentStatus')})")
        return

    resp = client.create_agent(
        agentName=args.agent_name,
        agentResourceRoleArn=args.role_arn,
        foundationModel=args.model_id,
        instruction=instruction,
        guardrailConfiguration={
            "guardrailIdentifier": args.guardrail_id,
            "guardrailVersion": args.guardrail_version,
        },
    )
    agent_id = resp["agent"]["agentId"]
    print(f"Created agent: {agent_id}")


def prepare_agent(args: argparse.Namespace) -> None:
    client = session(args.profile, args.region).client("bedrock-agent")
    client.prepare_agent(agentId=args.agent_id)
    print(f"Prepared agent {args.agent_id}")


def verify_lambda(args: argparse.Namespace) -> None:
    import base64

    client = session(args.profile, args.region).client("lambda")
    ctx = base64.b64encode(
        json.dumps(
            {"custom": {"bedrockAgentCoreToolName": f"{args.target_name}___{args.tool}"}}
        ).encode()
    ).decode()
    resp = client.invoke(
        FunctionName=args.function_name,
        ClientContext=ctx,
        Payload=json.dumps(json.loads(args.args_json)).encode(),
    )
    payload = resp["Payload"].read().decode()
    print(payload)


def to_bedrock_functions(tools: list[dict]) -> list[dict]:
    functions = []
    for tool in tools:
        schema = tool["inputSchema"]
        required = set(schema.get("required", []))
        for clause in schema.get("anyOf", []):
            required.update(clause.get("required", []))
        parameters = {}
        for name, spec in schema.get("properties", {}).items():
            parameters[name] = {
                "description": spec.get("description", ""),
                "type": spec.get("type", "string"),
                "required": name in required,
            }
        functions.append(
            {
                "name": tool["name"],
                "description": tool["description"],
                "parameters": parameters,
            }
        )
    return functions


def attach_agent_tools(args: argparse.Namespace) -> None:
    """Wire the tool Lambda to the Bedrock agent via an action group (DRAFT)."""
    client = session(args.profile, args.region).client("bedrock-agent")
    tools = load_tools(Path(args.tools_file))
    existing = client.list_agent_action_groups(
        agentId=args.agent_id, agentVersion="DRAFT"
    ).get("actionGroupSummaries", [])
    if any(g.get("actionGroupName") == args.action_group_name for g in existing):
        print(f"Action group '{args.action_group_name}' already attached to {args.agent_id}")
        return

    client.create_agent_action_group(
        agentId=args.agent_id,
        agentVersion="DRAFT",
        actionGroupName=args.action_group_name,
        description="Oracle EBS read-only tools (same schemas as AgentCore Gateway target)",
        actionGroupExecutor={"lambda": args.lambda_arn},
        actionGroupState="ENABLED",
        functionSchema={"functions": to_bedrock_functions(tools)},
    )
    print(f"Attached action group '{args.action_group_name}' to agent {args.agent_id}")


def ensure_agent_alias(client, agent_id: str, alias_name: str) -> str:
    aliases = client.list_agent_aliases(agentId=agent_id).get("agentAliasSummaries", [])
    for alias in aliases:
        if alias.get("agentAliasName") == alias_name:
            return alias["agentAliasId"]
    resp = client.create_agent_alias(agentId=agent_id, agentAliasName=alias_name)
    return resp["agentAlias"]["agentAliasId"]


def publish_agent_alias(client, agent_id: str, alias_name: str, timeout_s: int = 120) -> str:
    """Point alias at a new version from current DRAFT (omitting routingConfiguration)."""
    import time

    alias_id = ensure_agent_alias(client, agent_id, alias_name)
    client.update_agent_alias(
        agentId=agent_id,
        agentAliasId=alias_id,
        agentAliasName=alias_name,
    )
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        alias = client.get_agent_alias(agentId=agent_id, agentAliasId=alias_id)["agentAlias"]
        if alias.get("agentAliasStatus") == "PREPARED":
            version = alias.get("routingConfiguration", [{}])[0].get("agentVersion")
            print(f"Alias '{alias_name}' ({alias_id}) routes to version {version}")
            return alias_id
        time.sleep(3)
    raise TimeoutError(f"Alias {alias_id} not ready after {timeout_s}s")


def wait_for_agent_ready(client, agent_id: str, timeout_s: int = 120) -> None:
    import time

    deadline = time.time() + timeout_s
    while time.time() < deadline:
        status = client.get_agent(agentId=agent_id)["agent"]["agentStatus"]
        if status in {"PREPARED", "NOT_PREPARED"}:
            return
        time.sleep(3)
    raise TimeoutError(f"Agent {agent_id} not ready after {timeout_s}s")


def publish_agent(args: argparse.Namespace) -> None:
    client = session(args.profile, args.region).client("bedrock-agent")
    wait_for_agent_ready(client, args.agent_id)
    publish_agent_alias(client, args.agent_id, args.alias_name)


def invoke_agent_e2e(args: argparse.Namespace) -> None:
    import uuid

    agent = session(args.profile, args.region).client("bedrock-agent")
    runtime = session(args.profile, args.region).client("bedrock-agent-runtime")

    wait_for_agent_ready(agent, args.agent_id)
    status = agent.get_agent(agentId=args.agent_id)["agent"]["agentStatus"]
    if status != "PREPARED":
        agent.prepare_agent(agentId=args.agent_id)
        wait_for_agent_ready(agent, args.agent_id)

    alias_id = ensure_agent_alias(agent, args.agent_id, args.alias_name)
    wait_for_agent_ready(agent, args.agent_id)

    session_id = str(uuid.uuid4())
    print(f"Invoking agent {args.agent_id} (alias {alias_id}), session {session_id}")
    print(f"Prompt: {args.prompt}\n")

    resp = runtime.invoke_agent(
        agentId=args.agent_id,
        agentAliasId=alias_id,
        sessionId=session_id,
        inputText=args.prompt,
        enableTrace=True,
    )

    chunks: list[str] = []
    for event in resp.get("completion", []):
        if "chunk" in event:
            part = event["chunk"].get("bytes", b"").decode(errors="replace")
            chunks.append(part)
            print(part, end="", flush=True)
        elif "trace" in event and args.show_trace:
            print(f"\n[trace] {json.dumps(event['trace'], default=str)[:500]}...")
    print("\n\n--- done ---")


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("create-gateway")
    p.add_argument("--gateway-name", required=True)
    p.add_argument("--role-arn", required=True)
    p.add_argument("--lambda-arn", required=True)
    p.add_argument("--tools-file", required=True)
    p.add_argument("--id-file", required=True)
    p.add_argument("--target-name", default="EbsTools")
    p.add_argument("--authorizer-type", default="AWS_IAM")
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=create_gateway)

    p = sub.add_parser("delete-gateway")
    p.add_argument("--id-file", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=delete_gateway)

    p = sub.add_parser("create-agent")
    p.add_argument("--agent-name", required=True)
    p.add_argument("--role-arn", required=True)
    p.add_argument("--model-id", required=True)
    p.add_argument("--guardrail-id", required=True)
    p.add_argument("--guardrail-version", required=True)
    p.add_argument("--prompt-file", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=create_agent)

    p = sub.add_parser("prepare-agent")
    p.add_argument("--agent-id", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=prepare_agent)

    p = sub.add_parser("verify-lambda")
    p.add_argument("--function-name", required=True)
    p.add_argument("--target-name", default="EbsTools")
    p.add_argument("--tool", default="get_supplier")
    p.add_argument("--args-json", default='{"supplierName":"ACME"}')
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=verify_lambda)

    p = sub.add_parser("attach-agent-tools")
    p.add_argument("--agent-id", required=True)
    p.add_argument("--lambda-arn", required=True)
    p.add_argument("--tools-file", required=True)
    p.add_argument("--action-group-name", default="EbsTools")
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=attach_agent_tools)

    p = sub.add_parser("publish-agent")
    p.add_argument("--agent-id", required=True)
    p.add_argument("--alias-name", default="dev")
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=publish_agent)

    p = sub.add_parser("invoke-agent")
    p.add_argument("--agent-id", required=True)
    p.add_argument("--alias-name", default="dev")
    p.add_argument("--prompt", default="Look up supplier ACME and summarize what you find.")
    p.add_argument("--show-trace", action="store_true")
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=invoke_agent_e2e)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
