# Troubleshooting and evidence

[Project overview](../README.md) · [Complete lab procedure](01-storage-access-lab.md)

## What the experiment tested

I used the same read-only shared access signature (SAS) to request the same private blob from VM1, VM2, and a Windows 11 workstation. I changed the storage account's network rules while keeping the credential and file constant. This made it possible to separate two questions: **does this request have permission to read the blob, and is its source network permitted?**

I captured the corrected subnet placement, a successful baseline read, a rejection during the VM2 test, and the saved final firewall configuration. I did not capture separate final browser results for all three clients after adding the workstation rule. The complete acceptance matrix in the procedure is what I would verify when repeating the lab.

## 1. Check the environment before interpreting a denial

### Resource group selection

The first deployment showed `az104-rg6`, the resource group used for a load balancer exercise, rather than the intended `rg-az104-lab`. That made checking the VNet's Overview an early checkpoint. My notes describe **Move → Move to another resource group** as the correction where appropriate, followed by verifying the destination group.

This was a useful reminder to check where the resource actually lives. Selecting an account, VNet, or similarly named resource from a previous lab can produce convincing results for the wrong environment.

### VM2 was on the wrong subnet

VM2's NIC, `vm26`, initially showed `10.10.0.4` on `snet-eastus-3`. That subnet would also have been outside the storage allowlist. A denied download alone would therefore have looked correct while failing to test the intended `BlockedSubnet` configuration.

I opened **vm26 → IP configurations → ipconfig1**, confirmed that the private address allocation was **Dynamic**, selected **BlockedSubnet**, and saved. I retained the original VM and then refreshed **AppVNet → Connected devices**.

| Resource | Interface | Private IPv4 after correction | Subnet |
|---|---|---|---|
| VM1 | `vm1274` | `10.10.1.4` | `AllowedSubnet` |
| VM2 | `vm26` | `10.10.2.4` | `BlockedSubnet` |
| Azure Bastion | `AppVNet-bastion` | Azure managed | `AzureBastionSubnet` |

![Connected devices showing VM1 and VM2 on their intended subnets](../images/01-subnet-placement.webp)

*Evidence E01: the corrected NIC addresses and subnet names. I could now compare the intended two subnets.*

I used Bastion to enter each VM's desktop and opened Edge inside that session. Running `hostname` before testing helped distinguish the two otherwise similar Windows desktops. The browser's execution location matters: opening the link on the local workstation would test the workstation, even if a Bastion session was open beside it.

## 2. Establish a working request before changing the firewall

### Preserve the actual blob name

The intended filename was `proof.txt`, but the uploaded blob appeared as `labdata/proof.txt.txt`. I retained both extensions in the signed URL. Manually changing the path would request a different object and would no longer be the same controlled test.

For a repeat deployment, enable filename extensions when saving the file and confirm its exact name in the container. Generate the SAS for the uploaded object rather than constructing the URL by hand.

### Baseline read

The recorded browser response displayed:

```text
Azure Storage lab baseline
```

*Evidence E02: exact response-body excerpt from the successful baseline read.*

The container remained private while the storage account initially accepted requests from all networks. The read-only SAS supplied the authorization to read the object. Public network access and anonymous blob access were separate settings in this experiment.

The browser evidence also exposed the beginning of a signed URL. Browser address bars and the identifying details in the Files error are omitted from this public documentation; the relevant response text is preserved here.

### Keep the comparison controlled

I generated one HTTPS-only, read-only blob SAS, left its allowed-IP field blank, and used the same complete URL at each client. The local copy of the URL was kept privately so that the test could continue after the storage firewall restricted portal data access.

For each test, I opened a fresh InPrivate window. If Edge downloaded the file, I checked the newest download instead of reopening an old local copy. A previously downloaded file can still open after access has been revoked; that does not demonstrate a new successful storage request.

An expired SAS is another possible confounder. When resuming the lab, generate a fresh short-lived SAS from an allowed client and use that same replacement URL for every source. Do not change credentials between the allowed and blocked tests.

