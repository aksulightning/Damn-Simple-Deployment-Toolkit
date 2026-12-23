function Assert-DsPE {
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or
        !(Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\MiniNT') -or
        !(Test-Path "$env:SystemRoot\System32\wpeutil.exe") -or
        [IO.Path]::GetPathRoot($script:Root) -ne "$env:SystemDrive\") {
        throw 'Live operations require x64 DSDT WinPE on its system drive. Use -Simulation on a technician PC.'
    }
}

function Read-DsJson([string]$Path) {
    try { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "Cannot read JSON at $Path. Check access, encoding and JSON syntax." }
}

function Save-DsJson($Path,$Value) {
    $Path=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $tmp = "$Path.$([guid]::NewGuid()).partial"
    try {
        $Value | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $tmp -Encoding UTF8
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($tmp,$Path,"$tmp.bak")
            try { [IO.File]::Delete("$tmp.bak") } catch { Write-Warning "Review obsolete backup $tmp.bak." }
        }
        else { [IO.File]::Move($tmp,$Path) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

function Protect-DsText([string]$Text) {
    # Discard the whole line on sensitive labels, including arbitrary quoted values.
    $Text -replace '(?im)^.*(?:passw(?:or)?d|pwd|secret|token|credential|authorization|provisioningdata|odjblob|://[^/\s]+:[^/\s]+@).*$','[REDACTED]'
}

function New-DsRun([bool]$Simulation=$false) {
    $id = [guid]::NewGuid().ToString()
    $dir = $null
    if (!$Simulation) {
        $dir = Join-Path $env:TEMP "DSDT\$id"
        [void][IO.Directory]::CreateDirectory($dir)
    }
    [pscustomobject]@{
        Id=$id; Simulation=$Simulation; Dir=$dir; Stage='Start'; Started=Get-Date
        Lines=New-Object Collections.ArrayList; Tasks=[ordered]@{}; Debug=$false
        Name='Technician'; ImageVerified=$false; Result='Pending'; Window=$null; LogShare=$null; Remote=$null; Local=$null
    }
}

function Write-DsLog($Run,[string]$Message,[ValidateSet('INFO','WARNING','ERROR','DEBUG')]$Level='INFO',$Code=$null) {
    if ($Level -eq 'DEBUG' -and !$Run.Debug) { return }
    $Message=$Message -replace '[\r\n]+',' | '
    $line = '{0:o} [{1}] [{2}] {3}' -f (Get-Date),$Level,$Run.Stage,(Protect-DsText $Message)
    if ($null -ne $Code) { $line += " (exit $Code)" }
    [void]$Run.Lines.Add($line)
    if ($Run.Dir) { Add-Content -LiteralPath "$($Run.Dir)\Deployment.log" -Value $line -Encoding UTF8 }
    Write-Host $line
    Update-DsProgress $Run
}

function Save-DsRun($Run,[string]$Status) {
    $Run.Result = $Status
    if ($Run.Simulation) { return }
    Save-DsJson "$($Run.Dir)\DeploymentResult.json" ([ordered]@{
        Id=$Run.Id; ComputerName=$Run.Name; Started=$Run.Started.ToString('o')
        Updated=(Get-Date).ToString('o'); Status=$Status; Tasks=$Run.Tasks
    })
    foreach ($dest in @($Run.Local,$Run.Remote)) {
        if (!$dest) { continue }
        try {
            [void][IO.Directory]::CreateDirectory($dest)
            Copy-Item -Path "$($Run.Dir)\*" -Destination $dest -Recurse -Force
        } catch {
            if ($dest -eq $Run.Local) { throw "Cannot persist local result to $dest. Save $($Run.Dir) before reboot." }
            Write-DsLog $Run "Remote log copy failed. Preserve $($Run.Dir) or the installed OS log before reboot." WARNING
        }
    }
}

function Invoke-DsStage($Run,[string]$StageLabel,[scriptblock]$Action) {
    if ($Run.Tasks.Contains($StageLabel) -or $Run.Result -eq 'Failed') { throw "Invalid transition to $StageLabel" }
    $Run.Stage=$StageLabel
    $Run.Tasks[$StageLabel]='Running'
    Write-DsLog $Run "Starting $StageLabel"
    try {
        & $Action
        $Run.Tasks[$StageLabel]='Done'
        Write-DsLog $Run "Completed $StageLabel"
    } catch {
        $Run.Tasks[$StageLabel]='Failed'
        Write-DsLog $Run $_.Exception.Message ERROR
        Save-DsRun $Run 'Failed'
        throw
    }
}

function Invoke-DsNative {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$File,[string[]]$Arguments=@(),$Run,
          [int[]]$Success=@(0),[switch]$Display)
    if ($Run -and $Run.Simulation) { throw 'Native execution forbidden in simulation.' }
    $label = [IO.Path]::GetFileName($File)
    if ($Run) { Write-DsLog $Run "Running $label" }
    $tail = New-Object Collections.Queue
    & $File @Arguments 2>&1 | ForEach-Object {
        $line = Protect-DsText "$_"
        if ($tail.Count -ge 6) { [void]$tail.Dequeue() }
        $tail.Enqueue($line)
        if ($Display) { Write-Host $line }
        if ($Run -and $line -match '(\d{1,3}(?:[.,]\d+)?)%') {
            Update-DsProgress $Run "$label $($Matches[1])%"
            if (!$Run.Window) { Write-Host "$label $($Matches[1])%" }
        }
    }
    $code=$LASTEXITCODE
    if ($Run) { Write-DsLog $Run "$label returned" INFO $code }
    if ($code -notin $Success) { throw "$label failed (exit $code). $($tail.ToArray() -join ' ')" }
    if ($code -eq 3010) { Write-Warning "$label requires a reboot to finish servicing." }
}

function Invoke-DsExclusive([scriptblock]$Action) {
    Assert-DsPE
    $gate = New-Object Threading.Mutex($false,'Global\DSDT-Operation')
    $owned=$false
    try {
        $owned=$gate.WaitOne(0)
        if (!$owned) { throw 'A DSDT operation is already in progress.' }
        & $Action
    } finally {
        if ($owned) { $gate.ReleaseMutex() }
        $gate.Dispose()
    }
}
