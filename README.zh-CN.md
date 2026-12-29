<p align="center">
  <img src="Assets/AppIcon.png" width="128" height="128" alt="Continuum 图标">
</p>

<h1 align="center">Continuum</h1>

<p align="center">
  为 macOS 提供带电量和温度保护的安全合盖运行能力。
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

Continuum 是一款开源的原生 macOS 菜单栏应用，让 MacBook 在合盖后继续运行，并提供明确的开关、持续监控和故障安全恢复。

> [!IMPORTANT]
> 合盖运行会增加耗电和发热。Continuum 能降低风险，但无法替代硬件限制或 macOS 固件保护。请保持 Mac 通风，并谨慎使用此功能。

## 核心特性

- 原生 SwiftUI 菜单栏应用和独立详情窗口。
- 关闭窗口后菜单栏入口继续运行；GUI 退出后，特权 helper 仍可持续执行安全保护。
- 电量低于设定值（默认 20%）或达到设定温度时恢复正常休眠。
- 关键传感器连续 15 秒不可用时按安全策略关闭 Keep Awake。
- 支持登录时启动，并提供独立且默认关闭的重启恢复策略。
- 使用受限且经过身份校验的 XPC 边界，不提供通用 Shell 或任意命令执行。
- 传感器监控和休眠保护在本地运行。Sparkle 仅在手动检查或用户开启自动更新后访问 GitHub，不发送传感器数据。
- 从源码构建仅需 Apple 命令行工具，无需安装完整 Xcode。

## 开发版新功能

以下功能已在源码中实现，0.3.4 安装包尚未包含。应用与后台服务需要使用同一版本。

- **设置运行条件**。在概览或菜单栏选好时长，再开启合盖模式。默认不限时，可选预设时长或自定 1 至 480 分钟。运行中可延长 30 分钟，总时长不超过 8 小时。延长只作用于本次任务。
- **临时运行**。右键点按菜单栏图标，或在弹出面板中点“临时运行”，选择 15 分钟、30 分钟、1 小时或 2 小时。临时任务沿用接电和保护条件，不改变常用时长。
- **仅接电时运行**默认关闭。开启后，请先接电再启动任务。断电或无法确认供电时，服务会在下一次检查时结束任务。重新接电不会自动启动。
- **预留电量**。可在“概览”或“设置”中按 5% 的步长选择 20% 至 80%。若新电量或温度阈值会立即结束当前任务，应用将先请求确认。
- **查看趋势**。点选概览中的温度、风扇或电量，查看最近 15 分钟或 1 小时的读数。指针悬停可查看采样值。应用退出后清除趋势，缺失的数据会留空。
- **查看记录**。后台服务在本机保留最近 20 条启动、结束和保护记录，包含事件发生时的电量和温度。它们由本机用户共享。确认保护事件后，可在“记录”页清空。
- **设置菜单栏和通知**。按 `⌘,` 选择仅图标、温度或剩余时间。自动结束和保护通知默认关闭，开启后才申请系统权限。退出应用后不会收到通知，服务仍会记录事件。

合盖模式运行时，服务约每 3 秒检查一次。退出应用不影响计时，服务重启也不会重置计时。应用已退出且没有运行中的任务或待恢复的状态时，服务会停止周期采样。整机重启后限时任务结束。手动停止会保留原先已有的防休眠设置，如果外部工具已将其解除，服务不会重新开启。计时到期、断电结束和安全保护会允许系统休眠。若恢复失败，服务会重试，验证成功后才允许确认保护事件。

在 **打开详情 → … → 运行诊断** 中，可重新检查服务连接、系统休眠和传感器。若合盖模式已关闭但系统仍禁止休眠，请检查其他防休眠工具，处理后点“复查”。“复制诊断信息”只会复制版本和状态，不会自动上传。

## 默认安全策略

| 保护项 | 默认行为 |
| --- | --- |
| 电池 | 电量低于 20% 时恢复正常休眠 |
| 温度 | 达到 85°C 时恢复正常休眠 |
| 温度范围 | 用户可在 75–90°C 之间调整 |
| 传感器故障 | 关键数据连续缺失 15 秒后恢复休眠 |
| 安全恢复 | 锁存安全事件，确认后才能重新启用 |
| 重启策略 | 未明确开启时不恢复 Keep Awake |
| 风扇控制 | 保持 macOS 自动控制，不写入未公开的硬件参数 |

