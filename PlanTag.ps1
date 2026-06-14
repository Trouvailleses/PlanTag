param(
  [switch]$SelfTest,
  [switch]$SelfTestAdd,
  [string]$VisualOut
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$AppName = "PlanTag"
$AppDir = Join-Path $env:APPDATA $AppName
$DataFile = Join-Path $AppDir "plans.json"
$SettingsFile = Join-Path $AppDir "settings.json"
$ErrorLogFile = Join-Path $AppDir "error.log"
New-Item -ItemType Directory -Force -Path $AppDir | Out-Null

$Colors = @{
  Bg     = "#F8F4DF"
  Panel  = "#FFF9DC"
  Line   = "#DACD93"
  Text   = "#312D1D"
  Muted  = "#81795E"
  Accent = "#2F7D65"
  Warn   = "#B55B2E"
  Done   = "#928B75"
}

$Plans = @()
$Settings = $null
$ReminderWindows = @{}

function New-PlanId {
  [guid]::NewGuid().ToString()
}

function Write-AppLog($Message) {
  try {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message"
    Add-Content -LiteralPath $ErrorLogFile -Value $line -Encoding UTF8
  } catch {
  }
}

function Show-AppError($Message) {
  Write-AppLog $Message
  try {
    if ($script:Footer) { $script:Footer.Text = $Message }
    [System.Windows.MessageBox]::Show($script:Window, "$Message`n`n日志：$ErrorLogFile", "PlanTag 出错", "OK", "Error") | Out-Null
  } catch {
  }
}

function Invoke-Safe([scriptblock]$Action, [string]$Context) {
  try {
    & $Action
  } catch {
    Show-AppError "$Context：$($_.Exception.Message)"
  }
}

function Read-JsonFile($Path, $Default) {
  if (-not (Test-Path -LiteralPath $Path)) { return $Default }
  try {
    $text = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($text)) { return $Default }
    return $text | ConvertFrom-Json
  } catch {
    return $Default
  }
}

function Normalize-Plan($Plan) {
  if (-not $Plan.id) { $Plan | Add-Member -NotePropertyName id -NotePropertyValue (New-PlanId) -Force }
  if (-not $Plan.title) { $Plan | Add-Member -NotePropertyName title -NotePropertyValue "" -Force }
  if (-not $Plan.due_at) { $Plan | Add-Member -NotePropertyName due_at -NotePropertyValue ((Get-Date).ToString("s")) -Force }
  if ($null -eq $Plan.done) { $Plan | Add-Member -NotePropertyName done -NotePropertyValue $false -Force }
  if (-not $Plan.created_at) { $Plan | Add-Member -NotePropertyName created_at -NotePropertyValue ((Get-Date).ToString("s")) -Force }
  if ($Plan.PSObject.Properties.Name -notcontains "done_at") { $Plan | Add-Member -NotePropertyName done_at -NotePropertyValue $null -Force }
  if ($Plan.PSObject.Properties.Name -notcontains "reminded_at") { $Plan | Add-Member -NotePropertyName reminded_at -NotePropertyValue $null -Force }
  if ($Plan.PSObject.Properties.Name -notcontains "snoozed_until") { $Plan | Add-Member -NotePropertyName snoozed_until -NotePropertyValue $null -Force }
  return $Plan
}

function Load-Plans {
  $raw = Read-JsonFile $DataFile @()
  $script:Plans = @(@($raw) | ForEach-Object { Normalize-Plan $_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_.title) })
}

function Save-Plans {
  $script:Plans | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $DataFile -Encoding UTF8
}

function Load-Settings {
  $raw = Read-JsonFile $SettingsFile ([pscustomobject]@{})
  $script:Settings = [ordered]@{
    topmost = $true
    width = 320
    height = 380
    left = 80
    top = 80
  }
  foreach ($prop in $raw.PSObject.Properties) {
    if ($script:Settings.Contains($prop.Name)) {
      $script:Settings[$prop.Name] = $prop.Value
    }
  }
  if ([double]$script:Settings.width -lt 300 -or [double]$script:Settings.width -gt 340) { $script:Settings.width = 320 }
  if ([double]$script:Settings.height -lt 320 -or [double]$script:Settings.height -gt 460) { $script:Settings.height = 380 }
}

