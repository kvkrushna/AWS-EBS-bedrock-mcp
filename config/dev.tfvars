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
# false = no VPC/NAT (Lambda uses default AWS networking; cheaper, no fixed egress IP).
# true  = Lambda in private subnets behind NAT (stable EIP for EBS firewall allow-listing).
enable_vpc = false

# Only used when enable_vpc = true (adjust CIDRs so they don't overlap existing VPCs).
vpc_cidr             = "10.42.0.0/16"
azs                  = ["ap-south-1a", "ap-south-1b"]
public_subnet_cidrs  = ["10.42.0.0/24", "10.42.1.0/24"]
private_subnet_cidrs = ["10.42.10.0/24", "10.42.11.0/24"]

# --- Oracle EBS ISG endpoint (external to VPC; credentials go into Secrets Manager) ---
# Mock mode: EBS_MOCK=true returns fixture data — no real ISG host required.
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
