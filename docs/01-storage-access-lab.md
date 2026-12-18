# Lab guide: control access to a private Azure blob

[Back to the project overview](../README.md) · [Troubleshooting and evidence](02-troubleshooting-and-evidence.md)

This guide rebuilds the storage access experiment: use one read-only shared access signature (SAS) from two Windows Server VMs and a Windows 11 workstation, then change the storage account's network rules. Keeping the blob and URL constant helps isolate the effect of those rules.

The steps below describe the procedure and expected results. The [troubleshooting and evidence page](02-troubleshooting-and-evidence.md) records the original run. Optional [PowerShell validation commands](03-validation-commands.md) support repeat testing.

## 1. Plan the environment

Use a disposable Azure lab subscription and one region for the VNet, VMs, and storage account. You need permission to create the resources, retrieve the account key, and change network settings. Follow your subscription's policy if an operation is restricted.

| Resource | Configuration |
|---|---|
| Resource group | `rg-az104-lab` |
| Virtual network | `AppVNet`, `10.10.0.0/16` |
| Allowed subnet | `AllowedSubnet`, `10.10.1.0/24` |
| Blocked subnet | `BlockedSubnet`, `10.10.2.0/24` |
| VM1 | Windows Server in `AllowedSubnet` |
| VM2 | Same Windows Server image and size in `BlockedSubnet` |
| Management connection | Azure Bastion in the recorded run; restricted direct RDP is an alternative |
| Storage account | Your globally unique name; Standard general-purpose v2, LRS |
| Container and blob | Private container `labdata`; text blob `proof.txt` |
| Workstation | Windows 11 client outside the VNet, using its own browser for the third test |

Use unique local administrator passwords for the VMs. The test file contains only `Azure Storage lab baseline`; no business data is needed.

The SAS authorizes a blob operation for a limited period. The firewall permits selected network sources. An allowed source still needs valid authorization, and a valid SAS does not override the firewall. See [Azure Storage network access](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security).

## 2. Build the VNet and VMs

### Create the resource group and subnets

1. In the Azure portal, open **Resource groups → Create**. Choose the lab subscription, enter `rg-az104-lab`, select the assigned region, and create the group.
2. Open **Virtual networks → Create**. Select that group and region, and name the network `AppVNet`.
3. Set the address space to `10.10.0.0/16`. Remove or edit the default subnet, then create `AllowedSubnet` and `BlockedSubnet` with the ranges in the table above.
4. Leave both subnets without storage service endpoints for the baseline. Create the VNet and verify its resource group and address space on **Overview**.

Check the resource group before adding dependent resources. The original setup showed the VNet in a different lab's resource group; the placement check and possible correction are covered in the case study.

### Deploy VM1 and VM2

Create **VM1** using **Virtual machines → Create → Azure virtual machine**. The original image was **Windows Server 2025 Datacenter: Azure Edition – x64 Gen2**. Choose an available lab-approved size and use the same image and size for VM2.

| Networking setting | VM1 | VM2 |
|---|---|---|
| Virtual network | `AppVNet` | `AppVNet` |
| Subnet | `AllowedSubnet` | `BlockedSubnet` |
| Public IP | New Standard IPv4 | Separate new Standard IPv4 |
| NIC network security group | Basic | Basic |
| Public inbound ports | None | None |

