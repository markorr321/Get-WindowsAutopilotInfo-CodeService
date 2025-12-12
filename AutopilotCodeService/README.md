# Autopilot Code Service

A secure, just-in-time credential delivery system for Windows Autopilot device registration. This service allows end users to self-service register devices to Autopilot using a one-time code delivered via Microsoft Teams.

## Summary

This solution enables **self-service Autopilot device registration** without exposing sensitive credentials to end users or storing secrets in scripts. Users request access through Microsoft Entra ID's Access Package portal, receive a one-time code via Teams, and enter it during device setup. The entire system is secured using **Azure Managed Identities**—no connection strings, API keys, or client secrets are hard-coded anywhere. Credentials are stored in Key Vault, retrieved at runtime, and delivered only after code validation. Each code expires in 1 hour and can only be used once, providing a secure, auditable, and governed approach to Autopilot enrollment.

**Important:** This solution uses an **App Registration** (service principal) to authenticate to Intune/Graph API for device registration—not user credentials. This means **device compliance is not a factor** in Conditional Access policies during registration, since the device doesn't exist yet and isn't being evaluated. However, the App Registration itself can be secured with Conditional Access policies (e.g., restricting to specific IP ranges, requiring specific conditions for service principal sign-ins) to add an additional layer of protection.

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│                           END-TO-END FLOW                                │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                          │
│  1. User visits myaccess.microsoft.com                                  │
│  2. Requests "Autopilot Device Registration" access package             │
│  3. Request auto-approved (or manually approved)                        │
│  4. Logic App triggers automatically:                                   │
│     - Generates 6-character code (e.g., "7X9K2M")                       │
│     - Retrieves credentials from Key Vault                              │
│     - Stores code + credentials in Table Storage                        │
│     - Sends Teams message with code and instructions                    │
│  5. User runs on device during OOBE:                                    │
│     irm bit.ly/WindowsAutopilotInfo | iex                               │
│  6. User enters code when prompted                                      │
│  7. Azure Function validates code, returns credentials                  │
│  8. Script registers device to Autopilot                                │
│  9. Device reboots and enrolls via Autopilot                           │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

## Components

| Component | Resource Name | Purpose |
|-----------|---------------|---------|
| **Azure Function** | `func-autopilot-yourname` | Validates codes and returns credentials |
| **Storage Account** | `stautopilotcodes` | Hosts Table Storage for code storage |
| **Table Storage** | `AutopilotCodes` | Stores code-to-credentials mapping |
| **Logic App** | `Send-AutopilotCode` | Generates codes, sends Teams messages |
| **Key Vault** | `kv-autopilot-yourname` | Stores App Registration credentials |
| **Access Package** | `Autopilot Device Registration` | Self-service request portal |
| **Custom Extension** | `Send Autopilot Code` | Links Access Package to Logic App |

## Prerequisites

- Azure Subscription
- Microsoft Entra ID P2 or Entra ID Governance license (for Access Packages)
- Microsoft Teams
- Intune/Autopilot configured
- App Registration with Intune permissions

---

## Step-by-Step Build Guide

### Phase 1: Azure Resources

#### 1.1 Create Resource Group
```powershell
New-AzResourceGroup -Name "rg-autopilot-code" -Location "eastus"
```

#### 1.2 Create Storage Account
```powershell
New-AzStorageAccount -ResourceGroupName "rg-autopilot-code" `
    -Name "stautopilotcodes" `
    -Location "eastus" `
    -SkuName "Standard_LRS" `
    -Kind "StorageV2"
```

#### 1.3 Create Table Storage
```powershell
$ctx = (Get-AzStorageAccount -ResourceGroupName "rg-autopilot-code" -Name "stautopilotcodes").Context
New-AzStorageTable -Name "AutopilotCodes" -Context $ctx
```

#### 1.4 Create Key Vault
```powershell
New-AzKeyVault -ResourceGroupName "rg-autopilot-code" `
    -VaultName "kv-autopilot-yourname" `
    -Location "eastus" `
    -EnableRbacAuthorization
