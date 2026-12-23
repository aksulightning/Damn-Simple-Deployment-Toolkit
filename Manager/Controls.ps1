# Windows Forms helpers shared by the shell and editor dialogs.
function New-DmWindow($Title,$Width,$Height) {
    $form=New-Object Windows.Forms.Form
    $form.Text="DSDT Manager   /   $Title"
    $form.StartPosition='CenterParent'
    $form.Font=New-Object Drawing.Font('Segoe UI',10)
    $form.BackColor=[Drawing.ColorTranslator]::FromHtml('#1D2127')
    $form.ForeColor=[Drawing.Color]::WhiteSmoke
    $form.ClientSize=New-Object Drawing.Size($Width,$Height)
    $form.MinimizeBox=$false
    $form.MaximizeBox=$false
    $form.FormBorderStyle='FixedDialog'
    $form
}

function New-DmControl($Parent,$Kind,$Text,$X,$Y,$Width,$Height,$Style='Normal') {
    $c=New-Object "Windows.Forms.$Kind"
    $c.SetBounds($X,$Y,$Width,$Height)
    $c.ForeColor=$Parent.ForeColor
    $c.BackColor=$Parent.BackColor
    if ($Kind -eq 'Button') {
        $c.FlatStyle='Flat'
        $c.FlatAppearance.BorderSize=0
        $c.Cursor=[Windows.Forms.Cursors]::Hand
        $c.BackColor=[Drawing.ColorTranslator]::FromHtml('#343C47')
        $c.UseMnemonic=$false
    } elseif ($Kind -eq 'Label') {
        $c.UseMnemonic=$false
        $c.AutoEllipsis=$true
        $c.TextAlign='MiddleLeft'
    } elseif ($Kind -in 'TextBox','CheckedListBox','ComboBox') {
        $c.BackColor=[Drawing.ColorTranslator]::FromHtml('#303741')
        if ($Kind -ne 'ComboBox') { $c.BorderStyle='FixedSingle' }
    }
    switch ($Style) {
        'Muted' { $c.ForeColor=[Drawing.ColorTranslator]::FromHtml('#B6C2D0') }
        'Title' { $c.Font=New-Object Drawing.Font('Segoe UI Semibold',18) }
        'Accent' { $c.ForeColor=[Drawing.ColorTranslator]::FromHtml('#FFA557') }
        'Primary' {
            $c.BackColor=[Drawing.ColorTranslator]::FromHtml('#FFA557')
            $c.ForeColor=[Drawing.ColorTranslator]::FromHtml('#191B20')
            $c.Font=New-Object Drawing.Font('Segoe UI Semibold',10)
        }
    }
    $c.Text=$Text
    $Parent.Controls.Add($c)
    $c
}

function Show-DmError($Owner,$Message) {
    [void][Windows.Forms.MessageBox]::Show($Owner,(Protect-DsText $Message),'DSDT Manager','OK','Error')
}

function Confirm-Dm($Owner,$Message) {
    [Windows.Forms.MessageBox]::Show($Owner,$Message,'DSDT Manager','YesNo','Warning','Button2') -eq 'Yes'
}

function Show-DmReport($Owner,$Title,$Text) {
    $form=New-DmWindow $Title 820 500
    try {
        $form.FormBorderStyle='Sizable'
        $form.MinimumSize=New-Object Drawing.Size(540,360)
        $form.MaximizeBox=$true
        $null=New-DmControl $form Label $Title 20 10 770 44 Title
        $box=New-DmControl $form TextBox '' 20 66 780 365
        $box.Multiline=$true
        $box.ReadOnly=$true
        $box.ScrollBars='Both'
        $box.WordWrap=$false
        $box.Height=365
        $box.Font=New-Object Drawing.Font('Consolas',10)
        $box.Anchor='Top,Bottom,Left,Right'
        $box.Text=Protect-DsText $Text
        $box.Select(0,0)
        $close=New-DmControl $form Button 'Close' 690 446 110 36 Primary
        $close.Anchor='Bottom,Right'
        $close.DialogResult='Cancel'
        $form.CancelButton=$close
        [void]$form.ShowDialog($Owner)
    } finally { $form.Dispose() }
}

function Select-DmPath($Button) {
    $tag=$Button.Tag
    $picker=switch ($tag.Kind) {
        'Folder' { New-Object Windows.Forms.FolderBrowserDialog }
        'File' { New-Object Windows.Forms.OpenFileDialog }
        'SaveISO' { New-Object Windows.Forms.SaveFileDialog }
    }
    try {
        if ($tag.Kind -eq 'File') { $picker.Filter='Windows media (*.iso, *.wim, *.esd)|*.iso;*.wim;*.esd' }
        if ($tag.Kind -eq 'SaveISO') { $picker.Filter='ISO image (*.iso)|*.iso' }
        if ($picker.ShowDialog($Button.FindForm()) -eq 'OK') {
            if ($tag.Kind -eq 'Folder') { $tag.Box.Text=$picker.SelectedPath }
            else { $tag.Box.Text=$picker.FileName }
        }
    } finally { $picker.Dispose() }
}

