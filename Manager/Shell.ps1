function Update-DmSelection($Ui) {
    $row=$Ui.Grid.CurrentRow
    $Ui.Selected=$null
    $Ui.Detail.Text=''
    if ($row -and $row.Tag) {
        $Ui.Selected=$row.Tag.Item
        $Ui.Detail.Text=$row.Tag.Detail
    }
    foreach ($button in $Ui.Tools.Controls) {
        $button.Enabled=Test-DmAction $Ui.Session $button.Tag $Ui.Selected
    }
}

function Update-DmGrid($Ui) {
    $grid=$Ui.Grid
    $Ui.Loading=$true
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        $needle=$Ui.Filter.Text.Trim()
        foreach ($row in $Ui.View.Rows) {
            if ($needle -and ($row.Cells -join ' ').IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            $index=$grid.Rows.Add([object[]]$row.Cells)
            $grid.Rows[$index].Tag=$row
        }
        $Ui.Empty.Visible=($grid.Rows.Count -eq 0)
        $Ui.Empty.Text=if ($needle) { 'No matching entries.' } else { $Ui.View.Empty }
        $Ui.Status.Text="$($grid.Rows.Count) entries    /    $($Ui.View.Title)"
        if ($grid.Rows.Count) { $grid.CurrentCell=$grid.Rows[0].Cells[0] }
    } finally { $grid.ResumeLayout(); $Ui.Loading=$false }
    Update-DmSelection $Ui
}

function Invoke-DmClick($Button) {
    $ui=$Button.FindForm().Tag
    try { Invoke-DmAction $ui $Button.Tag }
    catch { Show-DmError $ui.Form $_.Exception.Message }
}

function Set-DmPage($Ui,$Page) {
    $view=Get-DmView $Ui.Session $Page
    $Ui.Loading=$true
    try {
        $Ui.Page=$Page
        $Ui.View=$view
        $Ui.Path.Text=$Ui.Session.Path
        $Ui.Title.Text=$view.Title
        $Ui.Hint.Text=$view.Hint
        $Ui.Filter.Clear()
        foreach ($key in $Ui.Nav.Keys) {
            $active=$key -eq $Page
            $nav=$Ui.Nav[$key]
            $nav.BackColor=if ($active) { [Drawing.ColorTranslator]::FromHtml('#39332F') } else { $nav.Parent.BackColor }
            $nav.ForeColor=if ($active) { [Drawing.ColorTranslator]::FromHtml('#FFA557') } else { [Drawing.Color]::Gainsboro }
            if ($active) { $Ui.Marker.Top=$nav.Top }
        }
        while ($Ui.Tools.Controls.Count) { $Ui.Tools.Controls[0].Dispose() }
        $x=0
        foreach ($key in $view.Actions.Keys) {
            $style=if ($x -eq 0) { 'Primary' } else { 'Normal' }
            $button=New-DmControl $Ui.Tools Button $view.Actions[$key] $x 0 116 36 $style
            $button.Tag=$key
            $button.Add_Click({ Invoke-DmClick $this })
            $x+=122
        }
        $Ui.Grid.Columns.Clear()
        foreach ($label in $view.Columns) {
            $index=$Ui.Grid.Columns.Add($label,$label)
            $column=$Ui.Grid.Columns[$index]
            $column.MinimumWidth=68
            $column.FillWeight=if ($index -eq 0 -and $view.Columns.Count -gt 2) { 165 }
                elseif ($label -in 'Index','Enabled','Type') { 68 }
                elseif ($label -in 'Value','Run ID','Folder','Updated') { 175 } else { 112 }
        }
    } finally { $Ui.Loading=$false }
    Update-DmGrid $Ui
}