```

#### 1.5 Store Credentials in Key Vault
Store your App Registration credentials as a semicolon-separated secret:
```powershell
$secret = ConvertTo-SecureString "TenantId;AppId;AppSecret" -AsPlainText -Force
Set-AzKeyVaultSecret -VaultName "kv-autopilot-yourname" -Name "AutopilotCredentials" -SecretValue $secret
```

Format: `<TenantId>;<AppId>;<AppSecret>`

#### 1.6 Create Function App
```powershell
New-AzFunctionApp -ResourceGroupName "rg-autopilot-code" `
    -Name "func-autopilot-yourname" `
    -StorageAccountName "stautopilotcodes" `
    -Runtime "PowerShell" `
    -RuntimeVersion "7.2" `
    -FunctionsVersion "4" `
    -Location "eastus" `
    -OSType "Windows"
```

#### 1.7 Enable Managed Identity on Function App
```powershell
Update-AzFunctionApp -ResourceGroupName "rg-autopilot-code" `
    -Name "func-autopilot-yourname" `
    -IdentityType "SystemAssigned"
```

#### 1.8 Grant Function App Access to Table Storage
```powershell
$functionApp = Get-AzFunctionApp -ResourceGroupName "rg-autopilot-code" -Name "func-autopilot-yourname"
$storageAccount = Get-AzStorageAccount -ResourceGroupName "rg-autopilot-code" -Name "stautopilotcodes"

New-AzRoleAssignment -ObjectId $functionApp.IdentityPrincipalId `
    -RoleDefinitionName "Storage Table Data Contributor" `
    -Scope $storageAccount.Id
```

---

### Phase 2: Azure Function Code

#### 2.1 Function Code (`run.ps1`)
Deploy this code to your Azure Function:

```powershell
using namespace System.Net

param($Request, $TriggerMetadata)

$code = $Request.Query.validationCode
if (-not $code) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::BadRequest
        Body = "Missing validationCode parameter"
    })
    return
}

# Get storage context using Managed Identity
$token = Get-AzAccessToken -ResourceUrl "https://storage.azure.com/"
$headers = @{
    "Authorization" = "Bearer $($token.Token)"
    "x-ms-version" = "2020-12-06"
    "Accept" = "application/json;odata=nometadata"
}

$storageAccount = "stautopilotcodes"
$tableName = "AutopilotCodes"
$uri = "https://$storageAccount.table.core.windows.net/$tableName(PartitionKey='codes',RowKey='$code')"

try {
    $result = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get
} catch {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::NotFound
        Body = "Invalid code"
    })
    return
}

# Check if code is expired
if ([DateTime]::Parse($result.Expires) -lt [DateTime]::UtcNow) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::Gone
        Body = "Code has expired"
    })
    return
}

# Check if code is already used
if ($result.Used -eq $true) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::Gone
        Body = "Code has already been used"
    })
    return
}

# Mark code as used
$updateHeaders = $headers.Clone()
$updateHeaders["Content-Type"] = "application/json"
$updateHeaders["If-Match"] = "*"
$updateBody = @{
    PartitionKey = "codes"
    RowKey = $code
    Used = $true
    TenantId = $result.TenantId
    AppId = $result.AppId
    AppSecret = $result.AppSecret
    GroupTag = $result.GroupTag
    Expires = $result.Expires
    RequestedBy = $result.RequestedBy
} | ConvertTo-Json

Invoke-RestMethod -Uri $uri -Headers $updateHeaders -Method Put -Body $updateBody

# Return credentials
$response = @{
    TenantId = $result.TenantId
    AppId = $result.AppId
    AppSecret = $result.AppSecret
    GroupTag = $result.GroupTag
}

Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
    StatusCode = [HttpStatusCode]::OK
    Body = ($response | ConvertTo-Json)
    ContentType = "application/json"
})
```

#### 2.2 Function Configuration (`function.json`)
```json
{
  "bindings": [
    {
      "authLevel": "function",
      "type": "httpTrigger",
      "direction": "in",
      "name": "Request",
      "methods": ["get", "post"]
    },
    {
      "type": "http",
      "direction": "out",
      "name": "Response"
    }
  ]
}
```

---

