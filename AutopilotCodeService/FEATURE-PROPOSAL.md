# Feature Proposal: Code Service Authentication

## Summary

Add support for just-in-time credential delivery using a code validation service. This enables organizations to issue short, single-use codes that users enter at OOBE to retrieve Autopilot registration credentials securely.

## Problem Statement

Current authentication methods for Autopilot registration require one of:
- **App credentials hardcoded** in scripts or passed as parameters (security risk)
- **User sign-in** which requires Entra authentication not supported at OOBE
- **Managed Identity** which requires the device to already be Azure-joined

Organizations need a way to provide temporary, auditable access to Autopilot registration without exposing long-lived credentials.

## Proposed Solution

Add two new parameters to `Get-WindowsAutopilotInfoCommunity`:

| Parameter | Description |
|-----------|-------------|
| `-Code` | Short code provided to the user (e.g., "7X9K2M") |
| `-CodeServiceUrl` | URL of the validation service endpoint |

### Usage

```powershell
Get-WindowsAutopilotInfoCommunity -Online -Code "7X9K2M" -CodeServiceUrl "https://yourfunction.azurewebsites.net/api/ValidateCode?code=functionkey" -Assign
```

### How It Works

1. User receives a short code via Teams, email, or other channel
2. User runs the script with `-Code` parameter
3. Script calls the Code Service URL with the code
4. Service validates the code and returns credentials (TenantId, AppId, AppSecret, GroupTag)
5. Script uses those credentials to register the device
6. Code is marked as used (single-use)

## Code Changes

### 1. Add Parameters (param block)

```powershell
[Parameter(Mandatory = $False, ParameterSetName = 'Online')] [String] $Code = "",
[Parameter(Mandatory = $False, ParameterSetName = 'Online')] [String] $CodeServiceUrl = "",
```

### 2. Add Validation Logic (Begin block, before other auth methods)

```powershell
# Retrieve credentials from Code Service
if ($Code -ne "" -and $CodeServiceUrl -ne "") {
    Write-Host "Validating code with Code Service..."
    try {
        $response = Invoke-RestMethod -Uri "$CodeServiceUrl&validationCode=$Code" -Method Get -ErrorAction Stop
        $TenantId = $response.TenantId
        $AppId = $response.AppId
        $AppSecret = $response.AppSecret
        if ($response.GroupTag -and $GroupTag -eq "") {
            $GroupTag = $response.GroupTag
        }
        Write-Host "Successfully retrieved credentials from Code Service" -ForegroundColor Green
    }
    catch {
        Write-Error "Failed to validate code: $_"
        Write-Host "The code may be invalid, expired, or already used." -ForegroundColor Red
        return
    }
}
```

## Expected API Response

The Code Service should return JSON:

```json
{
    "TenantId": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
    "AppId": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
    "AppSecret": "your-app-secret",
    "GroupTag": "Optional-GroupTag"
}
```

## Security Benefits

| Feature | Benefit |
|---------|---------|
| **Single-use codes** | Code cannot be reused after validation |
| **Time-limited** | Codes expire after configurable period (e.g., 1 hour) |
| **No stored credentials** | Credentials only returned at validation time |
| **Audit trail** | All code requests and validations are logged |
| **Governance** | Can integrate with Entra ID Access Packages for approval workflows |

## Reference Implementation

A complete reference implementation using Azure Functions and Table Storage is available at:
- [AutopilotCodeService](./AutopilotCodeService/) - Deployment scripts and Azure Function code

### Architecture

```
User Request → Access Package → Logic App → Generate Code → Table Storage
                                                ↓
                                         Teams Message
                                                ↓
Device at OOBE → Script with -Code → Azure Function → Validate → Return Credentials
```

## Backward Compatibility

This change is fully backward compatible:
- Both parameters default to empty strings
- Existing authentication methods continue to work unchanged
- Code Service is only invoked when both `-Code` and `-CodeServiceUrl` are provided

## Testing

Tested successfully with:
- Azure Function (PowerShell runtime 7.4)
- Azure Table Storage for code storage
- Windows 11 device at OOBE
- Device successfully registered to Autopilot using code-based authentication
