# PlanTag 桌面日程贴片

PlanTag 是一个轻量级 Windows 桌面日程提醒工具。它以“小竖向贴片”的形式常驻桌面，适合记录当天或近期要完成的事项，并在指定时间弹出提醒。

项目使用 PowerShell + WPF 实现，不依赖 Python、Node.js、Electron 或额外安装包。双击即可运行，也可以安装为开机自启动。

## 功能特性

- 小型竖向贴片：固定紧凑窗口，占用桌面空间小。
- 添加计划：通过日历选择日期，通过下拉列表选择具体时间。
- 周几显示：日期区域会同步显示当前选择日期对应的周几。
- 一键完成：点击左侧 `✓` 完成事项，文本自动划线；已完成事项可点击 `↺` 恢复。
- 删除计划：点击右侧 `×` 删除对应事项。
- 到点提醒：到达计划时间后弹出提醒窗口。
- 稍后提醒：提醒窗口支持 `10分钟后` 再提醒。
- 常驻桌面：支持置顶显示。
- 开机自启动：提供安装和卸载自启动脚本。
- 本地存储：计划数据保存在用户目录，不需要联网。

## 目录结构

```text
PlanTag/
├─ PlanTag.ps1              # 主程序
├─ run_hidden.vbs           # 无控制台启动入口
├─ run_plan_tag.bat         # 调试启动入口
├─ install_autostart.ps1    # 安装开机自启动
├─ uninstall_autostart.ps1  # 卸载开机自启动
└─ README.md                # 使用说明
```

## 运行方式

双击运行：

```text
run_hidden.vbs
```

如果启动失败或需要查看错误信息，可以双击：

```text
run_plan_tag.bat
```

## 使用方法

1. 在日期框中选择计划日期。
2. 在时间列表中选择具体时间。
3. 在“待完成事项”中输入计划内容。
4. 点击 `+` 添加日程。
5. 点击事项左侧按钮完成或恢复计划。
6. 点击事项右侧 `×` 删除计划。

到达计划时间后，PlanTag 会弹出提醒窗口，可选择：

- `完成`：标记该计划为已完成。
- `10分钟后`：稍后再次提醒。
- `关闭`：关闭本次提醒。

## 开机自启动

在 PowerShell 中进入项目目录，执行：

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
.\install_autostart.ps1
```

卸载开机自启动：

```powershell
.\uninstall_autostart.ps1
```

## 数据与日志

计划数据保存在：

```text
%APPDATA%\PlanTag\plans.json
```

窗口设置保存在：

```text
%APPDATA%\PlanTag\settings.json
```

错误日志保存在：

```text
%APPDATA%\PlanTag\error.log
```

## 系统要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1 或更高版本

## 项目定位

PlanTag 面向需要轻量提醒、桌面常驻和快速记录的个人用户。它不是完整的日历系统，而是一个“桌面便签式日程提醒器”：启动快、界面小、操作直接，适合放在屏幕边角长期使用。

## 版本说明

当前版本为小竖向贴片最终版：

- 删除展开/收起状态。
- 所有核心功能集中在一个紧凑窗口。
- 优化日期、时间、事项输入和计划列表排版。
- 增加功能自检与视觉预览导出能力，便于后续维护。
