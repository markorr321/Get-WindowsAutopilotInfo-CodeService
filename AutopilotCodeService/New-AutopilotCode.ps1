#Requires -Modules Az.Accounts, Az.Storage

<#
.SYNOPSIS
    Generates a new Autopilot registration code and stores it in Table Storage.

.DESCRIPTION
    Creates a 6-character code that can be used with Get-WindowsAutopilotInfoCommunity -Code parameter.
    The code is stored in Azure Table Storage along with the credentials.

.PARAMETER StorageAccountName
    Name of the Azure Storage Account containing the AutopilotCodes table.

.PARAMETER ResourceGroupName
    Resource group containing the Storage Account.

.PARAMETER TenantId
    The Entra ID Tenant ID for Autopilot registration.

.PARAMETER AppId
    The App Registration Application ID.

.PARAMETER AppSecret
    The App Registration client secret.

.PARAMETER GroupTag
    Optional GroupTag to include with the code.

.PARAMETER ExpiresInHours
    How many hours until the code expires. Default is 1 hour.

.PARAMETER RequestedBy
    Email or name of the user requesting the code (for audit purposes).

.EXAMPLE
    .\New-AutopilotCode.ps1 -StorageAccountName "stautopilotcodes" -ResourceGroupName "rg-autopilot-code" -TenantId "51eb883f-..." -AppId "f61cca7f-..." -AppSecret "chQ8Q~..." -GroupTag "O365" -RequestedBy "user@domain.com"

.OUTPUTS
    The generated 6-character code
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$StorageAccountName,

    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory = $true)]
    [string]$TenantId,

    [Parameter(Mandatory = $true)]
    [string]$AppId,

    [Parameter(Mandatory = $true)]
    [string]$AppSecret,

    [Parameter(Mandatory = $false)]
    [string]$GroupTag = "",

    [Parameter(Mandatory = $false)]
    [int]$ExpiresInHours = 1,

    [Parameter(Mandatory = $false)]
    [string]$RequestedBy = ""
)

# Connect to Azure if needed
$context = Get-AzContext
if (-not $context) {
    Write-Host "Connecting to Azure..." -ForegroundColor Cyan
    Connect-AzAccount
}

# Generate a 6-character code
function New-RandomCode {
    $chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # Removed confusing chars like 0/O, 1/I
    $code = ""
    for ($i = 0; $i -lt 6; $i++) {
        $code += $chars[(Get-Random -Maximum $chars.Length)]
    }
    return $code
}

$code = New-RandomCode
$expires = (Get-Date).AddHours($ExpiresInHours).ToUniversalTime().ToString("o")

Write-Host "Generating Autopilot Code..." -ForegroundColor Cyan

# Get Storage Account
$storage = Get-AzStorageAccount -ResourceGroupName $ResourceGroupName -Name $StorageAccountName -ErrorAction Stop
$storageContext = $storage.Context

# Get or create table
$table = Get-AzStorageTable -Name "AutopilotCodes" -Context $storageContext -ErrorAction SilentlyContinue
if (-not $table) {
    $table = New-AzStorageTable -Name "AutopilotCodes" -Context $storageContext
}

# Create the entity
$entity = @{
    PartitionKey = "codes"
    RowKey       = $code
    TenantId     = $TenantId
    AppId        = $AppId
    AppSecret    = $AppSecret
    GroupTag     = $GroupTag
    Expires      = $expires
    Used         = $false
    UsedAt       = ""
    RequestedBy  = $RequestedBy
    CreatedAt    = (Get-Date).ToUniversalTime().ToString("o")
}

# Add to table
Add-AzTableRow -Table $table.CloudTable -PartitionKey $entity.PartitionKey -RowKey $entity.RowKey -Property @{
    TenantId    = $entity.TenantId
    AppId       = $entity.AppId
    AppSecret   = $entity.AppSecret
    GroupTag    = $entity.GroupTag
    Expires     = $entity.Expires
    Used        = $entity.Used
    UsedAt      = $entity.UsedAt
    RequestedBy = $entity.RequestedBy
    CreatedAt   = $entity.CreatedAt
} | Out-Null

Write-Host ""
Write-Host "========================================" -ForegroundColor Green
Write-Host "  CODE GENERATED SUCCESSFULLY" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green
Write-Host ""
Write-Host "Code:        $code" -ForegroundColor Yellow
Write-Host "Expires:     $expires"
Write-Host "GroupTag:    $GroupTag"
Write-Host "RequestedBy: $RequestedBy"
Write-Host ""
Write-Host "User Command:" -ForegroundColor Cyan
Write-Host "Get-WindowsAutopilotInfoCommunity -Online -Code '$code' -CodeServiceUrl 'YOUR_FUNCTION_URL'" -ForegroundColor White
Write-Host ""

return $code
