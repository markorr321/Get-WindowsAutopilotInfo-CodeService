#Requires -Modules Az.Accounts, Az.Resources, Az.KeyVault

<#
.SYNOPSIS
    Sets up Azure infrastructure for Get-WindowsAutopilotInfoCommunity with Managed Identity and Key Vault.

.DESCRIPTION
    This script creates:
    1. An App Registration with required Graph API permissions
    2. A client secret for the App Registration
    3. An Azure Key Vault
    4. Stores the credentials in Key Vault
    5. Configures Key Vault access policy for a Managed Identity

.PARAMETER ResourceGroupName
    The name of the resource group to create resources in.

.PARAMETER Location
    The Azure region for the Key Vault.

.PARAMETER KeyVaultName
    The name for the Azure Key Vault (must be globally unique).

.PARAMETER AppRegistrationName
    The display name for the App Registration.

.PARAMETER SecretName
    The name of the secret to create in Key Vault.

.PARAMETER ManagedIdentityObjectId
    The Object ID of the Managed Identity that needs access to Key Vault.
    This can be a VM's system-assigned identity or a user-assigned managed identity.

.EXAMPLE
    .\Setup-AzureInfrastructure.ps1 -ResourceGroupName "rg-autopilot" -Location "eastus" -KeyVaultName "kv-autopilot-12345" -AppRegistrationName "Autopilot-Registration-App" -SecretName "AutopilotCredentials" -ManagedIdentityObjectId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$Location,

    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,

    [Parameter(Mandatory = $false)]
    [string]$AppRegistrationName = "Autopilot-Registration-App",

    [Parameter(Mandatory = $false)]
    [string]$SecretName = "AutopilotCredentials",

    [Parameter(Mandatory = $false)]
    [string]$ManagedIdentityObjectId
)

# Connect to Azure
Write-Host "Connecting to Azure..." -ForegroundColor Cyan
Connect-AzAccount

# Get the current context
$context = Get-AzContext
$tenantId = $context.Tenant.Id
Write-Host "Connected to Tenant: $tenantId" -ForegroundColor Green

#region App Registration
Write-Host "`n=== Creating App Registration ===" -ForegroundColor Cyan

# Check if App Registration already exists
$existingApp = Get-AzADApplication -DisplayName $AppRegistrationName -ErrorAction SilentlyContinue

if ($existingApp) {
    Write-Host "App Registration '$AppRegistrationName' already exists. Using existing app." -ForegroundColor Yellow
    $appId = $existingApp.AppId
    $app = $existingApp
}
else {
    # Create the App Registration
    Write-Host "Creating App Registration: $AppRegistrationName"
    $app = New-AzADApplication -DisplayName $AppRegistrationName -SignInAudience "AzureADMyOrg"
    $appId = $app.AppId
    Write-Host "Created App Registration with AppId: $appId" -ForegroundColor Green

    # Create Service Principal for the App
    Write-Host "Creating Service Principal..."
    $sp = New-AzADServicePrincipal -ApplicationId $appId
    Write-Host "Created Service Principal" -ForegroundColor Green
}

# Define required Graph API permissions
# Microsoft Graph App ID: 00000003-0000-0000-c000-000000000000
$graphAppId = "00000003-0000-0000-c000-000000000000"

$requiredPermissions = @(
    @{
        Id = "5ac13192-7ace-4fcf-b828-1a26f28068ee"  # DeviceManagementServiceConfig.ReadWrite.All
        Type = "Role"
    },
    @{
        Id = "243333ab-4d21-40cb-a475-36241daa0842"  # DeviceManagementManagedDevices.ReadWrite.All
        Type = "Role"
    },
    @{
        Id = "1138cb37-bd11-4084-a2b7-9f71582aeddb"  # Device.ReadWrite.All
        Type = "Role"
    }
)

Write-Host "`nRequired API Permissions:" -ForegroundColor Yellow
Write-Host "  - DeviceManagementServiceConfig.ReadWrite.All (Application)"
Write-Host "  - DeviceManagementManagedDevices.ReadWrite.All (Application)"
Write-Host "  - Device.ReadWrite.All (Application)"
Write-Host "`nIMPORTANT: You must manually grant admin consent for these permissions in the Azure Portal!" -ForegroundColor Red
Write-Host "Navigate to: Entra ID -> App registrations -> $AppRegistrationName -> API permissions -> Grant admin consent" -ForegroundColor Red

# Create a client secret
Write-Host "`nCreating client secret..."
$endDate = (Get-Date).AddYears(2)
$secret = New-AzADAppCredential -ApplicationId $appId -EndDate $endDate
$appSecret = $secret.SecretText
Write-Host "Created client secret (expires: $endDate)" -ForegroundColor Green
#endregion

#region Resource Group
Write-Host "`n=== Creating Resource Group ===" -ForegroundColor Cyan

$rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
if (-not $rg) {
    Write-Host "Creating Resource Group: $ResourceGroupName in $Location"
    $rg = New-AzResourceGroup -Name $ResourceGroupName -Location $Location
    Write-Host "Created Resource Group" -ForegroundColor Green
}
else {
    Write-Host "Resource Group '$ResourceGroupName' already exists" -ForegroundColor Yellow
}
#endregion

#region Key Vault
Write-Host "`n=== Creating Key Vault ===" -ForegroundColor Cyan

$kv = Get-AzKeyVault -VaultName $KeyVaultName -ErrorAction SilentlyContinue
if (-not $kv) {
    Write-Host "Creating Key Vault: $KeyVaultName"
    $kv = New-AzKeyVault -Name $KeyVaultName -ResourceGroupName $ResourceGroupName -Location $Location -EnableRbacAuthorization $false
    Write-Host "Created Key Vault" -ForegroundColor Green
}
else {
    Write-Host "Key Vault '$KeyVaultName' already exists" -ForegroundColor Yellow
}
#endregion

#region Store Secret
Write-Host "`n=== Storing Credentials in Key Vault ===" -ForegroundColor Cyan

# Format: TenantId=xxx;AppId=xxx;AppSecret=xxx
$secretValue = "TenantId=$tenantId;AppId=$appId;AppSecret=$appSecret"
$secureSecretValue = ConvertTo-SecureString -String $secretValue -AsPlainText -Force

Write-Host "Storing secret: $SecretName"
Set-AzKeyVaultSecret -VaultName $KeyVaultName -Name $SecretName -SecretValue $secureSecretValue | Out-Null
Write-Host "Stored credentials in Key Vault" -ForegroundColor Green
#endregion

#region Key Vault Access Policy
if ($ManagedIdentityObjectId) {
    Write-Host "`n=== Configuring Key Vault Access Policy ===" -ForegroundColor Cyan
    
    Write-Host "Granting 'Get' secret permission to Managed Identity: $ManagedIdentityObjectId"
    Set-AzKeyVaultAccessPolicy -VaultName $KeyVaultName -ObjectId $ManagedIdentityObjectId -PermissionsToSecrets Get
    Write-Host "Configured access policy" -ForegroundColor Green
}
else {
    Write-Host "`n=== Key Vault Access Policy ===" -ForegroundColor Yellow
    Write-Host "No ManagedIdentityObjectId provided. You will need to manually configure access:" -ForegroundColor Yellow
    Write-Host "  1. Get the Object ID of your VM's Managed Identity or User-Assigned Managed Identity"
    Write-Host "  2. Run: Set-AzKeyVaultAccessPolicy -VaultName '$KeyVaultName' -ObjectId '<ObjectId>' -PermissionsToSecrets Get"
}
#endregion

#region Summary
Write-Host "`n" + "="*60 -ForegroundColor Cyan
Write-Host "=== SETUP COMPLETE ===" -ForegroundColor Green
Write-Host "="*60 -ForegroundColor Cyan

Write-Host "`nApp Registration Details:" -ForegroundColor Yellow
Write-Host "  Name:      $AppRegistrationName"
Write-Host "  App ID:    $appId"
Write-Host "  Tenant ID: $tenantId"

Write-Host "`nKey Vault Details:" -ForegroundColor Yellow
Write-Host "  Name:        $KeyVaultName"
Write-Host "  Secret Name: $SecretName"

Write-Host "`n=== NEXT STEPS ===" -ForegroundColor Yellow
Write-Host "1. Grant admin consent for API permissions in Azure Portal"
Write-Host "   URL: https://portal.azure.com/#view/Microsoft_AAD_RegisteredApps/ApplicationMenuBlade/~/CallAnAPI/appId/$appId"
Write-Host ""
Write-Host "2. If you haven't already, enable Managed Identity on your Azure VM:"
Write-Host "   Set-AzVM -ResourceGroupName '<VMResourceGroup>' -Name '<VMName>' -IdentityType SystemAssigned"
Write-Host ""
Write-Host "3. Get the VM's Managed Identity Object ID and grant Key Vault access:"
Write-Host "   `$vm = Get-AzVM -ResourceGroupName '<VMResourceGroup>' -Name '<VMName>'"
Write-Host "   Set-AzKeyVaultAccessPolicy -VaultName '$KeyVaultName' -ObjectId `$vm.Identity.PrincipalId -PermissionsToSecrets Get"
Write-Host ""
Write-Host "4. Run the Autopilot script from the Azure VM:"
Write-Host "   .\Get-WindowsAutopilotInfoCommunity.ps1 -Online -ManagedIdentity -KeyVaultName '$KeyVaultName' -SecretName '$SecretName' -GroupTag 'YourGroupTag'"

Write-Host "`n" + "="*60 -ForegroundColor Cyan
#endregion
