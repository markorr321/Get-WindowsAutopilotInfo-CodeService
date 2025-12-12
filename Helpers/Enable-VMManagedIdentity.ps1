#Requires -Modules Az.Accounts, Az.Compute

<#
.SYNOPSIS
    Enables System-Assigned Managed Identity on an Azure VM.

.DESCRIPTION
    Enables a System-Assigned Managed Identity on the specified Azure VM.
    This is required for the VM to authenticate to Azure Key Vault.

.PARAMETER VMName
    The name of the Azure VM.

.PARAMETER ResourceGroupName
    The resource group containing the VM.

.EXAMPLE
    .\Enable-VMManagedIdentity.ps1 -VMName "MyVM" -ResourceGroupName "rg-vms"

.OUTPUTS
    PSCustomObject with VM name and Managed Identity Object ID
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$VMName,

    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName
)

# Ensure we're connected to Azure
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

Write-Host "=== Enabling Managed Identity on VM ===" -ForegroundColor Cyan

# Get the VM
$vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -ErrorAction SilentlyContinue

if (-not $vm) {
    Write-Error "VM '$VMName' not found in resource group '$ResourceGroupName'"
    return $null
}

# Check if Managed Identity is already enabled
if ($vm.Identity -and $vm.Identity.PrincipalId) {
    Write-Host "Managed Identity is already enabled on VM '$VMName'" -ForegroundColor Yellow
    Write-Host "  Object ID: $($vm.Identity.PrincipalId)" -ForegroundColor Green
    
    return [PSCustomObject]@{
        VMName     = $VMName
        ObjectId   = $vm.Identity.PrincipalId
        Status     = "AlreadyEnabled"
    }
}

# Enable System-Assigned Managed Identity
Write-Host "Enabling System-Assigned Managed Identity on VM: $VMName"
Write-Host "This may take a few minutes..." -ForegroundColor Yellow

$vm = Set-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -IdentityType SystemAssigned

# Get the updated VM to retrieve the Principal ID
$vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName

Write-Host "Successfully enabled Managed Identity" -ForegroundColor Green
Write-Host "  VM Name:   $VMName"
Write-Host "  Object ID: $($vm.Identity.PrincipalId)"

return [PSCustomObject]@{
    VMName     = $VMName
    ObjectId   = $vm.Identity.PrincipalId
    Status     = "Enabled"
}
