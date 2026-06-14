$ErrorActionPreference = "Stop"
$startup = [Environment]::GetFolderPath("Startup")
$shortcutPath = Join-Path $startup "PlanTag.lnk"

if (Test-Path $shortcutPath) {
  Remove-Item $shortcutPath -Force
  Write-Host "已删除开机自启动：$shortcutPath"
} else {
  Write-Host "没有找到 PlanTag 自启动项"
}