function Save-Settings {
  if (-not $script:Window) { return }
  $script:Settings.topmost = [bool]$script:Window.Topmost
  $script:Settings.width = [int]$script:Window.Width
  $script:Settings.height = [int]$script:Window.Height
  $script:Settings.left = [int]$script:Window.Left
  $script:Settings.top = [int]$script:Window.Top
  ([pscustomobject]$script:Settings) | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $SettingsFile -Encoding UTF8
}

function Parse-Due([string]$Text) {
  $value = $Text.Trim().Replace("＋", "+")
  $now = Get-Date
  if ([string]::IsNullOrWhiteSpace($value)) { throw "请输入时间" }

  if ($value -match '^\+(\d+)([mhd]?)$') {
    $amount = [int]$Matches[1]
    switch ($Matches[2]) {
      "h" { return $now.AddHours($amount) }
      "d" { return $now.AddDays($amount) }
      default { return $now.AddMinutes($amount) }
    }
  }

  $prefixes = @(
    @{ Name = "今天"; Days = 0 },
    @{ Name = "明天"; Days = 1 },
    @{ Name = "后天"; Days = 2 }
  )
  foreach ($prefix in $prefixes) {
    if ($value.StartsWith($prefix.Name)) {
      $tail = $value.Substring($prefix.Name.Length).Trim()
      if ([string]::IsNullOrWhiteSpace($tail)) { $tail = "09:00" }
      if ($tail -notmatch '^(\d{1,2}):(\d{2})$') { throw "$($prefix.Name) 的格式示例：$($prefix.Name) 09:30" }
      return [datetime]::new($now.Year, $now.Month, $now.Day, [int]$Matches[1], [int]$Matches[2], 0).AddDays($prefix.Days)
    }
  }

  if ($value -match '^(\d{4})[-/](\d{1,2})[-/](\d{1,2})\s+(\d{1,2}):(\d{2})$') {
    return [datetime]::new([int]$Matches[1], [int]$Matches[2], [int]$Matches[3], [int]$Matches[4], [int]$Matches[5], 0)
  }
  if ($value -match '^(\d{1,2})[-/](\d{1,2})\s+(\d{1,2}):(\d{2})$') {
    $due = [datetime]::new($now.Year, [int]$Matches[1], [int]$Matches[2], [int]$Matches[3], [int]$Matches[4], 0)
    if ($due -lt $now.AddMinutes(-1)) { $due = $due.AddYears(1) }
    return $due
  }
  if ($value -match '^(\d{1,2}):(\d{2})$') {
    $due = [datetime]::new($now.Year, $now.Month, $now.Day, [int]$Matches[1], [int]$Matches[2], 0)
    if ($due -lt $now) { $due = $due.AddDays(1) }
    return $due
  }
  throw "时间格式示例：09:30、明天 09:30、06-20 18:00、2026-06-20 18:00、+30m"
}

function Format-Due([datetime]$Due) {
  $today = (Get-Date).Date
  if ($Due.Date -eq $today) { return "今天 " + $Due.ToString("HH:mm") }
  if ($Due.Date -eq $today.AddDays(1)) { return "明天 " + $Due.ToString("HH:mm") }
  return $Due.ToString("MM-dd HH:mm")
}

function Update-WeekdayLabel {
  if (-not $script:WeekdayLabel) { return }
  if ($DueDatePicker.SelectedDate) {
    $names = @("周日", "周一", "周二", "周三", "周四", "周五", "周六")
    $date = ([datetime]$DueDatePicker.SelectedDate)
    $WeekdayLabel.Text = "日期 · " + $names[[int]$date.DayOfWeek]
  } else {
    $WeekdayLabel.Text = "日期"
  }
}