Review **Networking** before creating each VM. The public IPs provide explicit outbound connectivity in this lab without requiring inbound RDP. Microsoft documents the [outbound connectivity options](https://learn.microsoft.com/en-us/azure/virtual-network/ip-services/default-outbound-access); do not rely on implicit internet access.

### Connect to the VMs

**Azure Bastion was used in the recorded run.** Open **VM → Connect → Bastion**, select the available `AppVNet-bastion` connection, and sign in with that VM's local administrator credentials. Repeat for VM2.

To rebuild dedicated Bastion, follow the [portal quickstart](https://learn.microsoft.com/en-us/azure/bastion/quickstart-host-portal). Use a dedicated `AzureBastionSubnet`, sized `/26` or larger, and the required Bastion network configuration. An unused range such as `10.10.3.0/26` fits this address plan; it is a reproduction example, not a recorded address. Ensure the VM's NSG permits Bastion's private RDP path. Keep the VM public IPs while they remain the egress method.

**Optional direct RDP:** on each VM, open **Networking → Network settings → Create port rule → Inbound port rule**. Use these settings only if choosing this connection method:

| Setting | Value |
|---|---|
| Source | My IP address |
| Source ports | `*` |
| Destination | Any |
| Service | RDP, TCP 3389 |
| Action / priority | Allow / 1000 |
| Name | `Allow-Lab-RDP` |

Connect through **Connect → Native RDP → Download RDP file**. Update the source rule if the workstation's public address changes. A public RDP rule is unnecessary for the Bastion connection used here.

### Confirm each test source

Inside each VM session, run:

```powershell
hostname
Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object IPAddress -like '10.10.*' |
    Select-Object InterfaceAlias, IPAddress
```

In **AppVNet → Connected devices**, confirm that VM1 is in `AllowedSubnet` and VM2 is in `BlockedSubnet`. The recorded addresses were `10.10.1.4` and `10.10.2.4`; dynamic addresses may differ in another deployment. Open Edge **inside each VM session** so requests originate from the intended VM.

**Checkpoint:** both sessions work, the subnets are correct, and outbound HTTPS is available. A timeout is not evidence that the storage firewall rejected a request.

## 3. Create the storage account and private blob

### Configure the storage account

Open **Storage accounts → Create** and use the following configuration. Portal sections may move; the settings matter more than the exact tab names.

| Area | Lab selection |
|---|---|
| Basics | `rg-az104-lab`; same region as `AppVNet`; unique name using 3–24 lowercase letters or numbers |
| Service and workload | Azure Blob Storage or Azure Data Lake Storage; optional primary workload left unselected |
| Account | Standard general-purpose v2 (`StorageV2`), locally redundant storage (LRS) |
| Blob access tier | Hot |
| Additional protocols | Hierarchical namespace, NFS v3, and SFTP disabled |
| Replication option | Cross-tenant replication disabled |
| Azure Files creation options | Managed identity for SMB off; encryption in transit for SMB required; NFS encryption option left unchecked or unavailable |
| Networking | Public network access enabled from **all networks** for the baseline; Microsoft network routing; no private endpoint |
| Data protection | Keep the lab defaults; leave blob versioning disabled for this exercise |
| Security | Secure transfer required; minimum TLS 1.2; anonymous blob access disabled; storage account key access enabled |
| Portal authorization default | Leave default Microsoft Entra authorization unchecked if shown |
| Encryption | Microsoft-managed keys; optional infrastructure encryption left at its default |

Select **Review + create**, verify the settings, and deploy. These creation choices reproduce the supplied lab; the Azure Files options do not constitute a completed file-share deployment.

### Upload the baseline file

1. Open **Data storage → Containers → Add container**. Name it `labdata` and keep anonymous access **Private**.
2. Open `labdata`. For this exercise, use **Access key** authentication. If the portal shows Microsoft Entra user account, choose **Switch to access key** if your assigned permissions allow it. See [portal data authorization](https://learn.microsoft.com/en-us/azure/storage/blobs/authorize-data-operations-portal).
3. On Windows 11, create a plain-text file named `proof.txt` containing:

```text
Azure Storage lab baseline
```

4. Upload it to `labdata` and inspect the stored blob name. Windows can append an extension when saving from Notepad. The recorded blob was **`proof.txt.txt`**; its signed URL needed that exact path. Generate the URL for the blob that actually exists rather than editing the path afterward.

The container remains private even while the storage firewall temporarily permits all networks. Anonymous access and network access are separate settings.

## 4. Generate one SAS and establish the baseline

In `labdata`, open the **blob's** ellipsis menu and select **Generate SAS**. Use a blob-level read-only service SAS signed with the account key:

| SAS setting | Value |
|---|---|
| Signing method | Account key, Key 1 |
| Permissions | Read only |
| Protocol | HTTPS only |
| Start | Approximately 15 minutes before generation, allowing for clock differences |
| Expiry | Four hours after generation, or the shorter approved lab duration |
| Allowed IP addresses | Blank |

Leaving the SAS IP field blank prevents a second IP restriction from confusing the firewall experiment. Copy the complete **Blob SAS URL**, not just its token. Save it privately as `SAS-URL.txt` outside the repository and record the expiry. Preserve the entire URL, including its query string, for the tests; omit it from screenshots and published notes.

This exercise deliberately uses an account-key-signed service SAS. For new application designs, Microsoft recommends a user delegation SAS where suitable; see the [SAS overview](https://learn.microsoft.com/en-us/azure/storage/common/storage-sas-overview).

On VM1, open an Edge InPrivate window and request the saved URL. Confirm the baseline text displays or downloads. If downloaded, inspect the **new** file. Close the window and repeat on VM2 with the identical URL. Test from the Windows 11 workstation as well to establish all three starting conditions.

**Expected baseline:** each client can retrieve the blob while the SAS is valid. Keep a small result log with the client, test stage, time, returned content or error, and blob path. Do not record the SAS query string.

## 5. Permit only the allowed subnet

### Enable the storage service endpoint

Open **AppVNet → Settings → Subnets → AllowedSubnet**. Add **Microsoft.Storage** under **Service endpoints** and save. Leave `BlockedSubnet` without this endpoint.

`Microsoft.Storage` fits this same-region lab. The browser continues using the storage account's public blob hostname. The service endpoint provides the subnet identity and path used by the storage network rule; it does not create a private endpoint IP or grant blob permissions. See [virtual network rules](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-virtual-networks).

### Apply the storage firewall rule

1. Open the storage account's **Security + networking → Networking** page.
2. Under **Public network access → Manage**, keep public access enabled and change its scope to **Enabled from selected networks**.
3. Under virtual network rules, select **Add existing virtual network**, choose `AppVNet`, and select **AllowedSubnet only**. If prompted, enable the service endpoint and wait for it to finish.
4. Expand the saved VNet entry and confirm `AllowedSubnet`, `10.10.1.0/24`, is listed.
5. Keep IPv4 rules and resource instance rules empty. Clear the trusted Microsoft services, logging, and metrics exceptions for this controlled test.
6. Save the configuration. Do not add the workstation's public IPv4 yet.

The portal may present the subnet rules under a separate **Resource settings** section. **Selected networks** is the intended state; disabling public network access entirely is a different configuration. Refer to [default public network access settings](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-set-default-access).

### Repeat the same requests

Allow the changes to apply, then open fresh InPrivate windows on VM1, VM2, and Windows 11. Request the same unexpired URL. VM1 should retrieve the text; VM2 and the outside workstation should receive a storage access denial, typically HTTP 403.

Record the service error, not only whether the page loaded. An expired SAS can also cause a 403. A connection timeout calls for DNS and outbound HTTPS checks. Keep the credential and blob path unchanged while comparing network sources.

## 6. Restore only the workstation's access

From **Windows 11**, identify the current public IPv4 used by that browser connection. Account for an active VPN or proxy. Use the portal's detected client IPv4 if it matches the actual egress address; do not use the private address from `ipconfig`.

Return to the storage account's network rules. Keep **Enabled from selected networks** and the `AllowedSubnet` rule. Add the workstation's individual public IPv4, save, and wait for the change to apply. Leave `BlockedSubnet` outside the allowlist and keep the other exceptions empty.

On Windows 11, open the blob listing in `labdata` using Access key authentication. Then test the saved SAS URL from fresh browser windows on all three clients. Portal access and the SAS download use different authorization mechanisms, so record both separately.

This workstation test assumes an external client whose public IPv4 can be matched by an IP rule. For an Azure-hosted client in the storage account's region, use the appropriate VNet access design instead; same-region Azure traffic has [IP-rule limitations](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations).

### Expected results across the three stages

| Storage firewall state | VM1 | VM2 | Windows 11 |
|---|---|---|---|
| All networks, private blob, valid SAS | Allowed | Allowed | Allowed |
| `AllowedSubnet` only | Allowed | Denied | Denied |
| `AllowedSubnet` plus workstation IPv4 | Allowed | Denied | Allowed |

Only the workstation should change from denied to allowed. The original evidence shows one virtual network rule and one IPv4 rule; the [recorded results](02-troubleshooting-and-evidence.md) explain which browser results were saved.

## 7. Understand and troubleshoot the result

| Symptom | Checks to make |
|---|---|
| Both VMs denied | SAS expiry and start time, Read permission, exact blob path, endpoint on `AllowedSubnet`, and saved subnet rule |
| Both VMs allowed | Actual hostnames and NIC subnets, selected-network scope, unexpected rules or exceptions, and fresh responses instead of old downloads |
| VM2 denied but placement is wrong | Correct the NIC subnet before treating the result as a valid comparison |
| Request times out | DNS resolution, outbound HTTPS, NSGs, and the VM's egress configuration |
| Workstation still denied | Current public IPv4, VPN/proxy path, propagation time, valid SAS, and whether the client is Azure-hosted in the same region |
| Portal opens but blob data fails | Separate management access from data access; check both the network rule and the portal's selected authorization method |

Storage firewall restrictions affect data-plane operations. They do not remove management-plane permission to change the account's networking. Some portal container operations can use the control plane, so seeing a container name alone is not sufficient proof that blob contents are readable. The [firewall limitations](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations) explain this distinction.

### Review questions

**Why can VM2 fail with the same SAS?** Its credential may permit a blob read, while its network source does not match the storage allowlist.

**What does the VNet rule authorize?** Access from the selected subnet. It does not automatically allow every subnet in `AppVNet`, and it does not assign a VM a data role.

**Can a private container serve an authenticated request?** Yes. An allowed client with valid authorization can retrieve its blob; private access prevents anonymous reads.

**How would a third VM in `AllowedSubnet` be excluded?** Use a separate, unallowed subnet for network isolation. If access needs to follow workload identity, use separate managed identities and scoped blob data permissions. Retire a shared SAS as well; anyone holding it on an allowed path can use its granted permissions until it expires or is otherwise invalidated.

## 8. Pause, resume, or remove the lab

For continued study, record the resource names, region, subnet assignments, connection method, network-rule state, and SAS expiry in private notes. Stop both VMs from Azure and verify **Stopped (deallocated)**. VM disks, public IPs, storage, and a dedicated Bastion deployment can still incur charges.

When resuming, start both VMs, confirm their subnet assignments, and recheck the workstation's public IPv4. From an allowed client, generate a new read-only SAS if the old one has expired. Use the same new URL for every comparison in that test round.

The source handout retained these resources for a follow-on exercise. This repository does not claim that the referenced private endpoint, versioning, or soft-delete tasks were completed. Keep resources only if they are still needed for that planned work.

When finished, remove the temporary workstation rule and any temporary direct-RDP rule. Remove the private `SAS-URL.txt` copy and let the short-lived SAS expire; deleting the local file does not revoke the token. If the resource group is dedicated to this lab, inspect its contents before deleting it through **Resource groups → rg-az104-lab → Delete resource group**. For a shared group, remove only the lab-owned resources and their dependencies. Check that dedicated Bastion, disks, NICs, and public IPs are not left behind unintentionally.

---

[Return to the project overview](../README.md) · [Read the troubleshooting and evidence](02-troubleshooting-and-evidence.md)