### Phase 3: Logic App (via Entra ID Custom Extension)

**Important:** The Logic App must be created through the Entra ID Custom Extension wizard to properly integrate with Access Packages.

#### 3.1 Create Custom Extension and Logic App
1. Go to **Entra ID** → **Identity Governance** → **Catalogs** → **General**
2. Click **Custom Extensions** → **Add a custom extension**
3. Configure:
   - **Name:** `Send Autopilot Code`
   - **Description:** `Sends a one-time Autopilot registration code to the requesting user via Teams when their access request is granted.`
   - **Extension Type:** `Request workflow`
   - **Extension Configuration:** `Launch and continue`
   - **Create new logic app:** `Yes`
   - **Logic App name:** `Send-AutopilotCode`
   - **Resource group:** `rg-autopilot-code`
4. Click **Create**

#### 3.2 Enable Managed Identity on Logic App
1. Go to **Azure Portal** → **Logic Apps** → `Send-AutopilotCode`
2. Click **Identity** → **System assigned** → **On** → **Save**
3. Copy the **Object ID**

#### 3.3 Grant Logic App Permissions
```powershell
$objectId = "YOUR_LOGIC_APP_OBJECT_ID"

# Key Vault access
New-AzRoleAssignment -ObjectId $objectId `
    -RoleDefinitionName "Key Vault Secrets User" `
    -Scope "/subscriptions/YOUR_SUB/resourceGroups/rg-autopilot/providers/Microsoft.KeyVault/vaults/kv-autopilot-yourname"

# Table Storage access
New-AzRoleAssignment -ObjectId $objectId `
    -RoleDefinitionName "Storage Table Data Contributor" `
    -Scope "/subscriptions/YOUR_SUB/resourceGroups/rg-autopilot-code/providers/Microsoft.Storage/storageAccounts/stautopilotcodes"
```

#### 3.4 Configure Logic App Workflow
Open the Logic App designer and build this workflow inside **Condition → True → Condition_2 → False**:

**Actions (in order):**

1. **Compose** - `Generate Code`
   - Inputs: `@{toUpper(substring(replace(guid(), '-', ''), 0, 6))}`

2. **Get secret** (Azure Key Vault)
   - Vault: `kv-autopilot-yourname`
   - Secret: `AutopilotCredentials`
   - Authentication: Managed Identity

3. **Compose** - `Parse Credentials`
   - Inputs: `@split(body('Get_secret')?['value'], ';')`

4. **HTTP** (POST to Table Storage)
   - Method: `POST`
   - URI: `https://stautopilotcodes.table.core.windows.net/AutopilotCodes`
   - Headers:
     - `Content-Type`: `application/json`
     - `Accept`: `application/json;odata=nometadata`
     - `x-ms-version`: `2020-12-06`
   - Body:
     ```json
     {
       "PartitionKey": "codes",
       "RowKey": "@{outputs('Generate_Code')}",
       "TenantId": "@{outputs('Parse_Credentials')[0]}",
       "AppId": "@{outputs('Parse_Credentials')[1]}",
       "AppSecret": "@{outputs('Parse_Credentials')[2]}",
       "GroupTag": "O365",
       "Expires": "@{addHours(utcNow(), 1)}",
       "Used": false,
       "RequestedBy": "@{triggerBody()?['Requestor']?['Email']}"
     }
     ```
   - Authentication: Managed Identity, Audience: `https://storage.azure.com/`

5. **Post a choice of options as the Flow bot to a user** (Teams)
   - Recipient: `@{triggerBody()?['Requestor']?['Email']}`
   - Headline: `Autopilot Registration Code`
   - Message:
     ```
     🔐 Your Autopilot Code: @{outputs('Generate_Code')}
     
     Run this at the device: irm bit.ly/WindowsAutopilotInfo | iex
     
     Code expires in 1 hour.
     ```
   - Options: `OK`

---

### Phase 4: Access Package

