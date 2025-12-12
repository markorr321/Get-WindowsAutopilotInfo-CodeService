#Requires -Modules Az.Accounts, Az.Resources, Az.Storage, Az.Functions, Az.KeyVault

<#
.SYNOPSIS
    Deploys the Autopilot Code Service to Azure.

.DESCRIPTION
    Creates all required Azure resources:
    - Resource Group
    - Storage Account with Table Storage
    - Function App (PowerShell)
    - Logic App for code generation
    - Key Vault integration

.PARAMETER ResourceGroupName
    Name of the resource group to create.

.PARAMETER Location
    Azure region for resources.

.PARAMETER FunctionAppName
    Name for the Azure Function App (must be globally unique).

.PARAMETER StorageAccountName
    Name for the Storage Account (must be globally unique, 3-24 chars, lowercase).

.PARAMETER KeyVaultName
    Name of existing Key Vault with Autopilot credentials.

.PARAMETER TenantId
    Your Entra ID Tenant ID.

.PARAMETER AppId
    The Autopilot App Registration Application ID.

.EXAMPLE
    .\Deploy-AutopilotCodeService.ps1 -ResourceGroupName "rg-autopilot-code" -Location "eastus" -FunctionAppName "func-autopilot-codes" -StorageAccountName "stautopilotcodes" -KeyVaultName "kv-autopilot-yourname" -TenantId "51eb883f-..." -AppId "f61cca7f-..."
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$Location,

    [Parameter(Mandatory = $true)]
    [string]$FunctionAppName,

    [Parameter(Mandatory = $true)]
    [ValidateLength(3, 24)]
    [string]$StorageAccountName,

    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,

    [Parameter(Mandatory = $true)]
    [string]$TenantId,

    [Parameter(Mandatory = $true)]
    [string]$AppId
)

$ErrorActionPreference = "Stop"

# Connect to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Autopilot Code Service Deployment" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

#region Resource Group
Write-Host "Step 1: Creating Resource Group..." -ForegroundColor Yellow
$rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
if (-not $rg) {
    $rg = New-AzResourceGroup -Name $ResourceGroupName -Location $Location
    Write-Host "  Created: $ResourceGroupName" -ForegroundColor Green
} else {
    Write-Host "  Exists: $ResourceGroupName" -ForegroundColor Yellow
}
#endregion

#region Storage Account
Write-Host "Step 2: Creating Storage Account..." -ForegroundColor Yellow
$storage = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -ErrorAction SilentlyContinue
if (-not $storage) {
    $storage = New-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -Location $Location -SkuName "Standard_LRS" -Kind "StorageV2"
    Write-Host "  Created: $StorageAccountName" -ForegroundColor Green
} else {
    Write-Host "  Exists: $StorageAccountName" -ForegroundColor Yellow
}

# Create Table
Write-Host "Step 3: Creating Table Storage..." -ForegroundColor Yellow
$storageContext = $storage.Context
$table = Get-AzStorageTable -Name "AutopilotCodes" -Context $storageContext -ErrorAction SilentlyContinue
if (-not $table) {
    $table = New-AzStorageTable -Name "AutopilotCodes" -Context $storageContext
    Write-Host "  Created: AutopilotCodes table" -ForegroundColor Green
} else {
    Write-Host "  Exists: AutopilotCodes table" -ForegroundColor Yellow
}
#endregion

