# Autopilot Azure Infrastructure Helpers

This folder contains modular PowerShell scripts to set up the Azure infrastructure required for `Get-WindowsAutopilotInfoCommunity.ps1` with Managed Identity and Key Vault authentication.

## Prerequisites

Install the required Azure PowerShell modules:

```powershell
Install-Module Az.Accounts -Force
Install-Module Az.Resources -Force
Install-Module Az.KeyVault -Force
Install-Module Az.Compute -Force
```

## Scripts

| Script | Description |
|--------|-------------|
| `New-AutopilotResourceGroup.ps1` | Creates an Azure Resource Group |
| `New-AutopilotAppRegistration.ps1` | Creates an Entra ID App Registration with client secret |
| `New-AutopilotKeyVault.ps1` | Creates an Azure Key Vault |
| `Set-AutopilotKeyVaultSecret.ps1` | Stores credentials in Key Vault |
| `Set-AutopilotKeyVaultAccessPolicy.ps1` | Grants Managed Identity access to Key Vault |
| `Enable-VMManagedIdentity.ps1` | Enables Managed Identity on an Azure VM |

## Quick Setup (Step by Step)

### Step 1: Create Resource Group

```powershell
.\New-AutopilotResourceGroup.ps1 -ResourceGroupName "rg-autopilot" -Location "eastus"
```

### Step 2: Create App Registration

```powershell
$app = .\New-AutopilotAppRegistration.ps1 -AppRegistrationName "Autopilot-Registration-App"
```

> **Important:** After running this, go to the Azure Portal and grant admin consent for the API permissions!

### Step 3: Create Key Vault

```powershell
.\New-AutopilotKeyVault.ps1 -KeyVaultName "kv-autopilot-12345" -ResourceGroupName "rg-autopilot" -Location "eastus"
```

### Step 4: Store Credentials in Key Vault

```powershell
.\Set-AutopilotKeyVaultSecret.ps1 `
    -KeyVaultName "kv-autopilot-12345" `
    -SecretName "AutopilotCredentials" `
    -TenantId $app.TenantId `
    -AppId $app.AppId `
    -AppSecret $app.AppSecret
```

### Step 5: Enable Managed Identity on VM

```powershell
$identity = .\Enable-VMManagedIdentity.ps1 -VMName "MyVM" -ResourceGroupName "rg-vms"
```

### Step 6: Grant Key Vault Access to VM

```powershell
.\Set-AutopilotKeyVaultAccessPolicy.ps1 `
    -KeyVaultName "kv-autopilot-12345" `
    -ManagedIdentityObjectId $identity.ObjectId
```

Or use the VM name directly:

```powershell
.\Set-AutopilotKeyVaultAccessPolicy.ps1 `
    -KeyVaultName "kv-autopilot-12345" `
    -VMName "MyVM" `
    -VMResourceGroupName "rg-vms"
```

## Usage

After setup, run the Autopilot script from the Azure VM:

```powershell
.\Get-WindowsAutopilotInfoCommunity.ps1 -Online -ManagedIdentity -KeyVaultName "kv-autopilot-12345" -SecretName "AutopilotCredentials" -GroupTag "Enterprise"
```

## All-in-One Setup

Alternatively, use the main setup script in the parent folder:

```powershell
..\Setup-AzureInfrastructure.ps1 `
    -ResourceGroupName "rg-autopilot" `
    -Location "eastus" `
    -KeyVaultName "kv-autopilot-12345" `
    -AppRegistrationName "Autopilot-Registration-App" `
    -SecretName "AutopilotCredentials" `
    -ManagedIdentityObjectId "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```
