import { SecretsManagerClient, GetSecretValueCommand } from "@aws-sdk/client-secrets-manager";
import { config } from "./config";

export interface EbsCredentials {
  username: string;
  password: string;
}

const client = new SecretsManagerClient({ region: config.region });

// Cache across warm invocations to avoid a Secrets Manager call per request.
let cached: EbsCredentials | undefined;

export async function getEbsCredentials(): Promise<EbsCredentials> {
  if (cached) return cached;

  const res = await client.send(new GetSecretValueCommand({ SecretId: config.ebsSecretArn }));
  if (!res.SecretString) {
    throw new Error("EBS secret has no string value; populate it with put-secret-value");
  }

  const parsed = JSON.parse(res.SecretString) as Partial<EbsCredentials>;
  if (!parsed.username || !parsed.password || parsed.username === "REPLACE_ME") {
    throw new Error("EBS credentials not configured; run put-secret-value on the EBS secret");
  }

  cached = { username: parsed.username, password: parsed.password };
  return cached;
}