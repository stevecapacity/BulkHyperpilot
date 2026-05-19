# Set parameters
Param(
    [Parameter(Mandatory=$True,Position=1)]
    [string]$VHDXFolder,

    [Parameter(Mandatory=$True,Position=2)]
    [int]$Count,

    [Parameter(Mandatory=$True,Position=3)]
    [string]$version,

    [Parameter(Mandatory=$True,Position=4)]
    [int]$CPUcount,

    [Parameter(Mandatory=$False,Position=5)]
    [switch]$Autopilot=$False
)

# Maximum VMs allowed in a single batch. Change here to raise/lower the cap.
$script:MaxBatchSize = 20

# log function
function log()
{
    Param(
        [Parameter(Mandatory=$True)]
        [string]$message
    )
    $date = Get-Date -Format "yyyy-MM-dd HH:mm:ss tt"
    Write-Output "$date - $message"
}

# validate batch size against the configurable cap
if($Count -lt 1 -or $Count -gt $script:MaxBatchSize)
{
    log "Count must be between 1 and $($script:MaxBatchSize). Received: $Count"
    Exit 1
}

# validate the supplied VHDX folder exists
if(!(Test-Path $VHDXFolder))
{
    log "VHDX folder '$VHDXFolder' not found."
    Exit 1
}

# word lists for random VM name generation (adjective-noun pairs)
$adjectives = @(
    'brave','calm','clever','daring','eager','fierce','gentle','happy',
    'jolly','keen','lively','mighty','noble','proud','quick','rapid',
    'silent','swift','tame','wise','bold','bright','cool','wild',
    'sharp','sleek','stout','sturdy','vivid','witty','zesty','agile',
    'crisp','dapper','elite','funky','glossy','humble','icy','jaunty',
    'lucky','merry','nimble','plucky','royal','sunny','tidy','vast'
)

$nouns = @(
    'otter','falcon','tiger','wolf','badger','eagle','panther','hawk',
    'lynx','raven','shark','viper','bison','cobra','dragon','fox',
    'gecko','heron','iguana','jaguar','koala','llama','moose','newt',
    'orca','puma','quail','rhino','seal','toad','urchin','vulture',
    'walrus','yak','zebra','beetle','crane','dolphin','elk','ferret',
    'goose','hyena','ibex','jackal','kestrel','lemur','mole','narwhal'
)

function Get-RandomVMName()
{
    do
    {
        $adj = $adjectives | Get-Random
        $noun = $nouns | Get-Random
        $candidate = "$adj-$noun"
    } while (Get-VM -Name $candidate -ErrorAction SilentlyContinue)
    return $candidate
}

# set drive volume and VM paths
$volume = "" # for example, "D:"
log "Hyper-V volume is $($volume)"

$virtualMachines = "$($volume)\Hyper-V\Virtual machines"
$virtualHardDisks = "$($volume)\Hyper-V\Virtual hard disks"

log "Checking for $virtualMachines..."
if(!(Test-Path $virtualMachines))
{
    log "$virtualMachines not found; creating directory..."
    try
    {
        mkdir $virtualMachines
        log "Directory $virtualMachines created"
    }
    catch
    {
        log "Failed to create $($virtualMachines) - Error: $_"
        Exit 1
    }
}
else
{
    log "Directory $virtualMachines already exists."
}

log "Checking for $virtualHardDisks..."
if(!(Test-Path $virtualHardDisks))
{
    log "$virtualHardDisks not found; creating directory..."
    try
    {
        mkdir $virtualHardDisks
        log "Directory $virtualHardDisks created"
    }
    catch
    {
        log "Failed to create $($virtualHardDisks) - Error: $_"
        Exit 1
    }
}
else
{
    log "Directory $virtualHardDisks already exists."
}

# verify the template VHDX exists once before starting the batch
$templatePath = "$($VHDXFolder)\GM-$($version).vhdx"
if(!(Test-Path $templatePath))
{
    log "Template VHDX '$templatePath' not found."
    Exit 1
}
log "Using template VHDX $templatePath"

# Virtual switch name
$VMSwitchName = "" # for example, "External", "Default Switch"
log "Using virtual switch $($VMSwitchName)"

log "Starting sequential batch creation of $Count VM(s) (max $($script:MaxBatchSize))..."

for($i = 1; $i -le $Count; $i++)
{
    log "===== Creating VM $i of $Count ====="

    $VMName = Get-RandomVMName
    log "Generated VM name: $VMName"

    # copy the GM disk for this VM
    $vhdxPath = "$($virtualHardDisks)\$($VMName).vhdx"
    log "Copying $templatePath to $vhdxPath..."
    try
    {
        Copy-Item -Path $templatePath -Destination $vhdxPath -Force | Out-Null
        log "Disk copied to $vhdxPath"
    }
    catch
    {
        log "Failed to copy disk to $($vhdxPath) - Error: $_ -- skipping this VM"
        continue
    }

    # build the VM
    log "Setting VHDX path to $($vhdxPath)"
    try
    {
        New-VM -Name $VMName -BootDevice VHD -VHDPath $vhdxPath -Path $virtualMachines -Generation 2 -SwitchName $VMSwitchName | Out-Null
        Set-VM -VMName $VMName -ProcessorCount $CPUcount
        Set-VMMemory -VMName $VMName -StartupBytes 8GB -DynamicMemoryEnabled $false
        Set-VMSecurity -VMName $VMName -VirtualizationBasedSecurityOptOut $False
        Set-VMKeyProtector -VMName $VMName -NewLocalKeyProtector
        Enable-VMTPM -VMName $VMName
        Enable-VMIntegrationService -VMName $VMName -Name "Guest Service Interface"
        Set-VM -VMName $VMName -AutomaticCheckpointsEnabled $false | Out-Host
        log "VM $VMName created successfully"
    }
    catch
    {
        log "Failed during VM configuration for $VMName - Error: $_"
        continue
    }

    # (optional) Autopilot V2 info
    if($Autopilot -eq $true)
    {
        $serial = Get-WmiObject -ComputerName localhost -Namespace root\virtualization\v2 -class Msvm_VirtualSystemSettingData | Where-Object {$_.elementName -eq $VMName} | Select-Object -ExpandProperty BIOSSerialNumber
        log "Serial number for $VMName is $($serial)"

        log "Autopilot switch is enabled. Collecting hardware info for APV2 upload..."
        $exportPath = "C:\Autopilot"
        log "Checking for $($exportPath)..."
        if(!(Test-Path $exportPath))
        {
            log "$($exportPath) does not exist. Creating..."
            mkdir $exportPath
            log "$($exportPath) directory created."
        }
        else
        {
            log "$($exportPath) directory already exists."
        }
        $data = "Microsoft Corporation,Virtual Machine,$($serial)"
        log "Autopilot V2 data is $($data)"
        log "Exporting to CSV..."
        Set-Content -Path "$($exportPath)\$($VMName).csv" -Value $data
        log "Exported APV2 data to $($exportPath)\$($VMName).csv"
    }
}

log "Batch creation complete."
