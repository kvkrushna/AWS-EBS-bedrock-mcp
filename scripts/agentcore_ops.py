#!/usr/bin/env python3
"""Cross-platform AgentCore Gateway + agent helpers (Windows-safe)."""

from __future__ import annotations

import argparse
import json
import sys
import time
import uuid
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


def control_client(profile: str | None, region: str):
    return session(profile, region).client("bedrock-agentcore-control")


def runtime_client(profile: str | None, region: str):
    return session(profile, region).client("bedrock-agentcore")


def find_gateway(client, name: str) -> dict | None:
    for item in client.list_gateways().get("items", []):
        if item.get("name") == name:
            return item
    return None


def gateway_arn(client, gateway_id: str) -> str:
    resp = client.get_gateway(gatewayIdentifier=gateway_id)
    return resp["gatewayArn"]


def create_gateway(args: argparse.Namespace) -> None:
    client = control_client(args.profile, args.region)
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
    arn = gateway_arn(client, gateway_id)
    arn_file = Path(args.id_file).with_name("gateway-arn.txt")
    arn_file.write_text(arn + "\n", encoding="utf-8")
    print(f"Gateway ARN: {arn}")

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
    client = control_client(args.profile, args.region)
    try:
        client.delete_gateway(gatewayIdentifier=gateway_id)
        print(f"Deleted gateway {gateway_id}")
    except ClientError as err:
        print(f"delete-gateway skipped: {err}", file=sys.stderr)


def find_harness(client, name: str) -> dict | None:
    for item in client.list_harnesses().get("harnesses", []):
        if item.get("harnessName") == name:
            return item
    return None


def wait_for_harness_ready(client, harness_id: str, timeout_s: int = 180) -> dict:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        harness = client.get_harness(harnessId=harness_id)["harness"]
        status = harness.get("status")
        if status == "READY":
            return harness
        if status == "FAILED":
            raise RuntimeError(
                f"Harness {harness_id} failed: {harness.get('failureReason', 'unknown')}"
            )
        time.sleep(3)
    raise TimeoutError(f"Harness {harness_id} not READY after {timeout_s}s")


def harness_tools(gateway_arn_value: str, gateway_tool_name: str) -> list[dict]:
    return [
        {
            "type": "agentcore_gateway",
            "name": gateway_tool_name,
            "config": {
                "agentCoreGateway": {
                    "gatewayArn": gateway_arn_value,
                    "outboundAuth": {"awsIam": {}},
                }
            },
        }
    ]


def create_harness(args: argparse.Namespace) -> None:
    client = control_client(args.profile, args.region)
    instruction = Path(args.prompt_file).read_text(encoding="utf-8").strip()
    gateway_id = Path(args.gateway_id_file).read_text(encoding="utf-8").strip()
    if not gateway_id:
        raise SystemExit(f"Missing gateway id in {args.gateway_id_file} — run gateway first.")

    gw_arn = gateway_arn(client, gateway_id)
    tools = harness_tools(gw_arn, args.gateway_tool_name)
    build_dir = Path(args.id_file).parent
    build_dir.mkdir(parents=True, exist_ok=True)

    existing = find_harness(client, args.harness_name)
    if existing:
        harness_id = existing["harnessId"]
        print(f"Harness already exists: {harness_id} — updating configuration")
        client.update_harness(
            harnessId=harness_id,
            model={"bedrockModelConfig": {"modelId": args.model_id}},
            systemPrompt=[{"text": instruction}],
            tools=tools,
            allowedTools=[f"@{args.gateway_tool_name}/*"],
        )
    else:
        resp = client.create_harness(
            harnessName=args.harness_name,
            executionRoleArn=args.role_arn,
            model={"bedrockModelConfig": {"modelId": args.model_id}},
            systemPrompt=[{"text": instruction}],
            tools=tools,
            allowedTools=[f"@{args.gateway_tool_name}/*"],
        )
        harness_id = resp["harness"]["harnessId"]
        print(f"Created harness: {harness_id}")

    harness = wait_for_harness_ready(client, harness_id)
    Path(args.id_file).write_text(harness_id + "\n", encoding="utf-8")
    arn_file = Path(args.id_file).with_name("harness-arn.txt")
    arn_file.write_text(harness["arn"] + "\n", encoding="utf-8")
    print(f"Harness ARN: {harness['arn']}")
    print(f"Guardrail {args.guardrail_id} v{args.guardrail_version} — enforce via Gateway policy.")


def delete_harness(args: argparse.Namespace) -> None:
    id_file = Path(args.id_file)
    if not id_file.exists():
        print("No harness id file; nothing to delete.")
        return
    harness_id = id_file.read_text(encoding="utf-8").strip()
    if not harness_id:
        return
    client = control_client(args.profile, args.region)
    try:
        client.delete_harness(harnessId=harness_id)
        print(f"Deleted harness {harness_id}")
    except ClientError as err:
        print(f"delete-harness skipped: {err}", file=sys.stderr)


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