## 3. Interpret the storage rejection

After restricting storage access, the VM2 test recorded this response:

```xml
<Code>AuthorizationFailure</Code>
<Message>This request is not authorized to perform this operation.</Message>
```

*Evidence E03: the relevant error code and message, with the signed URL and request identifiers omitted.*

The intended restricted state had `Microsoft.Storage` enabled on `AllowedSubnet` and a storage virtual network rule authorizing that subnet. `BlockedSubnet` had neither an allow rule nor a competing exception. A valid SAS did not make VM2 an allowed network source.

The response must be interpreted together with the known client, current SAS validity, and saved rules. An `AuthorizationFailure` message by itself does not identify which setting caused every possible storage denial. A timeout is different again: it requires checking name resolution and outbound connectivity before treating the request as a storage authorization test.

The service endpoint and storage firewall rule work together. Enabling the endpoint on a subnet does not automatically add that subnet to an account's allowlist. The storage request still uses the public blob hostname; this exercise did not assign the account a private endpoint address. See Microsoft's [virtual network rule guidance](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-virtual-networks).

## 4. Restore workstation access without widening the subnet rule

After the subnet-only test, I added the Windows 11 workstation's current public IPv4 address as a temporary rule. The saved Networking page showed:

| Setting | Recorded value |
|---|---|
| Public network access | Enabled from selected networks |
| Virtual networks | 1 |
| IPv4 addresses | 1 |
| Resource access rules | None |
| Exceptions | None |
| Network security perimeter | None associated |

![Saved storage networking configuration showing one virtual network and one IPv4 rule](../images/04-selected-network-rules.webp)

*Evidence E04: saved selected-network configuration after adding the client exception. The counts alone do not identify the subnet or prove every client result; the recorded procedure identifies the retained rule as AppVNet/AllowedSubnet.*

The workstation rule was intended to restore its data access while leaving VM2 outside the allowlist. I kept the two final checks distinct: browse `labdata` in the portal using **Access key**, then request the blob through the SAS URL in a fresh browser session.

These checks use different credentials. The portal can authorize blob operations with the account key or the signed-in Microsoft Entra identity, depending on the selected method and permissions. Successful access to a resource's management page does not itself establish permission to read its blob data. See [authorization for blob data in the Azure portal](https://learn.microsoft.com/en-us/azure/storage/blobs/authorize-data-operations-portal).

## 5. Troubleshooting reference

| Symptom | What to check | Useful next action |
|---|---|---|
| Both VMs are denied | SAS expiry/start time, exact blob path, read permission, protocol, endpoint, and subnet rule | First establish one valid request from the intended allowed client; then repeat the comparison with the same URL. |
| Both VMs can read the blob after restriction | Current firewall scope, extra subnet/IP rules, exceptions, VM identity, and stale downloads | Confirm selected-network access is saved, verify each NIC, and issue fresh requests from the two VM desktops. |
| VM2 is denied but its IP looks wrong | NIC subnet and private address | Correct placement before using the result as evidence for the planned topology. |
| The request times out | DNS resolution, outbound TCP 443, NSGs, and the VM's outbound path | Diagnose connectivity separately; a timeout is not the expected HTTP access-denied response. |
| The blob works on one browser tab but not another | Fresh response versus cached content or an existing download | Close old InPrivate sessions and check the newest response/file. |
| Workstation remains blocked after an IPv4 rule | Current public egress address, VPN/proxy use, and whether the rule was saved | Compare the address actually used by the workstation with the allow rule; do not substitute its private LAN address. |
| Portal resource settings work but blob browsing fails | Storage networking and the portal's selected data-authorization method | Inspect both checks rather than assuming portal sign-in bypasses storage restrictions. |
| A renewed URL fails immediately | Complete URL copied, unmodified path, start/expiry, read permission, and HTTPS | Regenerate for the exact blob if necessary and keep the replacement identical across clients. |
| A resumed VM has an unexpected address | Dynamic private IP and subnet membership | Reconfirm the subnet and hostname before collecting the next result. |

