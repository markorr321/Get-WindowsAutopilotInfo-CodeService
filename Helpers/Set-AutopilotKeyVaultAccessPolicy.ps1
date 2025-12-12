#Requires -Modules Az.Accounts, Az.KeyVault

<#
.SYNOPSIS
    Grants a Managed Identity access to retrieve secrets from Azure Key Vault.

.DESCRIPTION
    Configures the Key Vault access policy to allow a Managed Identity
    to get secrets. This is required for the Autopilot script to retrieve
    credentials using Managed Identity.

.PARAMETER KeyVaultName
    The name of the Azure Key Vault.

.PARAMETER ManagedIdentityObjectId
    The Object ID of the Managed Identity that needs access.
    This can be a VM's system-assigned identity or a user-assigned managed identity.

.PARAMETER VMName
    Alternative to ManagedIdentityObjectId. The name of the Azure VM to grant access to.
    The script will automatically retrieve the VM's Managed Identity Object ID.

.PARAMETER VMResourceGroupName
    Required when using VMName. The resource group containing the VM.

.EXAMPLE
    .\Set-AutopilotKeyVaultAccessPolicy.ps1 -KeyVaultName "kv-autopilot-12345" -ManagedIdentityObjectId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

.EXAMPLE
    .\Set-AutopilotKeyVaultAccessPolicy.ps1 -KeyVaultName "kv-autopilot-12345" -VMName "MyVM" -VMResourceGroupName "rg-vms"
#>

[CmdletBinding(DefaultParameterSetName = 'ObjectId')]
param(
    [Parameter(Mandatory = $true)]
    [string]$KeyVaultName,

    [Parameter(Mandatory = $true, ParameterSetName = 'ObjectId')]
    [string]$ManagedIdentityObjectId,

    [Parameter(Mandatory = $true, ParameterSetName = 'VM')]
    [string]$VMName,

    [Parameter(Mandatory = $true, ParameterSetName = 'VM')]
    [string]$VMResourceGroupName
)

# Ensure we're connected to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

Write-Host "=== Configuring Key Vault Access Policy ===" -ForegroundColor Cyan

# Verify Key Vault exists
$kv = Get-AzKeyVault -VaultName $KeyVaultName -ErrorAction SilentlyContinue
if (-not $kv) {
    Write-Error "Key Vault '$KeyVaultName' does not exist."
    return $null
}

# Get the Object ID
if ($PSCmdlet.ParameterSetName -eq 'VM') {
    Write-Host "Retrieving Managed Identity from VM: $VMName"
    $vm = Get-AzVM -ResourceGroupName $VMResourceGroupName -Name $VMName -ErrorAction SilentlyContinue
    
    if (-not $vm) {
        Write-Error "VM '$VMName' not found in resource group '$VMResourceGroupName'"
        return $null
    }
    
    if (-not $vm.Identity -or -not $vm.Identity.PrincipalId) {
        Write-Error "VM '$VMName' does not have a Managed Identity enabled. Enable it first with:"
        Write-Host "  Set-AzVM -ResourceGroupName '$VMResourceGroupName' -Name '$VMName' -IdentityType SystemAssigned" -ForegroundColor Yellow
        return $null
    }
    
    $ManagedIdentityObjectId = $vm.Identity.PrincipalId
    Write-Host "Found Managed Identity Object ID: $ManagedIdentityObjectId" -ForegroundColor Green
}

# Set the access policy
Write-Host "Granting 'Get' secret permission to: $ManagedIdentityObjectId"
Set-AzKeyVaultAccessPolicy -VaultName $KeyVaultName -ObjectId $ManagedIdentityObjectId -PermissionsToSecrets Get

Write-Host "Successfully configured Key Vault access policy" -ForegroundColor Green
Write-Host "  Key Vault:  $KeyVaultName"
Write-Host "  Object ID:  $ManagedIdentityObjectId"
Write-Host "  Permission: Get (Secrets)"

return [PSCustomObject]@{
    KeyVaultName = $KeyVaultName
    ObjectId     = $ManagedIdentityObjectId
    Permissions  = "Get"
}