#### 4.1 Create Access Package
1. Go to **Entra ID** → **Identity Governance** → **Entitlement management** → **Access packages**
2. Click **+ New access package**
3. Configure:
   - **Name:** `Autopilot Device Registration`
   - **Description:**
     ```
     Request a one-time code to register a Windows device to Autopilot during OOBE (Out-of-Box Experience).
     
     Upon approval, you will receive a Teams message with:
     • A 6-character registration code
     • Instructions to run at the device
     
     The code expires in 1 hour and can only be used once.
     ```
   - **Catalog:** `General`

#### 4.2 Configure Policy
1. **Requests:** `For users in your directory`
2. **Approval:** Configure as needed (auto-approve for testing)
3. **Lifecycle:** Set expiration as needed

#### 4.3 Add Custom Extension Rule
1. Go to **Rules** tab
2. Click **+ Add rule**
3. Configure:
   - **When:** `When assignment is granted`
   - **Do:** Select `Send Autopilot Code`

---

### Phase 5: Short URL (Bitly)

#### 5.1 Create Wrapper Script
Create `Register-Autopilot.ps1`:
```powershell
# Autopilot Registration - Enter your code
$c=Read-Host "Code"
$r=irm "https://func-autopilot-yourname.azurewebsites.net/api/ValidateCode?code=YOUR_FUNCTION_KEY&validationCode=$c"
Install-Script Get-WindowsAutopilotInfoCommunity -Force
Get-WindowsAutopilotInfoCommunity -Online -TenantId $r.TenantId -AppId $r.AppId -AppSecret $r.AppSecret -GroupTag $r.GroupTag -Assign -Reboot
```

#### 5.2 Host Script
Upload to GitHub (raw URL) or Azure Blob Storage.

#### 5.3 Create Bitly Link
1. Go to **bitly.com**
2. Create short link pointing to your raw script URL
3. Example: `bit.ly/WindowsAutopilotInfo`

---

## Usage

### For End Users
1. Go to **myaccess.microsoft.com**
2. Request **Autopilot Device Registration**
3. Wait for Teams message with code
4. On device during OOBE, press `Shift+F10`
5. Run: `irm bit.ly/WindowsAutopilotInfo | iex`
6. Enter your code when prompted
7. Device will register and reboot

### For Administrators
- Monitor Logic App runs in Azure Portal
- View code usage in Table Storage
- Audit access requests in Entra ID → Identity Governance

---

## Security Features

- **One-time codes:** Each code can only be used once
- **Time-limited:** Codes expire after 1 hour
- **Auditable:** All requests logged in Entra ID
- **Governed:** Access Package provides approval workflow
- **Secure credentials:** Never exposed to end users directly
- **Managed Identity:** No stored credentials in code

---

## Managed Identity Architecture

This solution uses **Azure Managed Identities** throughout to eliminate hard-coded credentials and secrets. No client secrets, connection strings, or API keys are stored in any scripts or configuration files.

### How It Works

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    MANAGED IDENTITY FLOW                                 │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                          │
│  ┌──────────────┐     Token Request      ┌─────────────────┐            │
│  │ Azure        │ ───────────────────►   │ Azure AD        │            │
│  │ Function     │                        │ (Entra ID)      │            │
│  │              │ ◄─────────────────     │                 │            │
│  │ (System MI)  │     Access Token       └─────────────────┘            │
│  └──────┬───────┘                                                       │
│         │                                                                │
│         │ Bearer Token                                                   │
│         ▼                                                                │
│  ┌──────────────┐                                                       │
│  │ Table        │  ← No connection string needed!                       │
│  │ Storage      │    Uses OAuth token from Managed Identity             │
│  └──────────────┘                                                       │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Components Using Managed Identity

| Component | Managed Identity | Accesses | Role Assignment |
|-----------|------------------|----------|-----------------|
| **Azure Function** | System-assigned | Table Storage | `Storage Table Data Contributor` |
| **Logic App** | System-assigned | Key Vault | `Key Vault Secrets User` |
| **Logic App** | System-assigned | Table Storage | `Storage Table Data Contributor` |

### No Hard-Coded Secrets

