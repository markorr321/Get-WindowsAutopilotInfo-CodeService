#Requires -Modules Az.Accounts, Az.Resources

<#
.SYNOPSIS
    Creates an Entra ID App Registration for Autopilot device registration.

.DESCRIPTION
    Creates an App Registration with the required Microsoft Graph API permissions
    for Windows Autopilot device registration. Also creates a client secret.

.PARAMETER AppRegistrationName
    The display name for the App Registration.

.PARAMETER SecretExpiryYears
    Number of years until the client secret expires. Default is 2 years.

.EXAMPLE
    .\New-AutopilotAppRegistration.ps1 -AppRegistrationName "Autopilot-Registration-App"

.EXAMPLE
    .\New-AutopilotAppRegistration.ps1 -AppRegistrationName "Autopilot-Registration-App" -SecretExpiryYears 1

.OUTPUTS
    PSCustomObject with AppId, TenantId, and AppSecret properties
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$AppRegistrationName = "Autopilot-Registration-App",

    [Parameter(Mandatory = $false)]
    [int]$SecretExpiryYears = 2
)

# Ensure we're connected to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
    $context = Get-AzContext
}

$tenantId = $context.Tenant.Id

Write-Host "=== Creating App Registration ===" -ForegroundColor Cyan

# Check if App Registration already exists
$existingApp = Get-AzADApplication -DisplayName $AppRegistrationName -ErrorAction SilentlyContinue

if ($existingApp) {
    Write-Host "App Registration '$AppRegistrationName' already exists." -ForegroundColor Yellow
    Write-Host "Creating new client secret for existing app..." -ForegroundColor Yellow
    $appId = $existingApp.AppId
}
else {
    # Create the App Registration
    Write-Host "Creating App Registration: $AppRegistrationName"
    $app = New-AzADApplication -DisplayName $AppRegistrationName -SignInAudience "AzureADMyOrg"
    $appId = $app.AppId
    Write-Host "Created App Registration with AppId: $appId" -ForegroundColor Green

    # Create Service Principal for the App
    Write-Host "Creating Service Principal..."
    New-AzADServicePrincipal -ApplicationId $appId | Out-Null
    Write-Host "Created Service Principal" -ForegroundColor Green
}

# Create a client secret
Write-Host "Creating client secret..."
$endDate = (Get-Date).AddYears($SecretExpiryYears)
$secret = New-AzADAppCredential -ApplicationId $appId -EndDate $endDate
$appSecret = $secret.SecretText
Write-Host "Created client secret (expires: $endDate)" -ForegroundColor Green

# Display required permissions
Write-Host "`n=== Required API Permissions ===" -ForegroundColor Yellow
Write-Host "You must manually add these permissions in the Azure Portal:" -ForegroundColor Yellow
Write-Host ""
Write-Host "Microsoft Graph (Application permissions):" -ForegroundColor Cyan
Write-Host "  - DeviceManagementServiceConfig.ReadWrite.All"
Write-Host "  - DeviceManagementManagedDevices.ReadWrite.All"
Write-Host "  - Device.ReadWrite.All"
Write-Host ""
Write-Host "Optional (if using -AddToGroup parameter):" -ForegroundColor Cyan
Write-Host "  - Group.ReadWrite.All"
Write-Host "  - GroupMember.ReadWrite.All"
Write-Host ""
Write-Host "IMPORTANT: After adding permissions, click 'Grant admin consent'!" -ForegroundColor Red
Write-Host ""
Write-Host "Portal URL:" -ForegroundColor Yellow
Write-Host "https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/ApplicationMenuBlade/~/CallAnAPI/appId/$appId" -ForegroundColor Cyan

# Return the result
$result = [PSCustomObject]@{
    AppId       = $appId
    TenantId    = $tenantId
    AppSecret   = $appSecret
    SecretExpiry = $endDate
    AppName     = $AppRegistrationName
}

Write-Host "`n=== App Registration Details ===" -ForegroundColor Green
Write-Host "  App Name:      $AppRegistrationName"
Write-Host "  App ID:        $appId"
Write-Host "  Tenant ID:     $tenantId"
Write-Host "  Secret Expiry: $endDate"

return $result