function Find-Plan($Id) {
  foreach ($plan in $script:Plans) {
    if ($plan.id -eq $Id) { return $plan }
  }
  return $null
}

function Get-DueFromControls {
  $selected = $DueDatePicker.SelectedDate
  if ($null -eq $selected) { throw "请选择日期" }
  $timeText = [string]$TimeCombo.SelectedItem
  if ([string]::IsNullOrWhiteSpace($timeText)) { throw "请选择时间" }
  if ($timeText -notmatch '^(\d{2}):(\d{2})$') { throw "时间格式异常，请重新选择" }
  $date = ([datetime]$selected).Date
  return Get-Date -Year $date.Year -Month $date.Month -Day $date.Day -Hour ([int]$Matches[1]) -Minute ([int]$Matches[2]) -Second 0
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PlanTag" WindowStyle="None" ResizeMode="NoResize"
        Width="320" Height="380" Background="#F8F4DF" FontFamily="Microsoft YaHei UI"
        ShowInTaskbar="True" Topmost="True" WindowStartupLocation="Manual">
  <Grid Background="#F8F4DF">
    <Grid.RowDefinitions>
      <RowDefinition Height="38"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="26"/>
    </Grid.RowDefinitions>
    <Border x:Name="Header" Grid.Row="0" Background="#2F7D65">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="54"/>
          <ColumnDefinition Width="34"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="HeaderTitle" Grid.Column="0" Text="PlanTag" Foreground="White" FontWeight="Bold" VerticalAlignment="Center" Margin="10,0,0,0" FontSize="13"/>
        <Button x:Name="PinButton" Grid.Column="1" Content="置顶" Background="#2F7D65" Foreground="White" BorderThickness="0" FontSize="12"/>
        <Button x:Name="ExitButton" Grid.Column="2" Content="×" Background="#2F7D65" Foreground="White" BorderThickness="0" FontSize="16"/>
      </Grid>
    </Border>
    <Grid x:Name="Body" Grid.Row="1" Margin="7">
      <Grid.RowDefinitions>
        <RowDefinition Height="116"/>
        <RowDefinition Height="18"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>
      <Border Grid.Row="0" Background="#FFF9DC" BorderBrush="#DACD93" BorderThickness="1" Padding="8">
        <StackPanel>
          <Grid Margin="0,0,0,6">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="76"/>
              <ColumnDefinition Width="34"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="WeekdayLabel" Grid.Column="0" Text="日期" Foreground="#81795E" FontSize="11" Margin="0,0,0,2"/>
            <TextBlock Grid.Column="1" Text="时间" Foreground="#81795E" FontSize="11" Margin="7,0,0,2"/>
          </Grid>
          <Grid Margin="0,0,0,7">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="76"/>
              <ColumnDefinition Width="34"/>
            </Grid.ColumnDefinitions>
            <DatePicker x:Name="DueDatePicker" Grid.Column="0" SelectedDateFormat="Short" BorderThickness="0" Margin="0,0,7,0" FontSize="12"/>
            <ComboBox x:Name="TimeCombo" Grid.Column="1" BorderThickness="0" Padding="5,3" Margin="0,0,7,0" FontSize="12"/>
            <Button x:Name="AddButton" Grid.Column="2" Content="+" Background="#2F7D65" Foreground="White" BorderThickness="0" FontSize="17" FontWeight="Bold"/>
          </Grid>
          <TextBlock Text="待完成事项" Foreground="#81795E" FontSize="11" Margin="0,0,0,2"/>
          <TextBox x:Name="TitleBox" BorderThickness="0" Padding="7,5" FontSize="12" Height="30"/>
        </StackPanel>
      </Border>
      <TextBlock Grid.Row="1" Text="日历选日期，列表选时间" Foreground="#81795E" FontSize="11" VerticalAlignment="Center" Margin="2,0"/>
      <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto">
        <StackPanel x:Name="ListPanel"/>
      </ScrollViewer>
    </Grid>
    <TextBlock x:Name="Footer" Grid.Row="2" Text="" Foreground="#81795E" FontSize="12" VerticalAlignment="Center" Margin="12,0"/>
  </Grid>
</Window>
"@

Load-Plans
Load-Settings

$reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]$xaml)
$script:Window = [Windows.Markup.XamlReader]::Load($reader)
$Header = $Window.FindName("Header")
$HeaderTitle = $Window.FindName("HeaderTitle")
$PinButton = $Window.FindName("PinButton")
$ExitButton = $Window.FindName("ExitButton")
$Body = $Window.FindName("Body")
$DueDatePicker = $Window.FindName("DueDatePicker")
$WeekdayLabel = $Window.FindName("WeekdayLabel")
$TimeCombo = $Window.FindName("TimeCombo")
$TitleBox = $Window.FindName("TitleBox")
$AddButton = $Window.FindName("AddButton")
$ListPanel = $Window.FindName("ListPanel")
$Footer = $Window.FindName("Footer")

