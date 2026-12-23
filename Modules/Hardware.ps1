function Get-DsHardware([switch]$Simulation) {
    if ($Simulation) {
        return [pscustomobject]@{Manufacturer='Example'; Model='Lab VM'; Serial='SIM1234'; CPU='Simulated x64'
            Cores=2; ClockMHz=2200; Tpm2=$true; SecureBoot=$true; MemoryGiB=8; IP='192.0.2.1'; MAC='02-00-00-00-00-01'; Firmware='UEFI'; Version=$script:Version}
    }
    Assert-DsPE
    Invoke-DsNative wpeutil.exe @('UpdateBootInfo')
    $control=Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control'
    $system=Get-CimInstance Win32_ComputerSystem
    $bios=Get-CimInstance Win32_BIOS
    $cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
    $tpm2=$false
    try {
        $tpm=Get-CimInstance -Namespace root\CIMV2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction Stop
        $tpm2=($null -ne $tpm -and $tpm.SpecVersion -match '^2\.0' -and $tpm.IsEnabled_InitialValue)
    } catch { Write-Warning 'TPM state unknown. Check firmware and the WinPE SecureStartup component.' }
    $sb=Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -Name UEFISecureBootEnabled -ErrorAction SilentlyContinue
    $nic=@(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True')
    [pscustomobject]@{
        Manufacturer=$system.Manufacturer; Model=$system.Model; Serial=$bios.SerialNumber; CPU=$cpu.Name
        Cores=$cpu.NumberOfCores; ClockMHz=$cpu.MaxClockSpeed; Tpm2=$tpm2
        SecureBoot=($null -ne $sb -and $sb.UEFISecureBootEnabled -eq 1)
        MemoryGiB=[math]::Round($system.TotalPhysicalMemory/1GB,1)
        IP=($nic | ForEach-Object { $_.IPAddress }) -join ', '
        MAC=($nic | ForEach-Object { $_.MACAddress }) -join ', '
        Firmware=if ($control.PEFirmwareType -eq 2) { 'UEFI' } else { 'BIOS/Unknown' }
        Version=$script:Version
    }
}

function Assert-DsHardware($Hardware,$Image) {
    if ($Hardware.Firmware -ne 'UEFI') { throw 'Boot the x64 media in UEFI mode.' }
    if ($Hardware.MemoryGiB -lt 2 -or $Hardware.ClockMHz -lt 1000) { throw 'Insufficient RAM or CPU speed for this deployment.' }
    if ($Image.Type -eq 'Server' -and $Hardware.ClockMHz -lt 1400) { throw 'Server requires at least a 1.4 GHz processor.' }
    if ($Image.Type -eq 'Client' -and ([version]$Image.Version).Build -ge 22000) {
        if (!$Hardware.Tpm2 -or !$Hardware.SecureBoot -or $Hardware.MemoryGiB -lt 4 -or $Hardware.Cores -lt 2) {
            throw 'Windows 11 deployment requires verified TPM 2.0, Secure Boot enabled, 4 GiB RAM and two CPU cores. Check firmware and VM settings.'
        }
    }
}
