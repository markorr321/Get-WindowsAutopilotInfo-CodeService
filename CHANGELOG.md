# Changelog

## [Unreleased] - Managed Identity with Azure Key Vault Support

### Added
- **`-ManagedIdentity`** switch parameter - Enables authentication using Azure Managed Identity to retrieve secrets from Azure Key Vault
- **`-KeyVaultName`** parameter - Specifies the name of the Azure Key Vault containing the App Registration credentials
- **`-SecretName`** parameter - Specifies the name of the secret in Key Vault to retrieve

### Changed
- Added automatic installation of `Az.Accounts` and `Az.KeyVault` PowerShell modules when using Managed Identity with Key Vault
- Added Key Vault secret retrieval logic that supports two formats:
  - **Full credentials format**: `TenantId=xxx;AppId=xxx;AppSecret=xxx` (all values stored in single secret)
  - **AppSecret only**: Just the secret value (requires `-TenantId` and `-AppId` to be passed as parameters)

### Technical Details
- Uses `Connect-AzAccount -Identity` to authenticate to Azure using the Managed Identity
- Uses `Get-AzKeyVaultSecret` to retrieve the secret value from Key Vault
- Retrieved credentials are then used with the existing `Connect-ToGraph` function for Graph API authentication

---

## Usage Examples

### Prerequisites
1. Azure VM/Resource must have a system-assigned or user-assigned Managed Identity enabled
2. Key Vault Access Policy must grant the Managed Identity `Get` permission on secrets
3. App Registration must be configured with the required API permissions per the [OSDeploy Autopilot App Registration guide](https://www.osdeploy.com/guides/autopilot-app-registration)

### Option 1: Store all credentials in Key Vault
```powershell
# Secret value format: TenantId=your-tenant-id;AppId=your-app-id;AppSecret=your-secret
.\Get-WindowsAutopilotInfoCommunity.ps1 -Online -ManagedIdentity -KeyVaultName "MyKeyVault" -SecretName "AutopilotCredentials" -GroupTag "Enterprise"
```

### Option 2: Store only the AppSecret in Key Vault
```powershell
.\Get-WindowsAutopilotInfoCommunity.ps1 -Online -ManagedIdentity -KeyVaultName "MyKeyVault" -SecretName "AutopilotAppSecret" -TenantId "your-tenant-id" -AppId "your-app-id" -GroupTag "Enterprise"
```

---

## Files Modified
- `Get-WindowsAutopilotInfoCommunity.ps1`
  - Added parameters: `-ManagedIdentity`, `-KeyVaultName`, `-SecretName` (lines 143-145)
  - Added Az module installation logic (lines 181-193)
  - Added Key Vault retrieval logic (lines 2081-2103)
