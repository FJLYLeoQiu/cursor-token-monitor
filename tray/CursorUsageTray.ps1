# Cursor Usage Monitor - Windows Taskbar & System Tray
# Auto-detects Cursor token, supports new percentage-based quotas (Premium / Super / Pro)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Write-Host "=== Cursor Usage Monitor (Taskbar & Tray) ===" -ForegroundColor Cyan

$script:done = $false
$script:lastIcon = $null
$script:provider = "cursor" # "cursor" | "antigravity"
$script:syncingCombo = $false

# ---------- Floating Window Setup ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = "Cursor Token Cockpit"
$form.Size = New-Object System.Drawing.Size(270, 160)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
$form.TopMost = $true
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$form.BackColor = [System.Drawing.Color]::FromArgb(24, 24, 28)
$form.ShowInTaskbar = $false
$form.Opacity = 0.94

# Prevent form closing from destroying it, just hide
$form.add_FormClosing({
    param($sender, $e)
    if (-not $script:done) {
        $e.Cancel = $true
        $form.Hide()
    }
})

$container = New-Object System.Windows.Forms.Panel
$container.Dock = [System.Windows.Forms.DockStyle]::Fill
$container.Padding = New-Object System.Windows.Forms.Padding(12, 10, 12, 10)
$form.Controls.Add($container)

$headerPanel = New-Object System.Windows.Forms.Panel
$headerPanel.Dock = [System.Windows.Forms.DockStyle]::Top
$headerPanel.Height = 24
$container.Controls.Add($headerPanel)

$providerCombo = New-Object System.Windows.Forms.ComboBox
$providerCombo.Dock = [System.Windows.Forms.DockStyle]::Right
$providerCombo.Width = 104
$providerCombo.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$providerCombo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$providerCombo.BackColor = [System.Drawing.Color]::FromArgb(38, 38, 46)
$providerCombo.ForeColor = [System.Drawing.Color]::FromArgb(220, 220, 235)
$providerCombo.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
[void]$providerCombo.Items.Add("Cursor")
[void]$providerCombo.Items.Add("Antigravity")
$providerCombo.SelectedIndex = 0
$headerPanel.Controls.Add($providerCombo)

$titleLabel = New-Object System.Windows.Forms.Label
$titleLabel.Dock = [System.Windows.Forms.DockStyle]::Fill
$titleLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$titleLabel.ForeColor = [System.Drawing.Color]::FromArgb(160, 160, 180)
$titleLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$titleLabel.Text = "CURSOR USAGE"
$headerPanel.Controls.Add($titleLabel)

$contentLabel = New-Object System.Windows.Forms.Label
$contentLabel.Dock = [System.Windows.Forms.DockStyle]::Fill
$contentLabel.Font = New-Object System.Drawing.Font("Consolas", 10, [System.Drawing.FontStyle]::Regular)
$contentLabel.ForeColor = [System.Drawing.Color]::White
$contentLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$contentLabel.Text = "Connecting to Cursor API..."
$container.Controls.Add($contentLabel)

$footerLabel = New-Object System.Windows.Forms.Label
$footerLabel.Dock = [System.Windows.Forms.DockStyle]::Bottom
$footerLabel.Height = 18
$footerLabel.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Regular)
$footerLabel.ForeColor = [System.Drawing.Color]::FromArgb(120, 120, 140)
$footerLabel.Text = "Click tray icon to toggle"
$container.Controls.Add($footerLabel)

# Position near taskbar bottom-right
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$defaultX = [Math]::Max(20, $screen.Right - 290)
$defaultY = [Math]::Max(20, $screen.Bottom - 180)
$form.Location = New-Object System.Drawing.Point($defaultX, $defaultY)

# Dragging support
$script:dragging = $false
$script:dragOffset = $null
$dragControls = @($form, $container, $titleLabel, $contentLabel, $footerLabel)
foreach ($c in $dragControls) {
    $c.add_MouseDown({
        $script:dragging = $true
        $script:dragOffset = $form.PointToClient([System.Windows.Forms.Cursor]::Position)
    })
    $c.add_MouseMove({
        if ($script:dragging) {
            $p = [System.Windows.Forms.Cursor]::Position
            $form.Location = New-Object System.Drawing.Point(($p.X - $script:dragOffset.X), ($p.Y - $script:dragOffset.Y))
        }
    })
    $c.add_MouseUp({ $script:dragging = $false })
}