## 6. Additional storage observations

### Lifecycle management: 30-day Cool rule

A separate storage screenshot shows the **Add a rule → Base blobs** editor with these selections:

| Condition or action | Visible selection |
|---|---|
| Timestamp evaluated | Last modified |
| Age condition | More than 30 days ago |
| Action | Move to cool storage |

![Lifecycle rule editor with a last-modified age of 30 days and a Cool tier action](../images/05-lifecycle-rule-draft.webp)

*Evidence E05: the rule's configuration in the editor. It does not show the rule saved or a blob's tier changing.*

This preserves the lifecycle work without presenting an editor screen as an executed policy. To complete a repeat exercise, save the intended rule, confirm its scope and enabled state, and inspect an eligible blob's properties after policy processing. Lifecycle processing is asynchronous; Microsoft's [lifecycle management overview](https://learn.microsoft.com/en-us/azure/storage/blobs/lifecycle-management-overview) describes the policy execution behavior. The 30-day value in this screenshot was a condition on blob age, not a promise that an immediate transition would occur.

### Azure Files: portal access error

Another storage screenshot recorded:

```text
Content: FilesBlade
Error code: 403
This request is not authorized to perform this operation.
```

*Evidence E06: exact identifying fields from the Azure Files portal error, with account/session details omitted.*

The portal suggested that the storage account's networking settings might be blocking access. That is the next diagnostic lead, rather than a confirmed root cause. Check the account's selected-network rules and the client's egress address, then the applicable authorization method and permissions. Retry the same Files operation from the intended allowed client after any correction.

This observation documents a portal data-access failure. It does not establish that an SMB share was mounted or that a share-level access test succeeded.

## 7. Review questions

### Why can VM2 fail with the same SAS that VM1 uses?

The SAS grants temporary permission to read the blob. A request must also meet the storage account's network restrictions. VM1's intended subnet matches an allow rule; VM2's subnet does not. Keeping the SAS constant isolates that network difference.

### What does the virtual network rule authorize?

It authorizes the selected source subnet for storage network access. It does not include every subnet in AppVNet and does not assign a VM a blob data role. The endpoint establishes the network identity used by that rule; the caller still needs valid data authorization.

### Does a private container prevent an authenticated read?

No. Private access prevents anonymous blob reads. An allowed client can still read the object with an appropriate credential, including the read-only SAS used in this lab.

### How would I exclude a third VM on AllowedSubnet?

A subnet rule does not distinguish individual VMs on the same allowed subnet. For a network boundary, move the third VM into a separate subnet and leave that subnet outside the storage allowlist. For workload-level authorization, use separate managed identities and assign only the required data access. Also retire the shared SAS: removing one identity's role would not invalidate a separate SAS the workload still possesses.

## Evidence register and continuation

| ID | Material retained | What it contributes |
|---|---|---|
| E01 | Original connected-devices screenshot | Correct VM/NIC/subnet placement |
| E02 | Browser response excerpt | Successful baseline blob content |
| E03 | XML error excerpt | Storage rejection during the VM2 test |
| E04 | Original Networking screenshot | Saved selected-network scope and rule counts |
| E05 | Original lifecycle editor screenshot | Last-modified condition and Cool action being configured |
| E06 | Files error excerpt | Separate Azure Files portal 403 observation |

These notes bring together my **Secure Azure Storage access** execution record, the revised **AZ-104 Storage Handout 1**, and the six storage screenshots. The full sequence for reproducing the work is in the [lab procedure](01-storage-access-lab.md).

Handout 1 refers to a later exercise covering private endpoints, blob soft delete, and versioning. Those are continuation topics, not completed implementations demonstrated by this record. Retain the lab resources when continuing that sequence; use the procedure's pause/resume and cleanup guidance when returning to or finishing the environment.
