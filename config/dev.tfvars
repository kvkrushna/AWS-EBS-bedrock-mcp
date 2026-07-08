# Terraform variable values — DEV environment.
# Fill in the REPLACE_ME values before `terraform apply -var-file=../config/dev.tfvars`.

# --- AWS connection ---
aws_profile = "REPLACE_ME"     # AWS CLI profile name
aws_region  = "us-east-1"

# --- Naming / tagging ---
project     = "ebs-mcp"
environment = "dev"

default_tags = {
  Project     = "ebs-mcp"
  Environment = "dev"
  ManagedBy   = "terraform"
  Owner       = "vamshikrushna.kandala@cesltd.com"
}

# --- Network (adjust CIDRs so they don't overlap your existing VPCs / EBS network) ---
vpc_cidr             = "10.42.0.0/16"
azs                  = ["us-east-1a", "us-east-1b"]
public_subnet_cidrs  = ["10.42.0.0/24", "10.42.1.0/24"]
private_subnet_cidrs = ["10.42.10.0/24", "10.42.11.0/24"]

# --- Oracle EBS ISG endpoint (external to VPC; credentials go into Secrets Manager) ---
ebs_base_url     = "https://ebs.example.com:4443"
ebs_rest_context = "/webservices/rest"
ebs_secret_name  = "ebs-mcp/dev/ebs-credentials"

# --- Lambda sizing ---
lambda_memory_mb = 512
lambda_timeout_s = 30