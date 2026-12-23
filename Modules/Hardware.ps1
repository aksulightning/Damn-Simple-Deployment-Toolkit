function Get-DsHardware([switch]$Simulation) {
    if ($Simulation) {
        return [pscustomobject]@{Manufacturer='Example'; Model='Lab VM'; Serial='SIM1234'; CPU='Simulated x64'
            MemoryGiB=8; IP='192.0.2.1'; MAC='02-00-00-00-00-01'; Firmware='UEFI'; Version=$script:Version}
    }
    Assert-DsPE
    Invoke-DsNative wpeutil.exe @('UpdateBootInfo')
    $control=Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control'
    $system=Get-CimInstance Win32_ComputerSystem
    $bios=Get-CimInstance Win32_BIOS
    $cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
    $nic=@(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True')
    [pscustomobject]@{
        Manufacturer=$system.Manufacturer; Model=$system.Model; Serial=$bios.SerialNumber; CPU=$cpu.Name
        MemoryGiB=[math]::Round($system.TotalPhysicalMemory/1GB,1)
        IP=($nic | ForEach-Object { $_.IPAddress }) -join ', '
        MAC=($nic | ForEach-Object { $_.MACAddress }) -join ', '
        Firmware=if ($control.PEFirmwareType -eq 2) { 'UEFI' } else { 'BIOS/Unknown' }
        Version=$script:Version
    }
}