#region Function App
Write-Host "Step 4: Creating Function App..." -ForegroundColor Yellow
$funcApp = Get-AzFunctionApp -ResourceGroupName $ResourceGroupName -Name $FunctionAppName -ErrorAction SilentlyContinue
if (-not $funcApp) {
    # Create App Service Plan (Consumption)
    $funcApp = New-AzFunctionApp -ResourceGroupName $ResourceGroupName `
        -Name $FunctionAppName `
        -Location $Location `
        -StorageAccountName $StorageAccountName `
        -Runtime PowerShell `
        -RuntimeVersion 7.4 `
        -FunctionsVersion 4 `
        -OSType Windows
    Write-Host "  Created: $FunctionAppName" -ForegroundColor Green
} else {
    Write-Host "  Exists: $FunctionAppName" -ForegroundColor Yellow
}

# Enable Managed Identity
Write-Host "Step 5: Enabling Managed Identity..." -ForegroundColor Yellow
Update-AzFunctionApp -ResourceGroupName $ResourceGroupName -Name $FunctionAppName -IdentityType SystemAssigned | Out-Null
$funcApp = Get-AzFunctionApp -ResourceGroupName $ResourceGroupName -Name $FunctionAppName
$identityId = $funcApp.IdentityPrincipalId
Write-Host "  Managed Identity: $identityId" -ForegroundColor Green
#endregion

#region Key Vault Access
Write-Host "Step 6: Granting Key Vault Access..." -ForegroundColor Yellow
try {
    Set-AzKeyVaultAccessPolicy -VaultName $KeyVaultName -ObjectId $identityId -PermissionsToSecrets Get -ErrorAction SilentlyContinue
    Write-Host "  Granted Key Vault access" -ForegroundColor Green
} catch {
    # Try RBAC instead
    New-AzRoleAssignment -ObjectId $identityId -RoleDefinitionName "Key Vault Secrets User" -Scope "/subscriptions/$((Get-AzContext).Subscription.Id)/resourceGroups/$ResourceGroupName/providers/Microsoft.KeyVault/vaults/$KeyVaultName" -ErrorAction SilentlyContinue
    Write-Host "  Granted Key Vault access (RBAC)" -ForegroundColor Green
}
#endregion

#region Deploy Function Code
Write-Host "Step 7: Deploying Function Code..." -ForegroundColor Yellow
$functionPath = Join-Path $PSScriptRoot "FunctionApp"
if (Test-Path $functionPath) {
    # Create a zip of the function app
    $zipPath = Join-Path $env:TEMP "functionapp.zip"
    Compress-Archive -Path "$functionPath\*" -DestinationPath $zipPath -Force
    
    # Deploy
    Publish-AzWebApp -ResourceGroupName $ResourceGroupName -Name $FunctionAppName -ArchivePath $zipPath -Force | Out-Null
    Write-Host "  Deployed function code" -ForegroundColor Green
    
    Remove-Item $zipPath -Force
} else {
    Write-Host "  Function code not found at: $functionPath" -ForegroundColor Red
}
#endregion

#region Get Function URL
Write-Host "Step 8: Getting Function URL..." -ForegroundColor Yellow
$funcKeys = Get-AzFunctionAppFunctionKey -ResourceGroupName $ResourceGroupName -Name $FunctionAppName -FunctionName "ValidateCode" -ErrorAction SilentlyContinue
if ($funcKeys) {
    $functionKey = $funcKeys.default
    $functionUrl = "https://$FunctionAppName.azurewebsites.net/api/ValidateCode?code=$functionKey"
} else {
    $functionUrl = "https://$FunctionAppName.azurewebsites.net/api/ValidateCode"
    Write-Host "  Note: Function key not available yet. Redeploy or get key from portal." -ForegroundColor Yellow
}
#endregion

#region Summary
Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  DEPLOYMENT COMPLETE" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Resources Created:" -ForegroundColor Cyan
Write-Host "  Resource Group:   $ResourceGroupName"
Write-Host "  Storage Account:  $StorageAccountName"
Write-Host "  Table:            AutopilotCodes"
Write-Host "  Function App:     $FunctionAppName"
Write-Host "  Managed Identity: $identityId"
Write-Host ""
Write-Host "Function URL:" -ForegroundColor Cyan
Write-Host "  $functionUrl"
Write-Host ""
Write-Host "Next Steps:" -ForegroundColor Yellow
Write-Host "  1. Create Logic App to generate codes (see LogicApp folder)"
Write-Host "  2. Configure Access Package in Entra ID"
Write-Host "  3. Update Get-WindowsAutopilotInfoCommunity with -CodeServiceUrl"
Write-Host ""
Write-Host "Test the function:" -ForegroundColor Yellow
Write-Host "  # First, add a test code to Table Storage"
Write-Host "  # Then: Invoke-RestMethod '$functionUrl&code=TESTCODE'"
#endregion

# Return the function URL for use in other scripts
return @{
    FunctionUrl = $functionUrl
    ResourceGroup = $ResourceGroupName
    StorageAccount = $StorageAccountName
    FunctionApp = $FunctionAppName
    ManagedIdentityId = $identityId
}
