variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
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

locals {
  name_prefix = "${var.project}-${var.environment}"
}