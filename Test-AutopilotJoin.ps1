Set-ExecutionPolicy Bypass -Force

# Autopilot Registration Helper
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Autopilot Device Registration" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# Install required modules
Write-Host "Installing required modules..." -ForegroundColor Yellow
Install-PackageProvider -Name NuGet -Force -ErrorAction SilentlyContinue | Out-Null

# Install the Autopilot script
Write-Host "Installing Get-WindowsAutopilotInfoCommunity..." -ForegroundColor Yellow
Install-Script -Name Get-WindowsAutopilotInfoCommunity -Force -ErrorAction SilentlyContinue

# Prompt for Code
Write-Host ""
Write-Host "Enter your Autopilot registration code:" -ForegroundColor Yellow
$Code = Read-Host "Code"

if ($Code -eq '') {
    Write-Host "No code entered. Exiting." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Starting Autopilot registration..." -ForegroundColor Cyan
Write-Host ""

# Show the command being run
Write-Host "Running command:" -ForegroundColor Magenta
Write-Host "Get-WindowsAutopilotInfoCommunity -Online -Code '$Code' -Assign -Reboot" -ForegroundColor White
Write-Host ""

# Run the Autopilot registration script with code-based auth and auto-reboot
Get-WindowsAutopilotInfoCommunity -Online -Code $Code -Assign -Reboot
