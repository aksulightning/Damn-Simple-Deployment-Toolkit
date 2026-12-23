function Initialize-DsUI([switch]$Console) {
    $script:Forms=$false
    if ($Console) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms,System.Drawing
        [Windows.Forms.Application]::EnableVisualStyles()
        $probe=New-Object Windows.Forms.Form
        $probe.Opacity=0
        $probe.Show()
        [Windows.Forms.Application]::DoEvents()
        $probe.Close()
        $probe.Dispose()
        $script:Forms=$true
    } catch { Write-Warning 'Windows Forms unavailable. Using console mode.' }
}

function New-DsControl($Form,$Kind,$Text,$X,$Y,$Width,$Height) {
    $c=New-Object "System.Windows.Forms.$Kind"
    $c.SetBounds($X,$Y,$Width,$Height)
    $c.ForeColor=[Drawing.Color]::White
    $c.BackColor=$Form.BackColor
    $c.Text=$Text
    if ($Kind -eq 'Button') {
        $c.FlatStyle='Flat'
        $c.FlatAppearance.BorderColor=[Drawing.Color]::DarkOrange
        $c.BackColor=[Drawing.Color]::FromArgb(50,53,58)
    }
    if ($Kind -eq 'TextBox') { $c.BackColor=[Drawing.Color]::FromArgb(45,48,53) }
    $Form.Controls.Add($c)
    $c
}

function New-DsForm($Title) {
    $f=New-Object Windows.Forms.Form
    $f.Text="DSDT  |  $Title"
    $f.ClientSize=New-Object Drawing.Size(860,624)
    $f.StartPosition='CenterScreen'
    $f.FormBorderStyle='FixedDialog'
    $f.MaximizeBox=$false
    $f.Font=New-Object Drawing.Font('Segoe UI',10)
    $f.BackColor=[Drawing.Color]::FromArgb(31,34,38)
    $h=New-DsControl $f Label 'Damn Simple Deployment Toolkit' 22 15 810 38
    $h.Font=New-Object Drawing.Font('Segoe UI',18)
    $h.ForeColor=[Drawing.Color]::DarkOrange
    $null=New-DsControl $f Label "Powered by PowerShell & WinPE     |     $Title" 24 57 812 26
    $f
}

function Read-DsField($Title,[string]$Default='',[string[]]$Options=@(),[string]$Detail='',[switch]$Check) {
    if (!$script:Forms) {
        Write-Host "`n$Title" -ForegroundColor Yellow
        if ($Detail) { Write-Host $Detail }
        if ($Check) { $Options=@('Yes','No') }
        for ($i=0;$i -lt $Options.Count;$i++) { Write-Host " $($i+1). $($Options[$i])" }
        $v=Read-Host "Value [$Default] (q cancels, - clears)"
        if ($v -eq 'q') { throw 'Cancelled.' }
        if (!$v) { $v=$Default }
        if ($Options.Count) {
            if ($v -match '^\d+$' -and [int]$v -ge 1 -and [int]$v -le $Options.Count) { return $Options[[int]$v-1] }
            if ($v -notin $Options) { throw 'Choose a listed option.' }
        }
        if ($v -eq '-') { return '' }
        return $v
    }
    $f=New-DsForm $Title
    try {
        $box=New-DsControl $f TextBox '' 24 96 812 350
        $box.Multiline=$true
        $box.ReadOnly=$true
        $box.ScrollBars='Vertical'
        $box.Height=350
        $box.Text=$Detail -replace '\r?\n',"`r`n"
        $buttons=$Options.Count -and (!$Detail -or $Title -eq "Main menu") -and $Options.Count -le 8
        if ($buttons) {
            $box.Visible=[bool]$Detail
            $box.Height=130
            $start=if ($Detail) { 240 } else { 100 }
            for ($i=0;$i -lt $Options.Count;$i++) {
                $b=New-DsControl $f Button $Options[$i] 24 ($start+56*$i) 812 46
                $b.Add_Click({ $this.FindForm().Tag=$this.Text; $this.FindForm().DialogResult='OK' })
            }
        } elseif ($Check) {
            $inputBox=New-DsControl $f CheckBox $Title 24 470 812 35
            $inputBox.Checked=$Default -eq 'Yes'
        } elseif ($Options.Count) {
            $inputBox=New-DsControl $f ComboBox '' 24 470 812 35
            $inputBox.DropDownStyle='DropDownList'
            $inputBox.Items.AddRange([object[]]$Options)
            $inputBox.SelectedItem=$Default
        } else { $inputBox=New-DsControl $f TextBox $Default 24 470 812 35 }
        if (!$buttons) {
            $ok=New-DsControl $f Button 'Continue' 656 553 180 46
            if ($Title -like 'Deploy Windows*') { $ok.Text='Deploy' }
            $ok.DialogResult='OK'
            $f.AcceptButton=$ok
        }
        $cancel=New-DsControl $f Button 'Back' 24 553 130 46
        $cancel.DialogResult='Cancel'
        $f.CancelButton=$cancel
        if ($f.ShowDialog() -ne 'OK') { throw 'Cancelled.' }
        if ($null -ne $f.Tag) { return [string]$f.Tag }
        if ($Check) { if ($inputBox.Checked) { return 'Yes' }; return 'No' }
        if ($Options.Count -and $inputBox.SelectedIndex -lt 0) { throw 'No selection made.' }
        $inputBox.Text
    } finally { $f.Dispose() }
}

function Show-DsMessage([string]$Text) {
    $Text=Protect-DsText $Text
    if ($script:Forms -and $Text.Length -lt 1200) { [void][Windows.Forms.MessageBox]::Show($Text,'DSDT') }
    else { Write-Host $Text; [void](Read-Host 'Press Enter to return') }
}

function Show-DsProgress($Run) {
    if (!$script:Forms) { return }
    $form=New-DsForm 'Progress'
    $form.ControlBox=$false
    $label=New-DsControl $form Label '' 24 96 812 60
    $tasks=New-DsControl $form Label '' 24 164 812 205
    $button=New-DsControl $form Button 'Technical log' 24 378 180 36
    $log=New-DsControl $form TextBox '' 24 427 812 175
    $log.Multiline=$true
    $log.Height=175
    $log.ReadOnly=$true
    $log.ScrollBars='Both'
    $log.Visible=$false
    $button.Tag=$log
    $button.Add_Click({$this.Tag.Visible=!$this.Tag.Visible})
    $Run.Window=@{Form=$form; Label=$label; Tasks=$tasks; Log=$log}
    $form.Show()
}

function Update-DsProgress($Run,[string]$Operation='') {
    if (!$Run.Window) { return }
    $w=$Run.Window
    $elapsed=((Get-Date)-$Run.Started).ToString('hh\:mm\:ss')
    if (!$Operation) { $Operation=$Run.Lines[$Run.Lines.Count-1] }
    $w.Label.Text="$elapsed   |   $($Run.Stage)`r`n$Operation"
    $w.Tasks.Text=($Run.Tasks.GetEnumerator() | ForEach-Object { "$($_.Value)    $($_.Key)" }) -join "`r`n"
    $w.Log.Text=($Run.Lines -join "`r`n")
    $w.Log.SelectionStart=$w.Log.Text.Length
    $w.Log.ScrollToCaret()
    [Windows.Forms.Application]::DoEvents()
}

function Close-DsProgress($Run) {
    if ($Run.Window) { $Run.Window.Form.Dispose(); $Run.Window=$null }
}
