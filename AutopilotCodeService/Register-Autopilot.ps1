# Autopilot Registration - Enter your code
$c=Read-Host "Code"
$r=irm "https://func-autopilot-yourname.azurewebsites.net/api/ValidateCode?code=YOUR_FUNCTION_KEY&validationCode=$c"
Install-Script Get-WindowsAutopilotInfoCommunity -Force
Get-WindowsAutopilotInfoCommunity -Online -TenantId $r.TenantId -AppId $r.AppId -AppSecret $r.AppSecret -GroupTag $r.GroupTag -Assign -Reboot
