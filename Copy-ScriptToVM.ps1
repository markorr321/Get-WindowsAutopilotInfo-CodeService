#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Copies the Autopilot join script to a Hyper-V VM by mounting its VHDX.

.PARAMETER VMName
    The name of the Hyper-V VM.

.EXAMPLE
    .\Copy-ScriptToVM.ps1 -VMName "MHO-24H2-1212-7358"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$VMName = "MHO-24H2-1212-7358"
)

$ScriptToInject = @'
Set-ExecutionPolicy Bypass -Force

# Autopilot Registration Helper
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Autopilot Device Registration" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# Install required modules
Write-Host "Installing required modules..." -ForegroundColor Yellow
Install-PackageProvider -Name NuGet -Force -ErrorAction SilentlyContinue | Out-Null
Install-Module Az.Accounts -Force -ErrorAction SilentlyContinue
Install-Module Az.KeyVault -Force -ErrorAction SilentlyContinue

# Install the Autopilot script
Write-Host "Installing Get-WindowsAutopilotInfoCommunity..." -ForegroundColor Yellow
Install-Script -Name Get-WindowsAutopilotInfoCommunity -Force -ErrorAction SilentlyContinue

# Authenticate to Azure
Write-Host ""
Write-Host "Please sign in to Azure..." -ForegroundColor Cyan
Connect-AzAccount

# Retrieve credentials from Key Vault
Write-Host ""
Write-Host "Retrieving credentials from Key Vault..." -ForegroundColor Yellow
$secret = Get-AzKeyVaultSecret -VaultName "kv-autopilot-yourname" -Name "AutopilotCredentials" -AsPlainText

# Parse the secret (format: TenantId=xxx;AppId=xxx;AppSecret=xxx)
$parts = $secret -split ";"
$TenantId = ($parts | Where-Object { $_ -match "^TenantId=" }) -replace "TenantId=", ""
$AppId = ($parts | Where-Object { $_ -match "^AppId=" }) -replace "AppId=", ""
$AppSecret = ($parts | Where-Object { $_ -match "^AppSecret=" }) -replace "AppSecret=", ""

Write-Host "Credentials retrieved successfully!" -ForegroundColor Green

# Prompt for GroupTag
Write-Host ""
Write-Host "Enter a GroupTag (or press Enter to skip):" -ForegroundColor Yellow
$GroupTag = Read-Host "GroupTag"

# Build parameters
$params = @{
    Online    = $true
    TenantId  = $TenantId
    AppId     = $AppId
    AppSecret = $AppSecret
    Assign    = $true
}

if ($GroupTag -ne '') {
    $params.GroupTag = $GroupTag
    Write-Host "Using GroupTag: $GroupTag" -ForegroundColor Green
} else {
    Write-Host "No GroupTag specified - skipping" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Starting Autopilot registration..." -ForegroundColor Cyan
Write-Host ""

# Show the command being run
Write-Host "Running command:" -ForegroundColor Magenta
if ($GroupTag -ne '') {
    Write-Host "Get-WindowsAutopilotInfoCommunity -Online -TenantId '$TenantId' -AppId '$AppId' -AppSecret '***' -GroupTag '$GroupTag' -Assign" -ForegroundColor White
} else {
    Write-Host "Get-WindowsAutopilotInfoCommunity -Online -TenantId '$TenantId' -AppId '$AppId' -AppSecret '***' -Assign" -ForegroundColor White
}
Write-Host ""

# Run the Autopilot registration script
Get-WindowsAutopilotInfoCommunity @params
'@

Write-Host "=== Copy Script to Hyper-V VM ===" -ForegroundColor Cyan

# Step 1: Check if VM exists
$vm = Get-VM -Name $VMName -ErrorAction SilentlyContinue
if (-not $vm) {
    Write-Error "VM '$VMName' not found"
    exit 1
}

# Step 2: Get VHDX path
$vhdPath = (Get-VMHardDiskDrive -VMName $VMName | Select-Object -First 1).Path
if (-not $vhdPath) {
    Write-Error "Could not find VHDX for VM '$VMName'"
    exit 1
}
Write-Host "VHDX Path: $vhdPath" -ForegroundColor Yellow

# Step 3: Stop VM if running
if ($vm.State -eq 'Running') {
    Write-Host "Stopping VM..." -ForegroundColor Yellow
    Stop-VM -Name $VMName -Force
    Start-Sleep -Seconds 5
}

# Step 4: Mount VHDX
Write-Host "Mounting VHDX..." -ForegroundColor Yellow
$mountResult = Mount-VHD -Path $vhdPath -Passthru
$diskNumber = $mountResult.DiskNumber

# Step 5: Find the Windows partition (largest partition with a drive letter)
Start-Sleep -Seconds 2
$partition = Get-Partition -DiskNumber $diskNumber | Where-Object { $_.DriveLetter -and $_.Size -gt 10GB } | Select-Object -First 1

if (-not $partition) {
    # Try to assign a drive letter
    $partition = Get-Partition -DiskNumber $diskNumber | Where-Object { $_.Size -gt 10GB } | Select-Object -First 1
    if ($partition) {
        $partition | Add-PartitionAccessPath -AccessPath "T:" -ErrorAction SilentlyContinue
        $driveLetter = "T"
    } else {
        Write-Error "Could not find Windows partition"
        Dismount-VHD -Path $vhdPath
        exit 1
    }
} else {
    $driveLetter = $partition.DriveLetter
}

Write-Host "Mounted to drive: $driveLetter`:" -ForegroundColor Green

# Step 6: Write the script
$scriptPath = "$driveLetter`:\Test-AutopilotJoin.ps1"
Write-Host "Writing script to: $scriptPath" -ForegroundColor Yellow
$ScriptToInject | Out-File -FilePath $scriptPath -Encoding UTF8 -Force

# Verify
if (Test-Path $scriptPath) {
    Write-Host "Script copied successfully!" -ForegroundColor Green
} else {
    Write-Error "Failed to copy script"
}

# Step 7: Dismount VHDX
Write-Host "Dismounting VHDX..." -ForegroundColor Yellow
Dismount-VHD -Path $vhdPath

# Step 8: Start VM
Write-Host "Starting VM..." -ForegroundColor Yellow
Start-VM -Name $VMName

Write-Host "`n=== DONE ===" -ForegroundColor Green
Write-Host "On the VM, press Shift+F10 and run:" -ForegroundColor Cyan
Write-Host "  powershell C:\Test-AutopilotJoin.ps1" -ForegroundColor White