触发安全恢复时，Continuum 会让 macOS 回到正常休眠行为，不会强制正在使用的 Mac 立即休眠。

## 菜单栏常驻

Continuum 可长期保留在 macOS 顶部菜单栏：

- 手动打开 Continuum 会显示主窗口。关闭窗口后，应用留在菜单栏，再次打开会显示主窗口。
- 开启**登录时启动**后，登录 macOS 时只显示菜单栏图标。
- 点击 **退出 Continuum** 会关闭菜单栏入口，但特权 helper 仍会继续执行已经生效的安全策略。
- **重启后恢复不限时任务**独立于登录启动，默认关闭。

## 安装

适用于运行 macOS 15 或更高版本的 Apple Silicon MacBook，主要在 M5 上验证。安装需要管理员权限，用于将应用放到 `/Applications/Continuum.app`，并注册负责电量、温度和休眠保护的系统后台服务。

### 从 DMG 安装

[下载 Continuum 0.3.4（Apple Silicon）](https://github.com/eddysaynun/Continuum/releases/download/v0.3.4/Continuum-0.3.4-arm64.dmg) · [SHA-256 文件](https://github.com/eddysaynun/Continuum/releases/download/v0.3.4/Continuum-0.3.4-arm64.dmg.sha256) · [发布说明](https://github.com/eddysaynun/Continuum/releases/tag/v0.3.4)

> [!WARNING]
> 此版本的安装包没有 Developer ID 签名，未经 Apple 公证。安装会以管理员权限注册后台服务。校验和可检查下载文件是否一致，无法验证开发者身份。仅在信任来源并理解风险时继续。

1. 下载上面的两个文件，在下载目录运行 `shasum -a 256 -c Continuum-0.3.4-arm64.dmg.sha256`，确认输出为 `OK`。
2. 保持屏幕打开，双击 DMG 中的 PKG，按系统安装器提示授权。升级前先关闭合盖模式，无需卸载。
3. 如果 macOS 提示无法验证开发者，请先确认来源。确信文件可信且未被篡改时，可以按 [Apple 安全说明](https://support.apple.com/zh-cn/102445) 在“系统设置 → 隐私与安全性”中为该安装包选择“仍要打开”。请保留 Gatekeeper。校验失败、文件损坏或出现恶意软件警告时请停止安装。
4. 从“应用程序”打开 Continuum。确认主窗口显示“已就绪”且传感器读数正常，再按需开启合盖模式。按 `⌘,` 可打开设置。

### 从源码安装

首次构建需联网下载 SwiftPM 锁定的 Sparkle 2。先安装 Apple 命令行工具（已安装可跳过），安装完成后再运行下一组命令。

```sh
xcode-select --install
```

```sh
git clone https://github.com/eddysaynun/Continuum.git
cd Continuum
make test
make install
```

按提示输入管理员密码。安装完成后，Continuum 会打开主窗口并显示菜单栏图标。请保留源码目录，以便后续更新或卸载。仅运行 `make build` 生成的应用可预览界面，无法独立安装后台服务。

## 更新应用和后台服务

在菜单栏选择 **打开详情 → … → 检查更新**。开启 **自动更新** 后，Sparkle 在应用运行时约每 24 小时检查一次，在后台下载符合条件的完整 PKG。此选项默认关闭，旧版仅开启定期检查的用户需要重新开启。**版本记录** 会显示当前版本并打开 GitHub Releases。

手动检查时，确认更新后才会下载。Sparkle 验证更新清单和安装包签名，安装时仍需 macOS 管理员授权。启用合盖模式时会暂缓更新。从 0.3.4（构建 14）开始，已内置 Sparkle 的版本可在应用内升级。未内置 Sparkle 的旧版需先通过 DMG 手动升级一次。

更新前请保持屏幕打开，关闭合盖模式，等待依赖持续运行的任务完成。更新会恢复系统正常休眠。**无需先卸载**，卸载会删除设置。

- **源码安装**：在干净的源码目录运行 `make update`。它只允许当前分支快进更新，通过自检后重新安装并打开应用。
- **DMG 安装**：按上面的步骤运行新版完整 PKG。安装器会关闭旧应用，同时替换应用和后台服务，保留温度阈值、重启策略及登录启动设置。单独替换应用可能导致服务拒绝连接。

更新完成后确认服务已就绪，再按需重新开启合盖模式。若中途失败或提示“保护服务未连接”，请保持屏幕打开，用可信的完整安装包重新安装或在源码目录运行 `make install`。如休眠未恢复，请参阅[恢复步骤](SECURITY.md#operational-recovery)。

## 卸载与恢复

在源码目录运行 `make uninstall`。没有本地源码时，请先按上面的步骤克隆仓库并进入目录。卸载会恢复正常休眠，删除应用、后台服务、系统状态和当前用户的登录启动项。仅将应用移到废纸篓会留下后台服务。

## 架构

| 组件 | 职责 | 权限 |
| --- | --- | --- |
| `Continuum.app` | 菜单栏界面、详情窗口和用户设置 | 当前用户 |
| `ContinuumHelper` | 传感器监控与故障安全系统控制 | 特权后台服务 |
| `ContinuumCore` | 共享数据模型和安全状态机 | 共享代码 |
| `CHIDSensors` | 本地 IOKit 温度与电源读取 | 进程内原生桥接 |

特权操作与 GUI 隔离，并通过范围受限且经过身份校验的接口执行。Continuum 不提供通用命令执行能力。

## 硬件与风扇支持

电池数据来自 IOKit 电源 API。测试的 M5 不提供旧版 `powermetrics smc` sampler，因此温度数据来自本机 IOKit HID 事件系统。

Continuum 不提供手动风扇控制。应用只读获取当前风扇转速，读取失败后每 30 秒尝试一次重连。风扇始终交由 macOS 管理，不写入任何 SMC 风扇参数。只读键解析沿用 [Stats](https://github.com/exelban/stats/blob/master/SMC/smc.swift) 已验证的方式。

## 开发

```sh
make test    # 运行安全状态机和隔离集成测试
make ui-previews  # 使用模拟数据离屏渲染真实窗口，预览保存在 build/ui-review
make probe   # 只读获取温度、电池、休眠状态和当前风扇转速
make build   # 创建并验证带签名的 Release 应用包
make dmg           # 构建本地 PKG、DMG 和磁盘映像校验文件
make test-updates  # 隔离测试更新检查和下载，不执行系统安装
```

自动构建和测试不会修改当前系统的休眠或风扇状态。除只读探测参数外，请勿直接运行 helper 可执行文件；安装后由 launchd 管理其生命周期。

### macOS 安装包

在 Apple Silicon Mac 上运行 `make dmg`。生成的 `*-local.dmg` 仅供本地测试，安装包未经 Developer ID 签名和 Apple 公证，macOS 可能阻止安装。请勿将本地测试包上传到 GitHub Releases。

公开发布由 [GitHub Actions 流水线](docs/updates.md#github-release-流水线) 完成。如需单独验证公证流程，在钥匙串中配置 Developer ID Application 和 Developer ID Installer 证书及私钥，以及 `notarytool` 的凭据配置。将两个证书的完整名称和凭据配置名分别设为环境变量 `APP_SIGN_IDENTITY`、`INSTALLER_SIGN_IDENTITY` 和 `NOTARY_PROFILE`。运行 `make release-dmg` 会签名并将 PKG 和 DMG 提交给 Apple 公证，附加公证票据并执行 Gatekeeper 检查。此命令不会发布到 GitHub。

## 项目状态

Continuum 提供源码和未公证的 DMG，硬件验证仍在进行。详见[更新测试与发布说明](docs/updates.md)。现阶段不包含已公证下载包、长期传感器存档、自定义风扇曲线、Intel Mac 验证或 App Store 分发。

安全问题请按照 [SECURITY.md](SECURITY.md) 报告。贡献方式请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

Continuum 使用 [MIT License](LICENSE)。
