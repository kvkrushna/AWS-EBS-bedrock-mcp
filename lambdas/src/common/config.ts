/**
 * Environment-derived configuration. Set by Terraform on the Lambda.
 */
function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`Missing required environment variable: ${name}`);
  return v;
}

export const config = {
  ebsBaseUrl: required("EBS_BASE_URL"),
  ebsRestContext: process.env.EBS_REST_CONTEXT ?? "/webservices/rest",
  ebsSecretArn: required("EBS_SECRET_ARN"),
  ebsMock: process.env.EBS_MOCK === "true",
  serverName: process.env.MCP_SERVER_NAME ?? "ebs-mcp-server",
  serverVersion: "0.1.0",
  region: process.env.AWS_REGION ?? "ap-south-1",
  maskPii: process.env.MASK_PII !== "false",
};