# ---------- System Tray Icon ----------
$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = [System.Drawing.SystemIcons]::Application
$notify.Text = "Cursor Token Monitor"
$notify.Visible = $true

# Left click or double click on tray icon toggles the floating window
$notify.add_Click({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        Toggle-Window
    }
})

$notify.add_DoubleClick({
    param($s, $e)
    Toggle-Window
})

function Toggle-Window {
    if ($form.Visible) {
        $form.Hide()
    } else {
        $form.Show()
        $form.Activate()
        $form.BringToFront()
    }
}

# Tray Context Menu
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$itemRefresh = $menu.Items.Add("Refresh Usage")
$itemToggle  = $menu.Items.Add("Show/Hide Widget")
$menu.Items.Add("-") | Out-Null
$itemProvCursor = $menu.Items.Add("Provider: Cursor")
$itemProvAg     = $menu.Items.Add("Provider: Antigravity")
$itemProvCursor.Checked = $true
$itemProvAg.Checked = $false
$menu.Items.Add("-") | Out-Null
$itemWeb     = $menu.Items.Add("Open Cursor Dashboard (Web)")
$menu.Items.Add("-") | Out-Null
$itemExit    = $menu.Items.Add("Exit")

$notify.ContextMenuStrip = $menu

function Set-Provider([string]$next) {
    $script:provider = if ($next -eq "antigravity") { "antigravity" } else { "cursor" }
    $itemProvCursor.Checked = ($script:provider -eq "cursor")
    $itemProvAg.Checked     = ($script:provider -eq "antigravity")
    $script:syncingCombo = $true
    try {
        $providerCombo.SelectedIndex = if ($script:provider -eq "antigravity") { 1 } else { 0 }
    } finally {
        $script:syncingCombo = $false
    }
    Update-Usage
}

$providerCombo.add_SelectedIndexChanged({
    if ($script:syncingCombo) { return }
    $sel = "$($providerCombo.SelectedItem)"
    if ($sel -eq "Antigravity") { Set-Provider "antigravity" }
    else { Set-Provider "cursor" }
})
$itemProvCursor.add_Click({ Set-Provider "cursor" })
$itemProvAg.add_Click({ Set-Provider "antigravity" })
$itemRefresh.add_Click({ Update-Usage })
$itemToggle.add_Click({ Toggle-Window })
$itemWeb.add_Click({
    [System.Diagnostics.Process]::Start("https://cursor.com/dashboard/spending") | Out-Null
})
$itemExit.add_Click({
    $script:done = $true
})

