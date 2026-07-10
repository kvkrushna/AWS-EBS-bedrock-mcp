# Start the EBS Assistant chat UI (Windows PowerShell)
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "Starting Chat API on http://127.0.0.1:8001 ..."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "cd '$Root\lambdas'; if (-not (Test-Path node_modules)) { npm install }; npm run dev:chat"

Start-Sleep -Seconds 2

Write-Host "Starting React UI on http://localhost:5173 ..."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "cd '$Root\agent-ui'; if (-not (Test-Path node_modules)) { npm install }; npm run dev"

Write-Host "Done. Open http://localhost:5173 in your browser."
