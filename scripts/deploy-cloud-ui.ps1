# Deploy React UI to S3 + invalidate CloudFront (cloud dev).
# Prerequisites: terraform apply with enable_cloud_ui=true, harness deployed.
param(
  [string]$Profile = "default",
  [string]$Region = "ap-south-1"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Repo = Split-Path -Parent $Root

Write-Host "Reading Terraform outputs..."
Push-Location "$Repo\infra"
$ApiUrl = terraform output -raw chat_api_url 2>$null
$Bucket = terraform output -raw ui_bucket_name 2>$null
$DistId = terraform output -raw cloudfront_distribution_id 2>$null
$UiUrl = terraform output -raw cloudfront_ui_url 2>$null
$ApiKey = terraform output -raw chat_api_key 2>$null
Pop-Location

if (-not $ApiUrl -or -not $Bucket) {
  Write-Error "Cloud UI not deployed. Run: cd infra; terraform apply -var-file=../config/dev.tfvars (with harness-arn.txt present)"
}

Write-Host "Building chat API Lambda bundle..."
Push-Location "$Repo\lambdas"
npm install --silent
npm run build:chat
Pop-Location

Write-Host "Updating chat API Lambda in AWS..."
Push-Location "$Repo\infra"
terraform apply "-var-file=../config/dev.tfvars" -auto-approve `
  -target=aws_lambda_function.chat_api `
  -target=data.archive_file.chat_api
Pop-Location

Write-Host "Building React UI for cloud (API: $ApiUrl)..."
Push-Location "$Repo\agent-ui"
npm install --silent
$env:VITE_API_URL = $ApiUrl
$env:VITE_API_KEY = $ApiKey
npm run build
Remove-Item Env:VITE_API_URL -ErrorAction SilentlyContinue
Remove-Item Env:VITE_API_KEY -ErrorAction SilentlyContinue
Pop-Location

Write-Host "Uploading to s3://$Bucket ..."
aws s3 sync "$Repo\agent-ui\dist" "s3://$Bucket" --delete --profile $Profile --region $Region

Write-Host "Invalidating CloudFront cache..."
aws cloudfront create-invalidation --distribution-id $DistId --paths "/*" --profile $Profile | Out-Null

Write-Host ""
Write-Host "Cloud dev UI deployed!"
Write-Host "  UI:  $UiUrl"
Write-Host "  API: $ApiUrl"
Write-Host ""
Write-Host "Share the CloudFront URL only with trusted testers."
Write-Host "API key is embedded in the UI build (terraform output chat_api_key)."