$DueDatePicker.SelectedDate = (Get-Date).Date
Update-WeekdayLabel
for ($hour = 0; $hour -lt 24; $hour++) {
  foreach ($minute in @(0, 15, 30, 45)) {
    $TimeCombo.Items.Add(("{0:00}:{1:00}" -f $hour, $minute)) | Out-Null
  }
}
$TimeCombo.SelectedItem = "09:30"

$Window.Topmost = [bool]$Settings.topmost
$Window.Width = [double]$Settings.width
$Window.Height = [double]$Settings.height
$Window.Left = [double]$Settings.left
$Window.Top = [double]$Settings.top

$Window.Dispatcher.Add_UnhandledException({
  param($sender, $eventArgs)
  Show-AppError "未处理异常：$($eventArgs.Exception.Message)"
  $eventArgs.Handled = $true
})

function Flash-Status([string]$Text) {
  $Footer.Text = $Text
  $timer = New-Object Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromSeconds(2.5)
  $timer.Add_Tick({
    $this.Stop()
    Refresh-UI
  })
  $timer.Start()
}

function Add-Plan {
  $title = $TitleBox.Text.Trim()
  if ([string]::IsNullOrWhiteSpace($title)) {
    Flash-Status "先写一件要完成的事"
    $TitleBox.Focus() | Out-Null
    return
  }
  try {
    $due = Get-DueFromControls
  } catch {
    Flash-Status $_.Exception.Message
    $DueDatePicker.Focus() | Out-Null
    return
  }
  $newPlan = [pscustomobject]@{
    id = New-PlanId
    title = $title
    due_at = $due.ToString("s")
    done = $false
    created_at = (Get-Date).ToString("s")
    done_at = $null
    reminded_at = $null
    snoozed_until = $null
  }
  $script:Plans = @($script:Plans) + $newPlan
  Save-Plans
  $TitleBox.Clear()
  Flash-Status "已添加"
  Refresh-UI
}

function Close-Reminder($Id) {
  if ($ReminderWindows.ContainsKey($Id)) {
    $win = $ReminderWindows[$Id]
    $ReminderWindows.Remove($Id)
    if ($win) { $win.Close() }
  }
}

function Toggle-Done($Id) {
  $plan = Find-Plan $Id
  if (-not $plan) { return }
  $plan.done = -not [bool]$plan.done
  if ($plan.done) {
    $plan.done_at = (Get-Date).ToString("s")
    $plan.reminded_at = (Get-Date).ToString("s")
    $plan.snoozed_until = $null
  } else {
    $plan.done_at = $null
    $plan.reminded_at = $null
    $plan.snoozed_until = $null
  }
  Save-Plans
  Close-Reminder $Id
  Refresh-UI
}

function Delete-Plan($Id) {
  $plan = Find-Plan $Id
  if (-not $plan) { return }
  $answer = [System.Windows.MessageBox]::Show($Window, "删除「$($plan.title)」？", "删除计划", "YesNo", "Question")
  if ($answer -eq "Yes") {
    $script:Plans = @($script:Plans | Where-Object { $_.id -ne $Id })
    Save-Plans
    Close-Reminder $Id
    Refresh-UI
  }
}

