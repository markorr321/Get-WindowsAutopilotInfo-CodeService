#Requires -Modules Az.Accounts, Az.Resources

<#
.SYNOPSIS
    Creates an Azure Resource Group for Autopilot infrastructure.

.DESCRIPTION
    Creates a new Azure Resource Group in the specified location.
    If the resource group already exists, it will be returned without modification.

.PARAMETER ResourceGroupName
    The name of the resource group to create.

.PARAMETER Location
    The Azure region for the resource group (e.g., eastus, westus2, centralus).

.PARAMETER Tags
    Optional hashtable of tags to apply to the resource group.

.EXAMPLE
    .\New-AutopilotResourceGroup.ps1 -ResourceGroupName "rg-autopilot" -Location "eastus"

.EXAMPLE
    .\New-AutopilotResourceGroup.ps1 -ResourceGroupName "rg-autopilot" -Location "eastus" -Tags @{Environment="Production"; Project="Autopilot"}

.OUTPUTS
    Microsoft.Azure.Commands.ResourceManager.Cmdlets.SdkModels.PSResourceGroup
#>

[CmdletBinding()]
param(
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

Write-Host "=== Creating Resource Group ===" -ForegroundColor Cyan

# Check if Resource Group already exists
$rg = Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue

if ($rg) {
    Write-Host "Resource Group '$ResourceGroupName' already exists in '$($rg.Location)'" -ForegroundColor Yellow
    return $rg
}

# Create the Resource Group
Write-Host "Creating Resource Group: $ResourceGroupName in $Location"

$params = @{
    Name     = $ResourceGroupName
    Location = $Location
}

if ($Tags.Count -gt 0) {
    $params.Tag = $Tags
}

try {
    $rg = New-AzResourceGroup @params -ErrorAction Stop
    
    Write-Host "Successfully created Resource Group: $ResourceGroupName" -ForegroundColor Green
    Write-Host "  Location: $($rg.Location)"
    Write-Host "  ResourceId: $($rg.ResourceId)"
    
    return $rg
}
catch {
    Write-Error "Failed to create Resource Group: $_"
    Write-Host "`nPossible causes:" -ForegroundColor Yellow
    Write-Host "  - Your account doesn't have 'Contributor' or 'Owner' role on the subscription"
    Write-Host "  - The subscription ID may be incorrect"
    Write-Host "`nTo fix:" -ForegroundColor Yellow
    Write-Host "  1. Check your current subscription: Get-AzContext"
    Write-Host "  2. List available subscriptions: Get-AzSubscription"
    Write-Host "  3. Switch subscription: Set-AzContext -SubscriptionId '<SubscriptionId>'"
    Write-Host "  4. Or ask your Azure admin to grant you 'Contributor' role on the subscription"
    return $null
}
