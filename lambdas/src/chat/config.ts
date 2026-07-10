import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

import { BedrockAgentCoreClient } from "@aws-sdk/client-bedrock-agentcore";
import { fromIni } from "@aws-sdk/credential-providers";

export const AWS_REGION = process.env.AWS_REGION ?? "ap-south-1";
export const AWS_PROFILE = process.env.AWS_PROFILE ?? "default";
export const HARNESS_ARN_ENV = (process.env.HARNESS_ARN ?? "").trim();

function localBuildDir(): string {
  return join(__dirname, "../../../infra/build");
}

export function resolveHarnessArn(): string {
  if (HARNESS_ARN_ENV) return HARNESS_ARN_ENV;
  if (process.env.AWS_LAMBDA_FUNCTION_NAME) {
    throw new Error("HARNESS_ARN environment variable is not set on the chat API Lambda.");
  }
  const arnFile = join(localBuildDir(), "harness-arn.txt");
  if (existsSync(arnFile)) {
    return readFileSync(arnFile, "utf8").trim();
  }
  throw new Error(
    "HARNESS_ARN not set and infra/build/harness-arn.txt missing. " +
      "Run ./deploy.sh --action harness first.",
  );
}

export function runtimeClient(): BedrockAgentCoreClient {
  const config: ConstructorParameters<typeof BedrockAgentCoreClient>[0] = {
    region: AWS_REGION,
  };
  if (process.env.AWS_LAMBDA_FUNCTION_NAME) {
    return new BedrockAgentCoreClient(config);
  }
  return new BedrockAgentCoreClient({
    ...config,
    credentials: fromIni({ profile: AWS_PROFILE }),
  });
}

export function corsOrigins(): string[] {
  const raw = process.env.CORS_ORIGINS ?? "";
  const fromEnv = raw
    .split(",")
    .map((o) => o.trim())
    .filter(Boolean);
  if (fromEnv.length > 0) return fromEnv;
  return ["http://localhost:5173", "http://127.0.0.1:5173"];
}