function New-RowButton($Content, $Background, $Foreground) {
  $button = New-Object Windows.Controls.Button
  $button.Content = $Content
  $button.Background = $Background
  $button.Foreground = $Foreground
  $button.BorderThickness = 0
  $button.FontWeight = "Bold"
  $button.Cursor = "Hand"
  return $button
}

function Get-ExpandedHeight([int]$ItemCount) {
  $visibleRows = [Math]::Min([Math]::Max($ItemCount, 1), 5)
  $height = 196 + ($visibleRows * 50)
  if ($height -lt 320) { return 320 }
  if ($height -gt 450) { return 450 }
  return $height
}

function Adjust-ExpandedHeight {
  $target = Get-ExpandedHeight @($script:Plans).Count
  if ([Math]::Abs([double]$Window.Height - [double]$target) -gt 2) {
    $Window.Height = $target
  }
}

function Render-PlanRow($Plan) {
  $due = [datetime]$Plan.due_at
  $isDone = [bool]$Plan.done
  $isOverdue = (-not $isDone) -and ($due -le (Get-Date))
  if ($isOverdue) { $rowBg = "#FFF0D9" } else { $rowBg = $Colors.Panel }

  $border = New-Object Windows.Controls.Border
  $border.Background = $rowBg
  $border.BorderBrush = $Colors.Line
  $border.BorderThickness = 1
  $border.Padding = "6,5"
  $border.Margin = "0,0,0,4"

  $grid = New-Object Windows.Controls.Grid
  $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::new(32) }))
  $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::new(1, "Star") }))
  $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = [Windows.GridLength]::new(22) }))
  $grid.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto }))
  $grid.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto }))

  if ($isDone) {
    $doneText = "↺"
    $doneBg = "#B4AA85"
  } else {
    $doneText = "✓"
    $doneBg = $Colors.Accent
  }
  $doneButton = New-RowButton $doneText $doneBg "White"
  $doneButton.Tag = $Plan.id
  $doneButton.Margin = "0,0,8,0"
  $doneButton.Add_Click({ Toggle-Done $this.Tag })
  [Windows.Controls.Grid]::SetRowSpan($doneButton, 2)
  [Windows.Controls.Grid]::SetColumn($doneButton, 0)
  $grid.Children.Add($doneButton) | Out-Null

  $title = New-Object Windows.Controls.TextBlock
  $title.Text = $Plan.title
  if ($isDone) { $title.Foreground = $Colors.Done } else { $title.Foreground = $Colors.Text }
  $title.TextWrapping = "Wrap"
  $title.Margin = "0,0,6,0"
  if ($isDone) { $title.TextDecorations = [Windows.TextDecorations]::Strikethrough }
  [Windows.Controls.Grid]::SetColumn($title, 1)
  [Windows.Controls.Grid]::SetRow($title, 0)
  $grid.Children.Add($title) | Out-Null

  $meta = New-Object Windows.Controls.TextBlock
  $meta.Text = Format-Due $due
  if ($isOverdue) { $meta.Text += "  到点" }
  elseif ($isDone) { $meta.Text += "  已完成" }
  if ($isOverdue) { $meta.Foreground = $Colors.Warn } else { $meta.Foreground = $Colors.Muted }
  $meta.FontSize = 12
  $meta.Margin = "0,2,0,0"
  [Windows.Controls.Grid]::SetColumn($meta, 1)
  [Windows.Controls.Grid]::SetRow($meta, 1)
  $grid.Children.Add($meta) | Out-Null

  $deleteButton = New-RowButton "×" $rowBg $Colors.Muted
  $deleteButton.FontSize = 16
  $deleteButton.Tag = $Plan.id
  $deleteButton.Add_Click({ Delete-Plan $this.Tag })
  [Windows.Controls.Grid]::SetColumn($deleteButton, 2)
  [Windows.Controls.Grid]::SetRowSpan($deleteButton, 2)
  $grid.Children.Add($deleteButton) | Out-Null

  $border.Child = $grid
  $ListPanel.Children.Add($border) | Out-Null
}

