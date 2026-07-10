variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-south-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use for credentials"
  type        = string
}

variable "project" {
  description = "Short project name, used as a resource name prefix"
  type        = string
  default     = "ebs-mcp"
}

variable "environment" {
  description = "Deployment environment (dev/test/prod)"
  type        = string
  default     = "dev"
}

variable "default_tags" {
  description = "Tags applied to every resource"
  type        = map(string)
  default     = {}
}

variable "enable_vpc" {
  description = "Deploy VPC + NAT and run the tool Lambda in private subnets. When false, Lambda uses default networking (no stable egress IP for EBS allow-listing)."
  type        = bool
  default     = false
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.42.0.0/16"
}

variable "azs" {
  description = "Availability zones to spread subnets across"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (NAT / ALB)"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (Lambda)"
  type        = list(string)
}

variable "ebs_mock" {
  description = "When true, Lambda returns mock EBS fixture data (no real ISG calls)"
  type        = bool
  default     = false
}

variable "ebs_base_url" {
  description = "Base URL of the Oracle EBS REST endpoint"
  type        = string
}

variable "ebs_rest_context" {
  description = "ISG REST context path (services live under this)"
  type        = string
  default     = "/webservices/rest"
}

variable "ebs_secret_name" {
  description = "Secrets Manager secret name holding EBS credentials JSON"
  type        = string
  default     = "ebs-mcp/dev/ebs-credentials"
}

variable "lambda_memory_mb" {
  description = "Memory (MB) for the MCP server Lambda"
  type        = number
  default     = 512
}

variable "lambda_timeout_s" {
  description = "Timeout (seconds) for the MCP server Lambda"
  type        = number
  default     = 30
}

variable "log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 30
}

variable "alarm_email" {
  description = "Email subscribed to operational alarms + budget alerts (blank = none)"
  type        = string
  default     = ""
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget (USD); alerts at 80% and 100%"
  type        = number
  default     = 200
}

variable "nat_high_availability" {
  description = "One NAT gateway per AZ (true) vs a single shared NAT (false, cheaper)"
  type        = bool
  default     = true
}

variable "create_gateway" {
  description = "Manage the AgentCore MCP Gateway via Terraform (null_resource wrapper)"
  type        = bool
  default     = true
}


variable "gateway_auth_type" {
  description = "Inbound auth for the Gateway endpoint (AWS_IAM or CUSTOM_JWT)"
  type        = string
  default     = "AWS_IAM"
}

variable "enable_cloudtrail" {
  description = "Create a CloudTrail for the stack (false if an org trail covers it)"
  type        = bool
  default     = true
}

variable "enable_cloud_ui" {
  description = "Deploy public S3/CloudFront UI + API Gateway chat API for cloud dev"
  type        = bool
  default     = true
}

variable "harness_arn" {
  description = "Agentic Core harness ARN for the chat API (defaults to infra/build/harness-arn.txt when present)"
  type        = string
  default     = ""
}

variable "agent_inference_regions" {
  description = "Bedrock regions whose foundation models the agent role may invoke (required for cross-region inference profiles such as apac.anthropic.claude-3-haiku-20240307-v1:0)"
  type        = list(string)
  default = [
    "ap-south-1",
    "ap-southeast-1",
    "ap-southeast-2",
    "ap-northeast-1",
    "ap-northeast-2",
    "ap-northeast-3",
  ]
}

locals {
  name_prefix = "${var.project}-${var.environment}"

  harness_arn_file = "${path.module}/build/harness-arn.txt"
  harness_arn = var.harness_arn != "" ? var.harness_arn : (
    fileexists(local.harness_arn_file) ? trimspace(file(local.harness_arn_file)) : ""
  )
  cloud_ui_enabled = var.enable_cloud_ui && local.harness_arn != ""
}