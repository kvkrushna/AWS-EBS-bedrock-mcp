# Terraform variable values — DEV environment.
# Fill in the REPLACE_ME values before `terraform apply -var-file=../config/dev.tfvars`.

# --- AWS connection ---
aws_profile = "default"
aws_region  = "ap-south-1"

# --- Naming / tagging ---
project     = "ebs-mcp"
environment = "dev"

default_tags = {
  Project     = "ebs-mcp"
  Environment = "dev"
  ManagedBy   = "terraform"
  Owner       = "vamshikrushna.kandala@test.com"
}

# --- Network ---
# NOW (no EBS credentials yet): keep enable_vpc = false — cheaper, mock mode works without NAT.
# LATER (when EBS/ISG endpoint + credentials received): set enable_vpc = true AND ebs_mock = false
#   together. VPC gives the tool Lambda a stable NAT egress IP for the EBS firewall allow-list.
enable_vpc = false

# Only used when enable_vpc = true (adjust CIDRs so they don't overlap existing VPCs).
vpc_cidr             = "10.42.0.0/16"
azs                  = ["ap-south-1a", "ap-south-1b"]
public_subnet_cidrs  = ["10.42.0.0/24", "10.42.1.0/24"]
private_subnet_cidrs = ["10.42.10.0/24", "10.42.11.0/24"]

# --- Oracle EBS ISG endpoint (external to VPC; credentials go into Secrets Manager) ---
# NOW: ebs_mock = true — fixture data, no real ISG host or credentials required.
# LATER: when EBS team provides endpoint + credentials, set ebs_mock = false, enable_vpc = true,
#   update ebs_base_url, store creds in Secrets Manager (see deploy_steps.md §7).
ebs_mock         = true
ebs_base_url     = "https://mock-ebs.local"
ebs_rest_context = "/webservices/rest"
ebs_secret_name  = "ebs-mcp/dev/ebs-credentials"

# --- Lambda sizing ---
lambda_memory_mb = 512
lambda_timeout_s = 30

# --- Observability & cost ---
alarm_email        = ""    # email for CloudWatch alarms + budget alerts (blank = none)
monthly_budget_usd = 200

# --- High availability ---
# true = one NAT gateway per AZ (each with its own EIP — allow-list ALL of them).
# false = single shared NAT (cheaper; one EIP to allow-list).
nat_high_availability = true

# Gateway managed by Terraform (Python provisioner — works on Windows).
create_gateway = true

# Public cloud dev UI (S3 + CloudFront + API Gateway chat API). Requires harness-arn.txt.
enable_cloud_ui = true
