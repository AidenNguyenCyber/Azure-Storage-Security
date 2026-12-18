# Azure Storage Security

![Azure Storage Security — red panda guarding a data vault](assets/azure-storage-security-red-panda-banner.png)

## What I built

I built a small Azure environment to test a practical question: **if two machines have the same valid signed link, can I allow one to read a file and block the other?**

I placed two Windows Server VMs on separate subnets, uploaded a text file to a private blob container, and used the same read-only shared access signature (SAS) from both machines. I then restricted the storage account to one subnet and added a temporary public IPv4 rule for my Windows 11 client.

The useful part was seeing how the controls work together. The SAS grants permission to read the blob. The storage firewall checks the request's network origin. A request needs to satisfy both. I also caught a setup mistake that could have made the test look successful for the wrong reason: VM2 had landed on the wrong subnet.

This repository contains the lab procedure, the problems I worked through, the evidence I kept, and commands for repeating the checks.

## Start here

| If you want to… | Read this |
|---|---|
| Build the environment and repeat the access tests | [Complete lab guide](docs/01-storage-access-lab.md) |
| See what happened, including the subnet fix and access errors | [Troubleshooting and evidence](docs/02-troubleshooting-and-evidence.md) |
| Check the configuration and collect fresh test results | [Validation commands](docs/03-validation-commands.md) |
| Run the optional blob-read check | [Test-StorageBlobAccess.ps1](scripts/Test-StorageBlobAccess.ps1) |

## Environment

| Component | Lab configuration |
|---|---|
| Resource group | `rg-az104-lab` |
| Virtual network | `AppVNet` — `10.10.0.0/16` |
| Allowed subnet | `AllowedSubnet` — `10.10.1.0/24` |
| Blocked subnet | `BlockedSubnet` — `10.10.2.0/24` |
| VM1 | Windows Server 2025 Datacenter: Azure Edition; `10.10.1.4` |
| VM2 | Same Windows Server image; `10.10.2.4` after correcting its subnet |
| VM access | Azure Bastion; the guide also explains the restricted direct-RDP option |
| Storage | Standard general-purpose v2 account, LRS, Hot blob tier |
| Container and test file | Private `labdata` container; the uploaded file was named `proof.txt.txt` |
| Blob authorization | Read-only, HTTPS-only service SAS signed with an account key |
| Network control | `Microsoft.Storage` service endpoint on `AllowedSubnet`, plus a storage virtual network rule |
| Workstation access | One temporary public IPv4 rule added after the subnet-only test |

The VNet, VMs, and storage account use the same Azure region. Resource names and addresses here describe my lab; use a unique storage account name when rebuilding it.

### Intended access after adding the client rule

```mermaid
flowchart TB
    subgraph vnet["AppVNet"]
        vm1["VM1 · AllowedSubnet"]
        vm2["VM2 · BlockedSubnet"]
    end
    pc["Windows 11 client"]
    storage["Storage public endpoint"]
    blob["Private blob in labdata"]
    vm1 -->|"Allowed subnet + valid SAS"| storage
    vm2 -.->|"Rejected by network rules"| storage
    pc -->|"Temporary IPv4 rule + valid SAS"| storage
    storage --> blob
```

This diagram shows the expected final access pattern. A service endpoint keeps the storage account's public endpoint; it does not assign the account a private IP. The subnet rule permits a network source and does not give a VM a blob data role. [Microsoft's networking documentation](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security) explains these two checks.

## How I ran the experiment

I changed the network rules in stages while keeping the blob and SAS link constant within each set of tests.

| Stage | Storage network rules | VM1 | VM2 | Windows 11 client |
|---|---|---|---|---|
| 1. Baseline | Public access enabled from all networks; container still private | Expected allow | Expected allow | Expected allow |
| 2. Subnet restriction | Selected networks; only `AllowedSubnet`; no client IP rule or exceptions | Expected allow | Expected deny | Expected deny |
| 3. Workstation exception | Keep `AllowedSubnet` and add the client's public IPv4 | Expected allow | Expected deny | Expected allow |

