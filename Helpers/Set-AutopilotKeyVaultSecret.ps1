#Requires -Modules Az.Accounts, Az.KeyVault

<#
.SYNOPSIS
    Stores Autopilot App Registration credentials in Azure Key Vault.

.DESCRIPTION
    Stores the TenantId, AppId, and AppSecret in a Key Vault secret
    using the format: TenantId=xxx;AppId=xxx;AppSecret=xxx

.PARAMETER KeyVaultName
    The name of the Azure Key Vault.

.PARAMETER SecretName
    The name of the secret to create.

.PARAMETER TenantId
    The Entra ID Tenant ID.

.PARAMETER AppId
    The App Registration Application (client) ID.

.PARAMETER AppSecret
    The App Registration client secret value.

.EXAMPLE
    .\Set-AutopilotKeyVaultSecret.ps1 -KeyVaultName "kv-autopilot-12345" -SecretName "AutopilotCredentials" -TenantId "xxx" -AppId "xxx" -AppSecret "xxx"

.EXAMPLE
    # Using output from New-AutopilotAppRegistration
    $app = .\New-AutopilotAppRegistration.ps1 -AppRegistrationName "Autopilot-App"
    .\Set-AutopilotKeyVaultSecret.ps1 -KeyVaultName "kv-autopilot-12345" -SecretName "AutopilotCredentials" -TenantId $app.TenantId -AppId $app.AppId -AppSecret $app.AppSecret
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,

    [Parameter(Mandatory = $false)]
    [string]$SecretName = "AutopilotCredentials",

    [Parameter(Mandatory = $true)]
    [string]$TenantId,

    [Parameter(Mandatory = $true)]
    [string]$AppId,

    [Parameter(Mandatory = $true)]
    [string]$AppSecret
)

# Ensure we're connected to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

Write-Host "=== Storing Credentials in Key Vault ===" -ForegroundColor Cyan

# Verify Key Vault exists
$kv = Get-AzKeyVault -VaultName $KeyVaultName -ErrorAction SilentlyContinue
if (-not $kv) {
    Write-Error "Key Vault '$KeyVaultName' does not exist. Create it first using New-AutopilotKeyVault.ps1"
    return $null
}

# Format the secret value
$secretValue = "TenantId=$TenantId;AppId=$AppId;AppSecret=$AppSecret"
$secureSecretValue = ConvertTo-SecureString -String $secretValue -AsPlainText -Force

# Store the secret
Write-Host "Storing secret: $SecretName in Key Vault: $KeyVaultName"
$secret = Set-AzKeyVaultSecret -VaultName $KeyVaultName -Name $SecretName -SecretValue $secureSecretValue

Write-Host "Successfully stored credentials in Key Vault" -ForegroundColor Green
Write-Host "  Secret Name: $SecretName"
Write-Host "  Secret Id:   $($secret.Id)"

return $secret