# ---------- Dynamic Icon Generator ----------
function Update-TrayIcon([double]$pct, [string]$status) {
    try {
        $bmp = New-Object System.Drawing.Bitmap(16, 16)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        $bgColor = [System.Drawing.Color]::FromArgb(40, 160, 90) # Green
        if ($status -eq "critical") {
            $bgColor = [System.Drawing.Color]::FromArgb(220, 60, 60) # Red
        } elseif ($status -eq "warning") {
            $bgColor = [System.Drawing.Color]::FromArgb(230, 150, 30) # Orange
        }

        $brushBg = New-Object System.Drawing.SolidBrush($bgColor)
        $g.FillRectangle($brushBg, 0, 0, 16, 16)

        $text = "$([Math]::Round($pct))%"
        if ($pct -lt 1) { $text = "0%" }
        elseif ($pct -ge 100) { $text = "99+" }

        $font = New-Object System.Drawing.Font("Segoe UI", 7, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
        $brushText = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
        $sf = New-Object System.Drawing.StringFormat
        $sf.Alignment = [System.Drawing.StringAlignment]::Center
        $sf.LineAlignment = [System.Drawing.StringAlignment]::Center

        $rect = New-Object System.Drawing.RectangleF(0, 0, 16, 16)
        $g.DrawString($text, $font, $brushText, $rect, $sf)

        $hIcon = $bmp.GetHicon()
        $newIcon = [System.Drawing.Icon]::FromHandle($hIcon)
        
        $old = $script:lastIcon
        $notify.Icon = $newIcon
        $script:lastIcon = $newIcon
        
        if ($old) {
            # Clean up old GDI handles
            $old.Dispose()
        }
        $bmp.Dispose()
        $g.Dispose()
    } catch {
        # Fallback to standard icon if dynamic draw fails
        if ($status -eq "critical") { $notify.Icon = [System.Drawing.SystemIcons]::Error }
        elseif ($status -eq "warning") { $notify.Icon = [System.Drawing.SystemIcons]::Warning }
        else { $notify.Icon = [System.Drawing.SystemIcons]::Information }
    }
}

# ---------- Token & API Logic ----------
function Unprotect-CursorToken([string]$rawToken) {
    $t = $rawToken.Trim()
    if (-not $t.StartsWith("cursor-safe-storage:v1:")) {
        return $t
    }
    $localStatePath = Join-Path $env:APPDATA "Cursor\Local State"
    if (-not (Test-Path $localStatePath)) {
        throw "Cursor Local State not found at $localStatePath"
    }
    $localState = Get-Content $localStatePath -Raw | ConvertFrom-Json
    $encKeyB64 = $localState.os_crypt.encrypted_key
    if (-not $encKeyB64) {
        throw "Cursor os_crypt.encrypted_key missing in Local State"
    }
    $encKeyBytes = [Convert]::FromBase64String($encKeyB64)
    $dpapiBlob = $encKeyBytes[5..($encKeyBytes.Length - 1)]
    Add-Type -AssemblyName System.Security
    $masterKey = [System.Security.Cryptography.ProtectedData]::Unprotect(
        $dpapiBlob,
        $null,
        [System.Security.Cryptography.DataProtectionScope]::CurrentUser
    )
    $b64Payload = $t.Substring("cursor-safe-storage:v1:".Length)

    if (Get-Command node -ErrorAction SilentlyContinue) {
        $prevMk = $env:CTM_MK_HEX
        $prevCt = $env:CTM_CT_B64
        try {
            $env:CTM_MK_HEX = [BitConverter]::ToString($masterKey).Replace("-", "")
            $env:CTM_CT_B64 = $b64Payload
            $dec = & node -e "const c=require('crypto');const buf=Buffer.from(process.env.CTM_CT_B64,'base64');const key=Buffer.from(process.env.CTM_MK_HEX,'hex');const d=c.createDecipheriv('aes-256-gcm',key,buf.subarray(3,15));d.setAuthTag(buf.subarray(buf.length-16));process.stdout.write(Buffer.concat([d.update(buf.subarray(15,buf.length-16)),d.final()]).toString('utf8'));" 2>$null
            if ($dec) { return $dec.Trim() }
        } finally {
            $env:CTM_MK_HEX = $prevMk
            $env:CTM_CT_B64 = $prevCt
        }
    }
    throw "Cannot decrypt cursor-safe-storage token (Node.js required)"
}

function Get-CursorToken {
    $dbPath = Join-Path $env:APPDATA "Cursor\User\globalStorage\state.vscdb"
    if (-not (Test-Path $dbPath)) { throw "Cursor DB not found at $dbPath" }

    # 1. Bundled sqlite3.exe in extension media folder
    $bundledSqlite = Join-Path $PSScriptRoot "..\media\vendor\sqlite\win32-x64\sqlite3.exe"
    if (Test-Path $bundledSqlite) {
        $token = & $bundledSqlite $dbPath "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken';" 2>$null
        if ($token) { return Unprotect-CursorToken $token }
    }

    # 2. System sqlite3
    if (Get-Command sqlite3 -ErrorAction SilentlyContinue) {
        $token = & sqlite3 $dbPath "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken';" 2>$null
        if ($token) { return Unprotect-CursorToken $token }
    }

    # 3. Node.js built-in sqlite
    if (Get-Command node -ErrorAction SilentlyContinue) {
        $nodeCode = "const { DatabaseSync } = require('node:sqlite'); const db = new DatabaseSync('$($dbPath.Replace('\', '/'))', { readOnly: true }); const r = db.prepare('SELECT value FROM ItemTable WHERE key = ?').get('cursorAuth/accessToken'); console.log(r ? r.value : ''); db.close();"
        $token = & node -e $nodeCode 2>$null
        if ($token) { return Unprotect-CursorToken $token }
    }

    # 4. Python sqlite3
    if (Get-Command python -ErrorAction SilentlyContinue) {
        $pyCode = "import sqlite3; con=sqlite3.connect(r'$dbPath'); cur=con.cursor(); cur.execute('SELECT value FROM ItemTable WHERE key=''cursorAuth/accessToken'''); r=cur.fetchone(); print(r[0] if r else ''); con.close()"
        $token = & python -c $pyCode 2>$null
        if ($token) { return Unprotect-CursorToken $token }
    }

    throw "Cannot read Cursor token from state.vscdb"
}

function Invoke-CursorApi {
    param($url, $token)
    try {
        $headers = @{
            Authorization = "Bearer $token"
            "Content-Type" = "application/json"
            "Connect-Protocol-Version" = "1"
            "User-Agent" = "cursor-usage-tray"
        }
        return Invoke-RestMethod -Uri $url -Method Post -Headers $headers -Body "{}" -TimeoutSec 15
    } catch {
        Write-Host "API call failed ($url): $($_.Exception.Message)" -ForegroundColor Yellow
        return $null
    }
}

function Format-Pct([double]$val) {
    if ($val -lt 10) {
        return "{0:N1}%" -f $val
    }
    return "{0:N0}%" -f $val
}

function Parse-ResetDate($val) {
    if ($null -eq $val -or "$val".Trim() -eq "") { return $null }
    if ($val.seconds) {
        try {
            $sec = [double]$val.seconds
            $origin = [DateTime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
            return $origin.AddSeconds($sec).ToLocalTime()
        } catch {}
    }
    $num = 0.0
    if ([double]::TryParse("$val", [ref]$num)) {
        if ($num -gt 1000000000000) {
            $origin = [DateTime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
            return $origin.AddMilliseconds($num).ToLocalTime()
        } elseif ($num -gt 1000000000) {
            $origin = [DateTime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
            return $origin.AddSeconds($num).ToLocalTime()
        }
    }
    try {
        $parsed = [DateTime]::Parse("$val")
        return $parsed.ToLocalTime()
    } catch {}
    return $null
}

function Get-AntigravityUsage {
    $candidates = @()
    $cmd = Get-Command agy -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += (Join-Path $env:LOCALAPPDATA "agy\bin\agy.exe")
    $candidates += (Join-Path $env:LOCALAPPDATA "Programs\agy\agy.exe")

    foreach ($bin in ($candidates | Select-Object -Unique)) {
        if (-not $bin -or -not (Test-Path $bin)) { continue }
        try {
            $raw = & $bin usage --json 2>$null
            if ($raw) {
                $json = $raw | ConvertFrom-Json
                $groups = $json.command.data.groups
                if ($groups -and $groups.Count -gt 0) {
                    return @{ Source = "agy-cli"; Groups = $groups }
                }
            }
        } catch {}
    }

    # Fallback: Antigravity Language Server local RPC (GetUserStatus)
    $proc = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "language_server" -and $_.CommandLine -match "csrf_token" } |
        Select-Object -First 1
    if ($proc -and $proc.CommandLine -match "--csrf_token[=\s]+([^\s`"]+)" ) {
        $csrf = $Matches[1]
        if ($proc.CommandLine -match "--extension_server_port[=\s]+(\d+)") {
            $port = $Matches[1]
            $prevCb = [System.Net.ServicePointManager]::ServerCertificateValidationCallback
            try {
                [System.Net.ServicePointManager]::ServerCertificateValidationCallback = { $true }
                $body = '{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"}}'
                $headers = @{
                    "Content-Type" = "application/json"
                    "Connect-Protocol-Version" = "1"
                    "X-Codeium-Csrf-Token" = $csrf
                }
                $resp = Invoke-RestMethod -Uri "https://127.0.0.1:$port/exa.language_server_pb.LanguageServerService/GetUserStatus" -Method Post -Headers $headers -Body $body -TimeoutSec 5
                if ($resp -and $resp.userStatus) {
                    return @{ Source = "language-server"; UserStatus = $resp.userStatus }
                }
            } finally {
                [System.Net.ServicePointManager]::ServerCertificateValidationCallback = $prevCb
            }
        }
    }

    throw "Antigravity not detected (sign in to 'agy' CLI or run Antigravity IDE)"
}

function Update-AntigravityUsage {
    Write-Host "Fetching Antigravity (Gemini) usage..." -ForegroundColor Yellow
    $ag = Get-AntigravityUsage
    $titleLabel.Text = "ANTIGRAVITY · GEMINI"

    $fiveHUsed = $null
    $weeklyUsed = $null
    $resetDate = $null
    $models = @()

    if ($ag.Source -eq "agy-cli") {
        foreach ($g in $ag.Groups) {
            if ($g.description -match "Models within this group:\s*(.+)$") {
                $models += ($Matches[1] -split "[,;]" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            }
            foreach ($b in $g.buckets) {
                $rem = [Math]::Max(0, [Math]::Min(100, [double]$b.remaining_fraction * 100.0))
                $used = [Math]::Max(0, [Math]::Min(100, 100.0 - $rem))
                if ($b.window -eq "5h") { $fiveHUsed = $used }
                elseif ($b.window -eq "weekly") {
                    $weeklyUsed = $used
                    if ($b.reset_time) { $resetDate = Parse-ResetDate $b.reset_time }
                }
                if (-not $resetDate -and $b.reset_time) { $resetDate = Parse-ResetDate $b.reset_time }
            }
        }
    } else {
        $configs = $ag.UserStatus.cascadeModelConfigData.clientModelConfigs
        $maxUsed = 0.0
        foreach ($c in $configs) {
            if ($c.label) { $models += $c.label }
            if ($c.quotaInfo -and $null -ne $c.quotaInfo.remainingFraction) {
                $used = [Math]::Max(0, [Math]::Min(100, (1.0 - [double]$c.quotaInfo.remainingFraction) * 100.0))
                if ($used -gt $maxUsed) { $maxUsed = $used }
                if (-not $resetDate -and $c.quotaInfo.resetTime) { $resetDate = Parse-ResetDate $c.quotaInfo.resetTime }
            }
        }
        $weeklyUsed = $maxUsed
    }

    $vals = @($fiveHUsed, $weeklyUsed) | Where-Object { $null -ne $_ }
    $maxPct = if ($vals.Count -gt 0) { ($vals | Measure-Object -Maximum).Maximum } else { 0.0 }

    $status = "safe"
    if ($maxPct -ge 85) { $status = "critical" }
    elseif ($maxPct -ge 65) { $status = "warning" }

    $h5Text = if ($null -ne $fiveHUsed) { Format-Pct $fiveHUsed } else { "-" }
    $wkText = if ($null -ne $weeklyUsed) { Format-Pct $weeklyUsed } else { "-" }
    $mText  = if ($models.Count -gt 0) { ($models | Select-Object -Unique | Select-Object -First 2) -join ", " } else { "Gemini" }

    $rText = "-"
    if ($resetDate) {
        $daysLeft = [Math]::Max(0, [int][Math]::Ceiling(($resetDate - (Get-Date)).TotalDays))
        $rText = "{0} ({1}d)" -f $resetDate.ToString("yyyy-MM-dd"), $daysLeft
    }

    $contentLabel.Text = "5h Limit: {0}`r`nWeekly:   {1}`r`nModels:   {2}`r`nReset:    {3}" -f $h5Text, $wkText, $mText, $rText
    if ($status -eq "critical") {
        $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 110, 110)
    } elseif ($status -eq "warning") {
        $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 200, 80)
    } else {
        $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(120, 230, 140)
    }

    $tip = "AG Gemini | 5h: {0} | Wk: {1}" -f $h5Text, $wkText
    if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }
    $notify.Text = $tip

    Update-TrayIcon $maxPct $status
    $footerLabel.Text = "AG updated at $(Get-Date -Format 'HH:mm:ss')"
    Write-Host ("Success [AG]: 5h {0} | Weekly {1} | Models: {2}" -f $h5Text, $wkText, $mText) -ForegroundColor Green
}