The retained evidence shows the corrected VM placement, a successful blob read, an `AuthorizationFailure` response from the VM2 test, and the saved selected-network configuration with one VNet rule and one IPv4 rule. I did not keep a separate browser capture for every cell in the final matrix, so the table above is the acceptance test to repeat, rather than a list of individually captured results.

For each browser check, I used a fresh InPrivate session inside the machine being tested. If the file downloaded, I opened the new copy. An old download could otherwise make a blocked request appear to have worked.

### The subnet mistake that mattered

VM2 initially had `10.10.0.4` on `snet-eastus-3`, instead of an address on `BlockedSubnet`. That network would also have been denied by the storage firewall. If I had stopped at the access error, I would have missed the incorrect VM placement.

I changed the subnet on VM2's existing network interface and confirmed its new address in **AppVNet → Connected devices**. I kept the original VM.

![VM1 and VM2 network interfaces in their intended subnets](images/01-subnet-placement.webp)

*VM1 is on AllowedSubnet at 10.10.1.4; VM2 is on BlockedSubnet at 10.10.2.4. The Bastion resource is listed separately.*

## Other storage work included here

I kept two additional observations with the main lab so they remain useful when I review storage later:

- **Lifecycle management:** the captured rule editor shows base blobs last modified more than 30 days ago moving to Cool storage. It records the rule being configured; it does not show a completed tier change.
- **Azure Files access:** a portal operation returned HTTP 403 and identified storage networking as a possible cause. The troubleshooting notes explain what I would check next. This is an access-error record, not a successful SMB share test.

Both are covered in [Troubleshooting and evidence](docs/02-troubleshooting-and-evidence.md). The signed URLs and unrelated account/session details from the raw browser captures are omitted; the relevant response text is preserved.

## What I learned

**A denied request needs context.** I needed to verify the client, subnet, credential, and current rule set before deciding that the test proved what I intended.

**A private container can still use a public endpoint.** Private container access blocks anonymous reads. It does not mean the account has a private endpoint, and it does not stop an authorized request from an allowed network.

**Portal access and blob access are different checks.** Being able to open a storage account's settings does not prove that the same client can read its data. The portal's data authorization method also matters. I used Access key for the container operations and a SAS for the direct blob requests. See [portal authorization](https://learn.microsoft.com/en-us/azure/storage/blobs/authorize-data-operations-portal) and [firewall scope](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations).

**The exact blob name matters.** My upload became `proof.txt.txt`. I kept that path in the signed URL instead of shortening it to the intended filename.

## Repeating the lab

Start with the [lab guide](docs/01-storage-access-lab.md). The [validation page](docs/03-validation-commands.md) adds read-only configuration checks and an optional PowerShell helper for recording fresh HTTP results. These commands were added while documenting the project; the original evidence comes from the portal and browser tests.

The original handout retained this environment for a later exercise. The guide includes both pause/resume steps and cleanup once the lab is no longer needed. Private endpoints, versioning, and additional recovery features were follow-on topics, not completed work claimed by this repository.

## References

The procedure and case study were assembled from my **Secure Azure Storage access** report, the revised **AZ-104 Storage Handout 1**, and the six related storage captures. The pages above preserve the main lab and the additional lifecycle and Azure Files observations.

- [Storage network access rules](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security)
- [Configure virtual network rules](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-virtual-networks)
- [Shared access signatures](https://learn.microsoft.com/en-us/azure/storage/common/storage-sas-overview)
- [Storage firewall limitations](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations)
- [Blob lifecycle management](https://learn.microsoft.com/en-us/azure/storage/blobs/lifecycle-management-overview)
- [Azure Files networking](https://learn.microsoft.com/en-us/azure/storage/files/storage-files-networking-overview)
