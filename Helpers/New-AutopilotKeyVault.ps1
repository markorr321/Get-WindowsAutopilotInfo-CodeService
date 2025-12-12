#Requires -Modules Az.Accounts, Az.KeyVault

<#
.SYNOPSIS
    Creates an Azure Key Vault for storing Autopilot credentials.

.DESCRIPTION
    Creates a new Azure Key Vault in the specified resource group and location.
    If the Key Vault already exists, it will be returned without modification.

.PARAMETER KeyVaultName
    The name for the Azure Key Vault (must be globally unique, 3-24 characters).

.PARAMETER ResourceGroupName
    The name of the resource group to create the Key Vault in.

.PARAMETER Location
    The Azure region for the Key Vault.

.PARAMETER Tags
    Optional hashtable of tags to apply to the Key Vault.

.EXAMPLE
    .\New-AutopilotKeyVault.ps1 -KeyVaultName "kv-autopilot-12345" -ResourceGroupName "rg-autopilot" -Location "eastus"

.OUTPUTS
    Microsoft.Azure.Commands.KeyVault.Models.PSKeyVault
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateLength(3, 24)]
    [string]$KeyVaultName,

    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$Location,

    [Parameter(Mandatory = $false)]
    [hashtable]$Tags = @{}
)

# Ensure we're connected to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

Write-Host "=== Creating Key Vault ===" -ForegroundColor Cyan

# Check if Key Vault already exists
$kv = Get-AzKeyVault -VaultName $KeyVaultName -ErrorAction SilentlyContinue

if ($kv) {
    Write-Host "Key Vault '$KeyVaultName' already exists in '$($kv.Location)'" -ForegroundColor Yellow
    return $kv
}

# Verify Resource Group exists
$rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue
if (-not $rg) {
    Write-Error "Resource Group '$ResourceGroupName' does not exist. Create it first using New-AutopilotResourceGroup.ps1"
    return $null
}

# Create the Key Vault
Write-Host "Creating Key Vault: $KeyVaultName in $Location"

try {
    $kv = New-AzKeyVault -Name $KeyVaultName -ResourceGroupName $ResourceGroupName -Location $Location -ErrorAction Stop
    
    if ($Tags.Count -gt 0) {
        Update-AzKeyVault -VaultName $KeyVaultName -ResourceGroupName $ResourceGroupName -Tag $Tags -ErrorAction SilentlyContinue
    }
    
    Write-Host "Successfully created Key Vault: $KeyVaultName" -ForegroundColor Green
    Write-Host "  Location:   $($kv.Location)"
    Write-Host "  ResourceId: $($kv.ResourceId)"
    Write-Host "  VaultUri:   $($kv.VaultUri)"
    
    return $kv
}
catch {
    Write-Error "Failed to create Key Vault: $_"
    return $null
}