function New-DmShell($Session) {
    $form=New-DmWindow 'Deployment share' 1140 710
    $form.FormBorderStyle='Sizable'
    $form.StartPosition='CenterScreen'
    $form.MinimizeBox=$true
    $form.MaximizeBox=$true
    $form.MinimumSize=New-Object Drawing.Size(1040,650)
    $ui=@{Form=$form; Session=$Session; Nav=@{}; Loading=$true; Selected=$null}
    $form.Tag=$ui
    $rail=New-DmControl $form Panel '' 0 0 222 710
    $rail.Anchor='Top,Bottom,Left'
    $rail.BackColor=[Drawing.ColorTranslator]::FromHtml('#15191E')
    $logo=New-DmControl $rail Label 'DSDT' 22 17 96 44 Accent
    $logo.Font=New-Object Drawing.Font('Segoe UI',21,[Drawing.FontStyle]::Bold)
    $brand=New-DmControl $rail Label 'Manager' 112 22 104 40
    $brand.Font=New-Object Drawing.Font('Segoe UI',14)
    $y=71
    foreach ($entry in (Get-DmPages).GetEnumerator()) {
        if ($entry.Key -in 'Profiles','Settings','Captures') {
            $group=switch ($entry.Key) { Profiles { 'DEPLOYMENT' } Settings { 'CONFIGURATION' } Captures { 'OPERATIONS' } }
            $heading=New-DmControl $rail Label $group 24 $y 180 32 Muted
            $heading.Font=New-Object Drawing.Font('Segoe UI Semibold',8)
            $y+=29
        }
        $nav=New-DmControl $rail Button $entry.Value 8 $y 206 42
        $nav.TextAlign='MiddleLeft'
        $nav.Padding=New-Object Windows.Forms.Padding(12,0,0,0)
        $nav.BackColor=$rail.BackColor
        $nav.Tag=$entry.Key
        $nav.Add_Click({
            try { Set-DmPage $this.FindForm().Tag $this.Tag }
            catch { Show-DmError $this.FindForm() $_.Exception.Message }
        })
        $ui.Nav[$entry.Key]=$nav
        $y+=42
    }
    $ui.Marker=New-DmControl $rail Panel '' 0 112 4 42
    $ui.Marker.BackColor=$logo.ForeColor
    $mode=if ($Session.ReadOnly) { 'READ ONLY' } else { 'WINDOWS SESSION' }
    $badge=New-DmControl $rail Label $mode 24 650 185 22 Accent
    $badge.Anchor='Bottom,Left'
    $badge.Font=New-Object Drawing.Font('Segoe UI Semibold',9)
    $user=New-DmControl $rail Label ([Security.Principal.WindowsIdentity]::GetCurrent().Name) 24 672 180 23 Muted
    $user.Anchor='Bottom,Left'
    $null=New-DmControl $form Label 'DEPLOYMENT SHARE' 248 12 224 22 Accent
    $ui.Path=New-DmControl $form Label '' 248 35 538 30
    $ui.Path.Anchor='Top,Left,Right'
    $x=805
    foreach ($action in 'Open','Initialize','Refresh') {
        $label=if ($action -eq 'Initialize') { 'New share' } else { $action }
        $btn=New-DmControl $form Button $label $x 21 97 36
        $btn.Anchor='Top,Right'
        $btn.Tag=$action
        $btn.Enabled=Test-DmAction $Session $action $null
        $btn.Add_Click({ Invoke-DmClick $this })
        $x+=106
    }
    $line=New-DmControl $form Panel '' 222 76 918 1
    $line.Anchor='Top,Left,Right'
    $line.BackColor=[Drawing.ColorTranslator]::FromHtml('#343C47')
    $ui.Title=New-DmControl $form Label '' 246 90 860 46 Title
    $ui.Hint=New-DmControl $form Label '' 248 136 864 30 Muted
    $ui.Hint.Anchor='Top,Left,Right'
    $ui.Tools=New-DmControl $form Panel '' 248 180 524 36
    $filterLabel=New-DmControl $form Label 'Filter' 843 184 50 28 Muted
    $filterLabel.Anchor='Top,Right'
    $ui.Filter=New-DmControl $form TextBox '' 894 186 220 28
    $ui.Filter.Anchor='Top,Right'
    $ui.Filter.Add_TextChanged({
        $state=$this.FindForm().Tag
        if (!$state.Loading) { Update-DmGrid $state }
    })
    $grid=New-DmControl $form DataGridView '' 248 232 866 344
    $ui.Grid=$grid
    $grid.Anchor='Top,Bottom,Left,Right'
    $grid.ReadOnly=$true
    $grid.AllowUserToAddRows=$false
    $grid.AllowUserToDeleteRows=$false
    $grid.AllowUserToResizeRows=$false
    $grid.MultiSelect=$false
    $grid.SelectionMode='FullRowSelect'
    $grid.RowHeadersVisible=$false
    $grid.AutoSizeColumnsMode='Fill'
    $grid.BorderStyle='None'
    $grid.CellBorderStyle='SingleHorizontal'
    $grid.ColumnHeadersBorderStyle='None'
    $grid.ColumnHeadersHeightSizeMode='DisableResizing'
    $grid.ColumnHeadersHeight=40
    $grid.RowTemplate.Height=42
    $grid.EnableHeadersVisualStyles=$false
    $grid.GridColor=$form.BackColor
    $grid.BackgroundColor=[Drawing.ColorTranslator]::FromHtml('#242A32')
    $grid.ColumnHeadersDefaultCellStyle.BackColor=$line.BackColor
    $grid.ColumnHeadersDefaultCellStyle.ForeColor=[Drawing.Color]::WhiteSmoke
    $grid.ColumnHeadersDefaultCellStyle.SelectionBackColor=$line.BackColor
    $grid.DefaultCellStyle.Padding=New-Object Windows.Forms.Padding(6,0,0,0)
    $grid.DefaultCellStyle.BackColor=$grid.BackgroundColor
    $grid.DefaultCellStyle.ForeColor=[Drawing.Color]::WhiteSmoke
    $grid.AlternatingRowsDefaultCellStyle.BackColor=[Drawing.ColorTranslator]::FromHtml('#292F38')
    $grid.DefaultCellStyle.SelectionBackColor=[Drawing.ColorTranslator]::FromHtml('#57402F')
    $grid.DefaultCellStyle.SelectionForeColor=[Drawing.Color]::White
    $grid.Add_SelectionChanged({
        $state=$this.FindForm().Tag
        if ($state -and !$state.Loading) { Update-DmSelection $state }
    })
    $grid.Add_CellDoubleClick({
        param($sender,$eventArgs)
        $state=$sender.FindForm().Tag
        if ($eventArgs.RowIndex -lt 0) { return }
        $key=@{Profiles='Edit'; Images='Image'; Settings='Settings'; Users='Bootstrap'; Domain='Domain'; Logs='ReadLog'}[$state.Page]
        if ($key) {
            foreach ($button in $state.Tools.Controls) { if ($button.Tag -eq $key) { $button.PerformClick(); break } }
        }
    })
    $ui.Empty=New-DmControl $form Label '' 262 300 834 88 Muted
    $ui.Empty.Anchor='Top,Left,Right'
    $ui.Empty.BackColor=$grid.BackgroundColor
    $ui.Empty.TextAlign='MiddleCenter'
    $ui.Empty.BringToFront()
    $ui.Detail=New-DmControl $form Label '' 248 585 866 70
    $ui.Detail.Anchor='Bottom,Left,Right'
    $ui.Status=New-DmControl $form Label '' 248 664 866 28 Muted
    $ui.Status.Anchor='Bottom,Left,Right'
    $screen=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Width=[Math]::Min($form.Width,$screen.Width)
    $form.Height=[Math]::Min($form.Height,$screen.Height)
    Set-DmPage $ui 'Profiles'
    $ui
}