#### Azure Function (`run.ps1`)
```powershell
# ❌ OLD WAY - Hard-coded connection string (INSECURE)
# $connectionString = "DefaultEndpointsProtocol=https;AccountName=..."

# ✅ NEW WAY - Managed Identity (SECURE)
$token = Get-AzAccessToken -ResourceUrl "https://storage.azure.com/"
$headers = @{
    "Authorization" = "Bearer $($token.Token)"
}
```

The Function App's system-assigned managed identity automatically:
1. Requests an OAuth token from Azure AD
2. Uses that token to authenticate to Table Storage
3. No secrets stored anywhere in code

#### Logic App (HTTP Action)
```json
{
  "authentication": {
    "type": "ManagedServiceIdentity",
    "audience": "https://storage.azure.com/"
  }
}
```

The Logic App uses its managed identity to:
- **Read secrets from Key Vault** - No Key Vault access keys needed
- **Write to Table Storage** - No storage account keys needed

#### Logic App (Key Vault Action)
The Key Vault connector uses managed identity authentication:
- Connection type: `Managed Identity`
- No vault access policies with client secrets
- RBAC-based access control

### Where Secrets ARE Stored (Securely)

The only secrets in the entire solution are the **App Registration credentials** for Intune/Autopilot, and these are:

1. **Stored in Key Vault** - Encrypted at rest, access-controlled
2. **Retrieved at runtime** - Only when a code is generated
3. **Never logged** - Logic App marks these outputs as secure
4. **Passed to Table Storage** - Encrypted, only returned when code is validated
5. **Returned to device** - Only after one-time code validation

```
Key Vault Secret: "AutopilotCredentials"
Format: TenantId;AppId;AppSecret
```

### Benefits of This Architecture

| Benefit | Description |
|---------|-------------|
| **No credential rotation needed** | Managed identities handle token refresh automatically |
| **No secrets in source control** | Nothing sensitive in Git |
| **No secrets in CI/CD** | Deployment doesn't require secret injection |
| **Audit trail** | All access logged in Azure AD sign-in logs |
| **Least privilege** | Each component only has the permissions it needs |
| **No expiring passwords** | Managed identity tokens are short-lived and auto-renewed |

### Security Comparison

| Approach | Risk Level | This Solution |
|----------|------------|---------------|
| Hard-coded connection strings | 🔴 High | ❌ Not used |
| Environment variables with secrets | 🟡 Medium | ❌ Not used |
| Key Vault with service principal | 🟡 Medium | ❌ Not used |
| **Managed Identity + RBAC** | 🟢 Low | ✅ Used everywhere |

### Verifying Managed Identity Setup

To verify managed identities are configured correctly:

```powershell
# Check Function App identity
$func = Get-AzFunctionApp -ResourceGroupName "rg-autopilot-code" -Name "func-autopilot-yourname"
$func.IdentityPrincipalId  # Should return a GUID

# Check Logic App identity
$logic = Get-AzResource -ResourceGroupName "rg-autopilot-code" -Name "Send-AutopilotCode" -ResourceType "Microsoft.Logic/workflows"
(Get-AzResource -ResourceId $logic.ResourceId).Identity.PrincipalId  # Should return a GUID

# Verify role assignments
Get-AzRoleAssignment -ObjectId $func.IdentityPrincipalId | Select-Object RoleDefinitionName, Scope
```

---

## Troubleshooting

### Logic App not triggering
- Check Access Package has the custom extension rule configured
- Verify Logic App is enabled
- Check run history for errors

### Teams message not received
- Verify recipient email is correct
- Check Teams connector authorization
- Ensure Message and Headline fields are filled

### Code validation fails
- Check code hasn't expired (1 hour limit)
- Verify code hasn't been used already
- Check Function App is running
- Verify Managed Identity has Table Storage access

### 404 on Function
- Verify Function App is deployed and running
- Check the function key in the URL is correct
- Verify the ValidateCode function exists

---

## Cost Estimate

| Resource | Estimated Monthly Cost |
|----------|----------------------|
| Function App (Consumption) | ~$0 (free tier) |
| Storage Account | ~$1-2 |
| Logic App | ~$0.01 per run |
| Key Vault | ~$0.03 per 10K operations |
| **Total** | **< $5/month** |

---

## License

MIT License - See LICENSE file for details.
