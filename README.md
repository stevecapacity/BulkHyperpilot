# Hyper-V-Create

A PowerShell script that creates Hyper-V virtual machines in batches by copying a template VHDX. Each VM is given a random `adjective-noun` name and configured with TPM, VBS, and a local key protector — ready for Windows Autopilot scenarios.

## What it does

For each VM in the batch, the script:

1. Generates a random name (e.g. `swift-falcon`) and checks it doesn't collide with an existing VM.
2. Copies the template VHDX `GM-<version>.vhdx` from the folder you specify to the Hyper-V virtual hard disks directory.
3. Creates a Generation 2 VM attached to that disk and your virtual switch.
4. Configures CPU count, 8 GB static memory, TPM, virtualization-based security, a local key protector, the Guest Service Interface, and disables automatic checkpoints.
5. (Optional) Exports an Autopilot V2 hardware hash CSV per VM.

VMs are created **sequentially**, not in parallel, to avoid Hyper-V contention.

## Requirements

- Windows with the Hyper-V role installed.
- PowerShell run **as Administrator** (Hyper-V cmdlets require it).
- A template VHDX named `GM-<version>.vhdx` in the folder you pass via `-VHDXFolder`.
- An existing Hyper-V virtual switch.

## One-time setup (edit the script)

Open [Hyper-V-Create.ps1](Hyper-V-Create.ps1) and fill in the two hardcoded values near the top:

| Variable | Line | Example |
|---|---|---|
| `$volume` | ~78 | `"D:"` — drive letter where Hyper-V stores VMs and disks |
| `$VMSwitchName` | ~123 | `"Default Switch"` or `"External"` |

The script will create `<volume>\Hyper-V\Virtual machines` and `<volume>\Hyper-V\Virtual hard disks` if they don't already exist.

To raise or lower the batch cap, change `$script:MaxBatchSize` near the top of the script (default: `20`).

## Parameters

| Name | Required | Type | Description |
|---|---|---|---|
| `-VHDXFolder` | yes | string | Folder containing your template VHDX file(s). |
| `-Count` | yes | int | Number of VMs to create. Must be between 1 and `$MaxBatchSize`. |
| `-version` | yes | string | Picks the template file `GM-<version>.vhdx` inside `-VHDXFolder`. |
| `-CPUcount` | yes | int | Virtual processors per VM (applied to every VM in the batch). |
| `-Autopilot` | no | switch | If present, exports `Microsoft Corporation,Virtual Machine,<serial>` to `C:\Autopilot\<vmname>.csv` for each VM. |

## Usage

Create 5 VMs from `D:\Templates\GM-Win11-24H2.vhdx`, 4 vCPUs each:

```powershell
.\Hyper-V-Create.ps1 -VHDXFolder "D:\Templates" -Count 5 -version "Win11-24H2" -CPUcount 4
```

Create 20 VMs and emit Autopilot V2 CSVs:

```powershell
.\Hyper-V-Create.ps1 -VHDXFolder "D:\Templates" -Count 20 -version "Win11-24H2" -CPUcount 2 -Autopilot
```

Positional form (same order as the table above):

```powershell
.\Hyper-V-Create.ps1 "D:\Templates" 3 "Win11-24H2" 4
```

## Output

Every step is timestamped and written to the console, for example:

```
2026-05-19 14:22:01 PM - ===== Creating VM 1 of 5 =====
2026-05-19 14:22:01 PM - Generated VM name: swift-falcon
2026-05-19 14:22:01 PM - Copying D:\Templates\GM-Win11-24H2.vhdx to D:\Hyper-V\Virtual hard disks\swift-falcon.vhdx...
2026-05-19 14:22:47 PM - VM swift-falcon created successfully
```

To capture the log to a file:

```powershell
.\Hyper-V-Create.ps1 -VHDXFolder "D:\Templates" -Count 5 -version "Win11-24H2" -CPUcount 4 *>&1 | Tee-Object -FilePath .\create.log
```

## Error handling

- If `-Count` is outside `1..$MaxBatchSize`, the `-VHDXFolder` does not exist, or the template `GM-<version>.vhdx` is missing, the script exits **before** creating anything.
- If an individual VM fails during disk copy or configuration, that VM is skipped and the batch continues with the next one.

## Naming

Random names are picked from two embedded word lists (~48 adjectives × ~48 nouns ≈ 2,300 combinations). Before each name is used, the script checks for an existing VM with the same name and re-rolls on collision, so re-running the script is safe.

## Notes

- Memory is set to **8 GB static** (dynamic memory disabled). Edit the `Set-VMMemory` line in the loop to change.
- The Autopilot CSV uses the format expected by the **Autopilot V2** (hardware hash–free) import path: `Manufacturer,Model,Serial`.
- Skip `Set-VMKeyProtector` / `Enable-VMTPM` if your template doesn't need a vTPM — they will fail on Generation 1 VMs.