def invoke_harness_e2e(args: argparse.Namespace) -> None:
    client = runtime_client(args.profile, args.region)
    control = control_client(args.profile, args.region)

    harness_id = args.harness_id
    if not harness_id:
        id_file = Path(args.id_file)
        if not id_file.exists():
            raise SystemExit("Provide --harness-id or --id-file with a deployed harness id.")
        harness_id = id_file.read_text(encoding="utf-8").strip()

    harness_arn = args.harness_arn
    if not harness_arn:
        arn_file = Path(args.id_file).with_name("harness-arn.txt")
        if arn_file.exists():
            harness_arn = arn_file.read_text(encoding="utf-8").strip()
        else:
            harness_arn = wait_for_harness_ready(control, harness_id)["arn"]

    session_id = args.session_id or str(uuid.uuid4())
    print(f"Invoking harness {harness_arn}")
    print(f"Session: {session_id}")
    print(f"Prompt: {args.prompt}\n")

    resp = client.invoke_harness(
        harnessArn=harness_arn,
        runtimeSessionId=session_id,
        messages=[{"role": "user", "content": [{"text": args.prompt}]}],
    )

    for event in resp.get("stream", []):
        if "contentBlockDelta" in event:
            delta = event["contentBlockDelta"].get("delta", {})
            if "text" in delta:
                print(delta["text"], end="", flush=True)
        elif "runtimeClientError" in event:
            print(f"\n[error] {event['runtimeClientError'].get('message')}", file=sys.stderr)
        elif "trace" in event and args.show_trace:
            print(f"\n[trace] {json.dumps(event['trace'], default=str)[:500]}...")
    print("\n\n--- done ---")


def find_classic_agent(client, name: str) -> dict | None:
    for item in client.list_agents().get("agentSummaries", []):
        if item.get("agentName") == name:
            return item
    return None


def delete_classic_agent(args: argparse.Namespace) -> None:
    """Remove a Bedrock Agents Classic agent (e.g. ebs-mcp-agent-dev)."""
    client = session(args.profile, args.region).client("bedrock-agent")

    if args.agent_id:
        agent_id = args.agent_id
        agent_name = args.agent_name or agent_id
    else:
        found = find_classic_agent(client, args.agent_name)
        if not found:
            print(f"No Classic agent named '{args.agent_name}' — nothing to delete.")
            return
        agent_id = found["agentId"]
        agent_name = found["agentName"]

    aliases = client.list_agent_aliases(agentId=agent_id).get("agentAliasSummaries", [])
    for alias in aliases:
        alias_id = alias["agentAliasId"]
        # Bedrock creates a non-deletable test alias placeholder in some accounts.
        if alias_id == "TSTALIASID":
            print(f"Skipping test alias '{alias.get('agentAliasName')}' ({alias_id})")
            continue
        client.delete_agent_alias(agentId=agent_id, agentAliasId=alias_id)
        print(f"Deleted alias '{alias.get('agentAliasName')}' ({alias_id})")

    client.delete_agent(agentId=agent_id, skipResourceInUseCheck=True)
    print(f"Deleted Classic agent '{agent_name}' ({agent_id})")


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

    p = sub.add_parser("create-harness")
    p.add_argument("--harness-name", required=True)
    p.add_argument("--role-arn", required=True)
    p.add_argument("--gateway-id-file", required=True)
    p.add_argument("--gateway-tool-name", default="EbsTools")
    p.add_argument("--model-id", required=True)
    p.add_argument("--guardrail-id", required=True)
    p.add_argument("--guardrail-version", required=True)
    p.add_argument("--prompt-file", required=True)
    p.add_argument("--id-file", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=create_harness)

    p = sub.add_parser("delete-harness")
    p.add_argument("--id-file", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=delete_harness)

    p = sub.add_parser("verify-lambda")
    p.add_argument("--function-name", required=True)
    p.add_argument("--target-name", default="EbsTools")
    p.add_argument("--tool", default="get_supplier")
    p.add_argument("--args-json", default='{"supplierName":"ACME"}')
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=verify_lambda)

    p = sub.add_parser("invoke-harness")
    p.add_argument("--harness-id", default=None)
    p.add_argument("--harness-arn", default=None)
    p.add_argument("--id-file", default="infra/build/harness-id.txt")
    p.add_argument("--session-id", default=None)
    p.add_argument("--prompt", default="Look up supplier ACME and summarize what you find.")
    p.add_argument("--show-trace", action="store_true")
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=invoke_harness_e2e)

    p = sub.add_parser("delete-classic-agent")
    p.add_argument("--agent-name", default="ebs-mcp-agent-dev")
    p.add_argument("--agent-id", default=None)
    p.add_argument("--region", required=True)
    p.add_argument("--profile", default=None)
    p.set_defaults(func=delete_classic_agent)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
