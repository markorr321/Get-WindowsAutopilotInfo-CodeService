using namespace System.Net

param($Request, $TriggerMetadata)

# Azure Function to validate Autopilot registration codes
# Returns credentials if code is valid and unused

$code = $Request.Query.code
if (-not $code) {
    $code = $Request.Body.code
}

if (-not $code) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::BadRequest
        Body = @{ error = "Missing 'code' parameter" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

# Get Table Storage connection
$storageAccount = $env:AzureWebJobsStorage
$tableName = "AutopilotCodes"

# Connect to Table Storage
$storageContext = New-AzStorageContext -ConnectionString $storageAccount
$table = Get-AzStorageTable -Name $tableName -Context $storageContext -ErrorAction SilentlyContinue

if (-not $table) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::InternalServerError
        Body = @{ error = "Table storage not configured" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

# Look up the code
try {
    $cloudTable = $table.CloudTable
    $filter = [Microsoft.Azure.Cosmos.Table.TableQuery]::GenerateFilterCondition("RowKey", [Microsoft.Azure.Cosmos.Table.QueryComparisons]::Equal, $code.ToUpper())
    $query = New-Object Microsoft.Azure.Cosmos.Table.TableQuery
    $query.FilterString = $filter
    $result = $cloudTable.ExecuteQuery($query) | Select-Object -First 1
}
catch {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::InternalServerError
        Body = @{ error = "Failed to query table: $_" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

if (-not $result) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::NotFound
        Body = @{ error = "Invalid code" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

# Check if already used
if ($result.Used -eq $true) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::Gone
        Body = @{ error = "Code has already been used" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

# Check if expired
$expires = [DateTime]::Parse($result.Expires)
if ($expires -lt [DateTime]::UtcNow) {
    Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
        StatusCode = [HttpStatusCode]::Gone
        Body = @{ error = "Code has expired" } | ConvertTo-Json
        ContentType = "application/json"
    })
    return
}

# Mark as used
$result.Used = $true
$result.UsedAt = [DateTime]::UtcNow.ToString("o")
$updateOperation = [Microsoft.Azure.Cosmos.Table.TableOperation]::Replace($result)
$cloudTable.Execute($updateOperation) | Out-Null

# Return credentials
$response = @{
    TenantId  = $result.TenantId
    AppId     = $result.AppId
    AppSecret = $result.AppSecret
    GroupTag  = $result.GroupTag
}

Push-OutputBinding -Name Response -Value ([HttpResponseContext]@{
    StatusCode = [HttpStatusCode]::OK
    Body = $response | ConvertTo-Json
    ContentType = "application/json"
})