function New-DmEditor($Spec) {
    $height=172
    foreach ($f in $Spec.Fields) {
        $height+=switch ($f.Kind) { 'Indexes' { 172 } 'Lines' { 95 } default { 41 } }
    }
    $height=[math]::Min([int]$height,[math]::Min(700,[Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height-72))
    $form=New-DmWindow $Spec.Title 680 $height
    $form.Tag=@{Fields=$Spec.Fields; Boxes=@{}}
    $null=New-DmControl $form Label $Spec.Title 24 10 630 42 Title
    $null=New-DmControl $form Label $Spec.Hint 24 52 630 42 Muted
    $body=New-DmControl $form Panel '' 24 104 648 ($height-172)
    $body.AutoScroll=$true
    $y=0
    foreach ($field in $Spec.Fields) {
        $null=New-DmControl $body Label $field.Label 0 $y 194 27
        $kind=$field.Kind
        if ($kind -eq 'Check') {
            $box=New-DmControl $body CheckBox 'Enabled' 196 $y 402 27
            $box.Checked=$field.Value
        } elseif ($kind -eq 'Regional') {
            $box=New-DmControl $body ComboBox '' 196 $y 420 27
            $box.FlatStyle='Flat'
            $box.DropDownStyle='DropDownList'
            $box.DropDownWidth=540
            $box.MaxDropDownItems=12
            $box.Items.AddRange([object[]]$field.Options.Label)
            $box.SelectedIndex=[array]::IndexOf([string[]]$field.Options.Value,[string]$field.Value)
            $box.AutoCompleteSource='ListItems'
            $box.AutoCompleteMode='SuggestAppend'
        } elseif ($kind -in 'Choice','Suggest') {
            $box=New-DmControl $body ComboBox '' 196 $y 420 27
            $box.FlatStyle='Flat'
            if ($kind -eq 'Choice') { $box.DropDownStyle='DropDownList' }
            foreach ($option in $field.Options) { [void]$box.Items.Add([string]$option) }
            if ($kind -eq 'Choice') { $box.SelectedItem=[string]$field.Value }
            else { $box.Text=[string]$field.Value }
        } elseif ($kind -eq 'Indexes') {
            $box=New-DmControl $body CheckedListBox '' 196 $y 420 160
            $box.CheckOnClick=$true
            $box.HorizontalScrollbar=$true
            foreach ($entry in $field.Options) {
                [void]$box.Items.Add("$($entry.ImageIndex)   $($entry.ImageName)")
            }
            $y+=131
        } else {
            $box=New-DmControl $body TextBox '' 196 $y 420 27
            if ($kind -eq 'Lines') {
                $box.Multiline=$true
                $box.AcceptsReturn=$true
                $box.ScrollBars='Vertical'
                $box.Height=80
                $y+=54
            }
            $box.Text=[string]$field.Value
            if ($kind -eq 'Fixed') { $box.ReadOnly=$true }
            if ($kind -in 'File','Folder','SaveISO') {
                $box.Width=332
                $pick=New-DmControl $body Button 'Browse' 536 ($y-1) 80 28
                $pick.Tag=@{Kind=$kind; Box=$box}
                $pick.Add_Click({ try { Select-DmPath $this } catch { Show-DmError $this.FindForm() $_.Exception.Message } })
            }
        }
        $form.Tag.Boxes[$field.Key]=$box
        $y+=41
    }
    $cancel=New-DmControl $form Button 'Cancel' 396 ($height-54) 108 36
    $cancel.DialogResult='Cancel'
    $ok=New-DmControl $form Button $Spec.Accept 516 ($height-54) 140 36 Primary
    $ok.DialogResult='OK'
    $form.AcceptButton=$ok
    $form.CancelButton=$cancel
    $form
}

function Get-DmValues($Form) {
    $v=[ordered]@{}
    foreach ($field in $Form.Tag.Fields) {
        $box=$Form.Tag.Boxes[$field.Key]
        $key=$field.Key
        switch ($field.Kind) {
            'Regional' {
                if ($box.SelectedIndex -lt 0) { throw "Select $($field.Label)." }
                $v[$key]=$field.Options[$box.SelectedIndex].Value
            }
            'Check' { $v[$key]=$box.Checked }
            'Lines' { $v[$key]=@($box.Lines | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            'Number' {
                if ($box.Text -notmatch '^\d+$') { throw "Enter a whole number for $($field.Label)." }
                $v[$key]=[int]$box.Text
            }
            'Indexes' {
                $v[$key]=[int[]]@($box.CheckedIndices | ForEach-Object { $field.Options[$_].ImageIndex })
                if (!$v[$key].Count) { throw 'Select one or more indexes.' }
            }
            default { $v[$key]=$box.Text.Trim() }
        }
    }
    $v
}

function Read-DmFields($Owner,$Spec,[scriptblock]$Validate) {
    $dialog=New-DmEditor $Spec
    try {
        while ($dialog.ShowDialog($Owner) -eq 'OK') {
            try {
                $values=Get-DmValues $dialog
                if ($Validate) { & $Validate $values }
                return $values
            } catch { Show-DmError $Owner $_.Exception.Message }
        }
    } finally { $dialog.Dispose() }
}