function Update-Usage {
    try {
        if ($script:provider -eq "antigravity") {
            Update-AntigravityUsage
            return
        }
        Write-Host "Fetching Cursor usage..." -ForegroundColor Yellow
        $token = Get-CursorToken
        $period = Invoke-CursorApi "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage" $token
        $sand   = Invoke-CursorApi "https://api2.cursor.sh/aiserver.v1.DashboardService/GetSandUsageStatus" $token
        $plan   = Invoke-CursorApi "https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo" $token

        $planName = if ($plan -and $plan.planInfo -and $plan.planInfo.planName) { $plan.planInfo.planName } else { "Cursor" }
        $titleLabel.Text = "$($planName.ToUpper()) USAGE"

        $cursorPct = 0.0
        $otherPct  = 0.0
        $totalPct  = 0.0
        if ($period -and $period.planUsage) {
            if ($null -ne $period.planUsage.autoPercentUsed)  { $cursorPct = [double]$period.planUsage.autoPercentUsed }
            if ($null -ne $period.planUsage.apiPercentUsed)   { $otherPct  = [double]$period.planUsage.apiPercentUsed }
            if ($null -ne $period.planUsage.totalPercentUsed) { $totalPct  = [double]$period.planUsage.totalPercentUsed }
            else { $totalPct = [Math]::Max($cursorPct, $otherPct) }
        }

        $botPct = 0.0
        if ($sand) {
            if ($null -ne $sand.usagePercent) { $botPct = [double]$sand.usagePercent }
            elseif ($null -ne $sand.usage_percent) { $botPct = [double]$sand.usage_percent }
        }

        $resetDate = $null
        if ($period -and $period.billingCycleEnd) {
            $resetDate = Parse-ResetDate $period.billingCycleEnd
        } elseif ($sand -and ($sand.nextResetTimestampUtc -or $sand.next_reset_timestamp_utc)) {
            $rawBotReset = if ($sand.nextResetTimestampUtc) { $sand.nextResetTimestampUtc } else { $sand.next_reset_timestamp_utc }
            $resetDate = Parse-ResetDate $rawBotReset
        }

        $rText = "-"
        if ($resetDate) {
            $daysLeft = [Math]::Max(0, [int][Math]::Ceiling(($resetDate - (Get-Date)).TotalDays))
            $dateStr = $resetDate.ToString("yyyy-MM-dd")
            $rText = "{0} ({1}d)" -f $dateStr, $daysLeft
        }

        $maxPct = [Math]::Max($totalPct, [Math]::Max($cursorPct, [Math]::Max($otherPct, $botPct)))
        $status = "safe"
        if ($maxPct -ge 85) { $status = "critical" }
        elseif ($maxPct -ge 65) { $status = "warning" }

        # Update Floating Window Label
        $cText = Format-Pct $cursorPct
        $oText = Format-Pct $otherPct
        $bText = Format-Pct $botPct
        $tText = Format-Pct $totalPct

        $contentLabel.Text = "Cursor:   {0}`r`nOther:    {1}`r`nGrokBot:  {2}`r`nReset:    {3}" -f $cText, $oText, $bText, $rText
        if ($status -eq "critical") {
            $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 110, 110)
        } elseif ($status -eq "warning") {
            $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 200, 80)
        } else {
            $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(120, 230, 140)
        }

        # Update Taskbar NotifyIcon Tooltip (Max 63 chars on older Windows, 127 on Win10/11)
        $tip = if ($resetDate) {
            $resetShort = $resetDate.ToString("MM-dd")
            "Cursor: {0} | Other: {1} | Reset: {2}" -f $cText, $oText, $resetShort
        } else {
            "Cursor: {0} | Other: {1} | Bot: {2}" -f $cText, $oText, $bText
        }
        if ($tip.Length -gt 63) {
            $tip = "Cursor: {0} | Other: {1}" -f $cText, $oText
        }
        $notify.Text = $tip

        # Update Dynamic Number Icon on Taskbar
        Update-TrayIcon $maxPct $status

        $footerLabel.Text = "Updated at $(Get-Date -Format 'HH:mm:ss')"
        Write-Host ("Success: Cursor {0} | Other {1} | Bot {2} | Reset {3}" -f $cText, $oText, $bText, $rText) -ForegroundColor Green
    } catch {
        $msg = $_.Exception.Message
        $contentLabel.Text = "Error: $msg"
        $contentLabel.ForeColor = [System.Drawing.Color]::FromArgb(255, 110, 110)
        $notify.Text = "Cursor: Error"
        Write-Host "Error updating usage: $msg" -ForegroundColor Red
    }
}

# Initial fetch
Update-Usage

# Auto-refresh timer every 3 minutes (180,000 ms)
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 180000
$timer.add_Tick({ Update-Usage })
$timer.Start()

# Default show floating window on start
$form.Show()
$form.Activate()
$form.BringToFront()

Write-Host "Tray monitor running. Left-click tray icon to toggle floating window, right-click to exit." -ForegroundColor Cyan

try {
    while (-not $script:done) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 100
    }
} finally {
    Write-Host "Exiting Cursor Usage Tray..." -ForegroundColor Cyan
    $timer.Stop()
    $notify.Visible = $false
    $notify.Dispose()
    if ($script:lastIcon) { $script:lastIcon.Dispose() }
    $form.Close()
}
