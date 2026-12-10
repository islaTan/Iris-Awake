<p align="center">
  <img src="docs/icon.png" width="160" alt="Awake 图标">
</p>

<h1 align="center">Awake</h1>

<p align="center">macOS 菜单栏小工具，一键切换 Mac 的休眠行为。需要 macOS 13 及以上版本。</p>

| 模式 | 菜单栏图标 | 实现方式 |
| --- | --- | --- |
| 熄屏休眠 | `moon.zzz` | 系统默认行为：移除 caffeinate 任务，并执行 `pmset disablesleep 0` |
| 熄屏不休眠 | `cup.and.saucer.fill` | 安装 LaunchAgent，常驻运行 `caffeinate -ims` |
| 合盖不休眠 | `laptopcomputer` | 在上一项基础上，再执行 `pmset -a disablesleep 1` |

当前模式不靠 App 自己记录，每次都从系统实际状态读出来（`pmset -g` 和 `launchctl print`）。因此 App 退出、电脑重启之后，模式依然生效，菜单里显示的也始终是真实状态。

## 构建

只需要 Xcode Command Line Tools（`xcode-select --install`）：

```bash
./build.sh
```

生成的 `build/Awake.app` 是同时支持 Apple 芯片和 Intel 的通用二进制，使用 ad-hoc 签名。安装时拷到 `/Applications`：

```bash
ditto build/Awake.app /Applications/Awake.app
```

## 代码结构

- `Sources/Awake/AwakeApp.swift`：基于 SwiftUI `MenuBarExtra` 的菜单，以及开机自启（`SMAppService`）。
- `Sources/Awake/PowerManager.swift`：负责读取和切换模式，包括 LaunchAgent、`pmset`、sudoers 规则的处理。
- `Resources/`：`Info.plist`（`LSUIElement`，不显示 Dock 图标）和应用图标。

## 对系统的改动

- `~/Library/LaunchAgents/com.awake.caffeinate.plist`：熄屏不休眠和合盖不休眠模式下存在。
- `/etc/sudoers.d/awake-pmset`：第一次切换到合盖不休眠时，会弹出管理员密码框来写入这个文件。规则只允许当前用户免密执行 `pmset -a disablesleep 0` 和 `pmset -a disablesleep 1`，写入前会先经过 `visudo` 校验。
- 登录项：App 首次启动时会自动注册，之后可以在菜单里关掉。

## 完全卸载

先在菜单里点「恢复正常休眠并退出」。如果 App 已经删掉，就手动执行下面的命令：

```bash
launchctl bootout gui/$(id -u)/com.awake.caffeinate; rm -f ~/Library/LaunchAgents/com.awake.caffeinate.plist
sudo pmset -a disablesleep 0 && sudo rm -f /etc/sudoers.d/awake-pmset
```

## 来源说明

v1.0 的原始源码不在手边。这份代码是根据已编译的 `Awake.app` 1.0 二进制反编译后重写的。行为、命令、文案和 Info.plist 都与原版一致，但变量命名和代码组织是重新写的。
