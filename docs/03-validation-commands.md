# Commands for repeating the checks

[Back to the project overview](../README.md)

I used the portal and Edge for the recorded lab. This page adds commands I can use when I repeat it. They check configuration and access; they do not create resources, change firewall rules, or generate a SAS.

## 1. Confirm which machine is sending the request

Run this **inside the VM or Windows client being tested**. A command run in Cloud Shell would test a different source.

```powershell
hostname

Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
    Select-Object InterfaceAlias, IPAddress, PrefixLength
```

VM1 should be on `10.10.1.0/24`; VM2 should be on `10.10.2.0/24`. My retained capture shows `.4` on each. Dynamic addresses can differ when the lab is rebuilt, so check the subnet as well as the address.

## 2. Separate connectivity from blob authorization

Set the account name to the one used in the current run. These commands need no storage credential.

```powershell
$storageAccountName = 'youruniquestorageaccount'
$blobHost = "$storageAccountName.blob.core.windows.net"

Resolve-DnsName -Name $blobHost
Test-NetConnection -ComputerName $blobHost -Port 443
```

A successful TCP test shows that the client can establish that connection. It does not prove the storage service will authorize the blob request. Likewise, a timeout is not the same result as a completed HTTP 403 response.

Keep using the normal blob hostname with the service endpoint. This lab does not expect a private-endpoint DNS record or a private destination address.

## 3. Inspect the Azure configuration

These read-only checks use the Az.Accounts, Az.Network, and Az.Storage modules. Run them from an authorized administration session. Sign in and select the intended lab subscription before collecting results.

```powershell
Connect-AzAccount
Get-AzContext

# Select the intended lab subscription if it is not already active.
# Set-AzContext -Subscription 'your-lab-subscription-name-or-id'

$resourceGroupName = 'rg-az104-lab'
$storageAccountName = 'youruniquestorageaccount'

$vnet = Get-AzVirtualNetwork -ResourceGroupName $resourceGroupName -Name 'AppVNet'
$vnet.Subnets | ForEach-Object {
    [pscustomobject]@{
        Subnet = $_.Name
        AddressPrefix = $_.AddressPrefix -join ', '
        ServiceEndpoints = $_.ServiceEndpoints.Service -join ', '
    }
}

Get-AzNetworkInterface -ResourceGroupName $resourceGroupName | ForEach-Object {
    $interfaceName = $_.Name
    $_.IpConfigurations | ForEach-Object {
        [pscustomobject]@{
            Interface = $interfaceName
            PrivateIPv4 = $_.PrivateIpAddress
            Subnet = ($_.Subnet.Id -split '/')[-1]
        }
    }
}

$account = Get-AzStorageAccount -ResourceGroupName $resourceGroupName -Name $storageAccountName
$account | Select-Object StorageAccountName, PublicNetworkAccess, EnableHttpsTrafficOnly, MinimumTlsVersion

$rules = Get-AzStorageAccountNetworkRuleSet -ResourceGroupName $resourceGroupName -Name $storageAccountName
$rules | Select-Object DefaultAction, Bypass
$rules.VirtualNetworkRules | Select-Object Action, State, VirtualNetworkResourceId
$rules.IpRules | Select-Object Action, IPAddressOrRange
$rules.ResourceAccessRules
```

After the subnet restriction, look for `Microsoft.Storage` on `AllowedSubnet`, public network access still enabled, `DefaultAction` set to `Deny`, the intended subnet rule, and no competing exceptions. After adding the workstation exception, there should also be one appropriate public IPv4 rule. Read the actual values; a rule count alone does not identify the network being allowed.

The output can contain subscription/resource IDs and a public client IP. Keep the full output with private lab notes and use only the fields needed in public documentation.

Microsoft documents the cmdlets here: [Get-AzVirtualNetwork](https://learn.microsoft.com/en-us/powershell/module/az.network/get-azvirtualnetwork), [Get-AzNetworkInterface](https://learn.microsoft.com/en-us/powershell/module/az.network/get-aznetworkinterface), and [Get-AzStorageAccountNetworkRuleSet](https://learn.microsoft.com/en-us/powershell/module/az.storage/get-azstorageaccountnetworkruleset).

## 4. Read the blob with the optional helper

The [PowerShell helper](../scripts/Test-StorageBlobAccess.ps1) sends one HTTPS GET for the small lab text file. It prompts for the complete SAS URL without echoing the input. Its result contains the computer name, test stage, HTTP status, storage error code when available, and whether the returned text matches `Azure Storage lab baseline`. It does not include the URL, signature, or response body in its output, and it does not follow redirects.

Run it from the repository root, using the correct label for the machine you are actually on:

```powershell
.\scripts\Test-StorageBlobAccess.ps1 -ClientLabel VM1 -Stage Baseline
.\scripts\Test-StorageBlobAccess.ps1 -ClientLabel VM1 -Stage SubnetOnly
.\scripts\Test-StorageBlobAccess.ps1 -ClientLabel VM1 -Stage ClientException
```

Run each command only after configuring its corresponding stage. Repeat that stage from VM2 and the Windows 11 client, changing the label. Paste the **same unexpired SAS URL** for every source in that stage. Keep the actual blob path, including `proof.txt.txt` if that is what was uploaded.

| Result | How to read it |
|---|---|
| HTTP 200, content match `True` | The client retrieved the expected file. |
| HTTP 403, `AuthorizationFailure` | The request was rejected. Check the credential and current network configuration before assigning a cause. |
| Another HTTP status | Investigate that status; do not count it as the expected network denial. |
| No HTTP status | The request did not complete. Check DNS, HTTPS egress, TLS, proxy settings, and connectivity. |

The script is an optional documentation helper for Windows PowerShell 5.1 or PowerShell 7 on Windows. It targets the Azure public-cloud Blob hostname used by this lab. It was not run against the original lab deployment, and its output is not presented as historical evidence.

To save a new result locally:

```powershell
$null = New-Item -ItemType Directory -Path '.\results' -Force
$result = .\scripts\Test-StorageBlobAccess.ps1 -ClientLabel VM2 -Stage SubnetOnly
$result | Export-Csv -Path '.\results\vm2-subnet-only.csv' -NoTypeInformation
```

The `results` directory and the private `SAS-URL.txt` file are excluded by this repository's `.gitignore`.

## 5. Record a complete new run

For each firewall stage, record the machine name, current private subnet or workstation source, test time, HTTP result, and whether the file content matched. Keep the SAS itself private. If it expires, generate a replacement from an allowed client and repeat that stage with the same replacement link on all three machines.

Use the matrix in the [lab guide](01-storage-access-lab.md) as the acceptance criteria. Capture both the configuration and the application response: one explains the intended rule, and the other shows what the client actually experienced.