function Refresh-UI {
  $pending = @($Plans | Where-Object { -not [bool]$_.done })
  $overdue = @($pending | Where-Object { ([datetime]$_.due_at) -le (Get-Date) })
  $HeaderTitle.Text = "PlanTag  $($pending.Count) 项  到点 $($overdue.Count)"
  if ($Window.Topmost) { $PinButton.Content = "已置顶" } else { $PinButton.Content = "置顶" }

  $ListPanel.Children.Clear()
  $ordered = @($Plans | Sort-Object @{ Expression = { [bool]$_.done } }, @{ Expression = { [datetime]$_.due_at } }, created_at)
  if ($ordered.Count -eq 0) {
    $empty = New-Object Windows.Controls.TextBlock
    $empty.Text = "暂无计划"
    $empty.Foreground = $Colors.Muted
    $empty.HorizontalAlignment = "Center"
    $empty.Margin = "0,24,0,0"
    $ListPanel.Children.Add($empty) | Out-Null
    $Footer.Text = "数据位置：$DataFile"
    Adjust-ExpandedHeight
    return
  }
  foreach ($plan in $ordered) { Render-PlanRow $plan }
  $Footer.Text = "共 $($Plans.Count) 项，未完成 $($pending.Count) 项"
  Adjust-ExpandedHeight
}

function Snooze-Plan($Id, [int]$Minutes) {
  $plan = Find-Plan $Id
  if (-not $plan) { return }
  $plan.snoozed_until = (Get-Date).AddMinutes($Minutes).ToString("s")
  $plan.reminded_at = $null
  Save-Plans
  Close-Reminder $Id
  Refresh-UI
}

function Dismiss-Reminder($Id) {
  $plan = Find-Plan $Id
  if ($plan) {
    $plan.reminded_at = (Get-Date).ToString("s")
    $plan.snoozed_until = $null
    Save-Plans
  }
  Close-Reminder $Id
  Refresh-UI
}

function Export-WindowPreview([string]$Path) {
  $dir = Split-Path -Parent $Path
  if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  $width = [int]$Window.Width
  $height = [int]$Window.Height
  $size = New-Object Windows.Size $width, $height
  $rect = New-Object Windows.Rect 0, 0, $width, $height
  $Window.Content.Measure($size)
  $Window.Content.Arrange($rect)
  $Window.Content.UpdateLayout()
  $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap $width, $height, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
  $bitmap.Render($Window.Content)
  $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
  $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
  $stream = [System.IO.File]::Create($Path)
  try {
    $encoder.Save($stream)
  } finally {
    $stream.Dispose()
  }
}

