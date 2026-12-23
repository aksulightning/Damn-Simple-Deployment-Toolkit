# Windows Setup consumes locale tags and Windows time zone IDs. Keep UI text separate.
function Get-DsRegionalOptions {
    param([ValidateSet('Language','Keyboard','TimeZone')][string]$Kind,[string]$Current,[string]$Default)
    $names=@{}
    if ($Kind -eq 'TimeZone') {
        foreach ($zone in [TimeZoneInfo]::GetSystemTimeZones()) {
            # Lead with the city so a technician can type the start of its name.
            $names[$zone.Id]=$zone.DisplayName -replace '^(\(UTC[^)]*\))\s+(.+)$','$2 $1'
        }
    } else {
        # Offer Windows display language packs, independently of the wider set of input locales.
        # https://learn.microsoft.com/windows-hardware/manufacture/desktop/available-language-packs-for-windows
        $packs=@(
            'ar-SA','bg-BG','ca-ES','cs-CZ','da-DK','de-DE','el-GR','en-GB','en-US','es-ES','es-MX'
            'et-EE','eu-ES','fi-FI','fr-CA','fr-FR','gl-ES','he-IL','hr-HR','hu-HU','id-ID','it-IT'
            'ja-JP','ko-KR','lt-LT','lv-LV','nb-NO','nl-NL','pl-PL','pt-BR','pt-PT','ro-RO','ru-RU'
            'sk-SK','sl-SI','sr-Latn-RS','sv-SE','th-TH','tr-TR','uk-UA','vi-VN','zh-CN','zh-TW'
        )
        foreach ($culture in [Globalization.CultureInfo]::GetCultures('SpecificCultures')) {
            $tag=$culture.Name
            if ($tag -notmatch '^[a-z]{2,3}(-[a-z0-9]{2,8})+$') { continue }
            if ($Kind -eq 'Language' -and $tag -notin $packs -and $tag -notin $Current,$Default) { continue }
            $names[$tag]="$($culture.EnglishName)   [$tag]"
        }
    }

    # Never replace a saved value just because this PC or WinPE lacks the same locale data.
    foreach ($id in $Current,$Default) {
        if ($id -and !$names.ContainsKey($id)) { $names[$id]=$id }
    }
    if ($Default) {
        $inherited=$names[$Default] -replace '\s+\(UTC[^)]*\)$',''
        [pscustomobject]@{Value=''; Label="Use default  -  $inherited"}
    }
    $options=foreach ($id in $names.Keys) {
        $value=if ($id -eq $Current) { $Current } else { $id }
        [pscustomobject]@{Value=$value; Label=$names[$id]}
    }
    $options | Sort-Object Label,Value
}

function Read-DsRegionalOption($Kind,$Title,$Current) {
    # Console prompts stay compact even when Windows offers hundreds of keyboard locales.
    if (!$script:Forms) { return Read-DsField $Title $Current }
    $choices=@(Get-DsRegionalOptions $Kind $Current)
    $selected=$choices | Where-Object { $_.Value -eq $Current }
    $hint=switch ($Kind) {
        'Language' { 'Select a display language installed in the chosen Windows image.' }
        'Keyboard' { 'Choose the default keyboard for a language and region.' }
        'TimeZone' { 'Choose the local time zone for this computer.' }
    }
    $label=Read-DsField $Title $selected.Label $choices.Label "$Title`r`n`r`n$hint"
    $match=@($choices | Where-Object { $_.Label -eq $label })
    if ($match.Count -ne 1) { throw "Choose a unique $Title option." }
    $match[0].Value
}