function Show-Reminder($Plan) {
  if ($ReminderWindows.ContainsKey($Plan.id)) { return }
  [System.Media.SystemSounds]::Exclamation.Play()

  $win = New-Object Windows.Window
  $win.Title = "计划提醒"
  $win.Width = 320
  $win.Height = 170
  $win.ResizeMode = "NoResize"
  $win.WindowStartupLocation = "Manual"
  $win.Left = $Window.Left + 30
  $win.Top = $Window.Top + 60
  $win.Topmost = $true
  $win.Background = $Colors.Panel

  $panel = New-Object Windows.Controls.StackPanel
  $header = New-Object Windows.Controls.TextBlock
  $header.Text = "计划到点"
  $header.Background = $Colors.Accent
  $header.Foreground = "White"
  $header.FontWeight = "Bold"
  $header.Padding = "12,8"
  $panel.Children.Add($header) | Out-Null

  $title = New-Object Windows.Controls.TextBlock
  $title.Text = $Plan.title
  $title.Foreground = $Colors.Text
  $title.TextWrapping = "Wrap"
  $title.Margin = "14,12,14,6"
  $panel.Children.Add($title) | Out-Null

  $time = New-Object Windows.Controls.TextBlock
  $time.Text = Format-Due ([datetime]$Plan.due_at)
  $time.Foreground = $Colors.Muted
  $time.HorizontalAlignment = "Center"
  $panel.Children.Add($time) | Out-Null

  $actions = New-Object Windows.Controls.StackPanel
  $actions.Orientation = "Horizontal"
  $actions.HorizontalAlignment = "Center"
  $actions.Margin = "0,12,0,0"

  $complete = New-RowButton "完成" $Colors.Accent "White"
  $complete.Width = 76
  $complete.Tag = $Plan.id
  $complete.Margin = "0,0,8,0"
  $complete.Add_Click({ Toggle-Done $this.Tag })
  $actions.Children.Add($complete) | Out-Null

  $later = New-RowButton "10分钟后" "#D9C987" $Colors.Text
  $later.Width = 88
  $later.Tag = $Plan.id
  $later.Margin = "0,0,8,0"
  $later.Add_Click({ Snooze-Plan $this.Tag 10 })
  $actions.Children.Add($later) | Out-Null

  $close = New-RowButton "关闭" "#E5DFC2" $Colors.Text
  $close.Width = 76
  $close.Tag = $Plan.id
  $close.Add_Click({ Dismiss-Reminder $this.Tag })
  $actions.Children.Add($close) | Out-Null

  $panel.Children.Add($actions) | Out-Null
  $win.Content = $panel
  $ReminderWindows[$Plan.id] = $win
  $win.Add_Closed({ $ReminderWindows.Remove($Plan.id) })
  $win.Show()
}

function Check-Reminders {
  $now = Get-Date
  $changed = $false
  foreach ($plan in $Plans) {
    if ([bool]$plan.done) { continue }
    $due = [datetime]$plan.due_at
    if ($due -gt $now) { continue }
    if ($plan.snoozed_until) {
      if ([datetime]$plan.snoozed_until -gt $now) { continue }
    } elseif ($plan.reminded_at) {
      continue
    }
    Show-Reminder $plan
    $plan.reminded_at = $now.ToString("s")
    $plan.snoozed_until = $null
    $changed = $true
  }
  if ($changed) {
    Save-Plans
    Refresh-UI
  }
}

$Header.Add_MouseLeftButtonDown({
  if ($_.ButtonState -eq "Pressed") { $Window.DragMove() }
})
$DueDatePicker.Add_SelectedDateChanged({ Update-WeekdayLabel })
$AddButton.Add_Click({ Invoke-Safe { Add-Plan } "添加日程失败" })
$TitleBox.Add_KeyDown({
  if ($_.Key -eq "Return") { Invoke-Safe { Add-Plan } "添加日程失败" }
})
$PinButton.Add_Click({
  Invoke-Safe {
    $Window.Topmost = -not $Window.Topmost
    Save-Settings
    Refresh-UI
  } "切换置顶失败"
})
$ExitButton.Add_Click({
  $answer = [System.Windows.MessageBox]::Show($Window, "确定退出？开机自启动不会被删除。", "退出 PlanTag", "YesNo", "Question")
  if ($answer -eq "Yes") {
    Save-Settings
    $Window.Close()
  }
})
$Window.Add_LocationChanged({ Save-Settings })
$Window.Add_Closing({ Save-Settings })

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(20)
$timer.Add_Tick({ Invoke-Safe { Check-Reminders } "检查提醒失败" })
$timer.Start()

Refresh-UI
Check-Reminders
if (-not [string]::IsNullOrWhiteSpace($VisualOut)) {
  Export-WindowPreview $VisualOut
  "PlanTag visual preview OK: $VisualOut"
  return
}
if ($SelfTestAdd) {
  $TitleBox.Text = "自检添加事项"
  $DueDatePicker.SelectedDate = (Get-Date).Date
  $TimeCombo.SelectedItem = "09:30"
  Add-Plan
  "PlanTag add self-test OK"
  return
}
if ($SelfTest) {
  "PlanTag self-test OK"
  return
}
$Window.ShowDialog() | Out-Null










