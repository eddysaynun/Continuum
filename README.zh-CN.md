<p align="center">
  <img src="Assets/AppIcon.png" width="128" height="128" alt="Continuum 图标">
</p>

<h1 align="center">Continuum</h1>

<p align="center">
  为 macOS 提供带电量和温度保护的安全盒盖运行能力。
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

Continuum 是一款开源的原生 macOS 菜单栏应用，让 MacBook 在盒盖后继续运行。它用明确的开关、持续监控和故障安全恢复，替代长期启用 `pmset disablesleep` 的高风险做法。

> [!IMPORTANT]
> 盒盖运行会增加耗电和发热。Continuum 能降低风险，但无法替代硬件限制或 macOS 固件保护。请保持 Mac 通风，并谨慎使用此功能。

## 核心特性

- 原生 SwiftUI 菜单栏应用和独立详情窗口。
- 关闭窗口后菜单栏入口继续运行；GUI 退出后，特权 helper 仍可持续执行安全保护。
- 电量低于 20% 或达到设定温度时恢复正常休眠。
- 关键传感器连续 15 秒不可用时按安全策略关闭 Keep Awake。
- 支持登录时启动，并提供独立且默认关闭的重启恢复策略。
- 使用受限且经过身份校验的 XPC 边界，不提供通用 Shell 或任意命令执行。
- 完全本地运行，不包含遥测、账号、云服务或网络访问。
- 仅需 Apple Command Line Tools，无需安装完整 Xcode。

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

Continuum 只恢复 `SleepDisabled=0`，不会调用 `pmset sleepnow`，因此不会让正在打开使用的 Mac 突然休眠。

## 菜单栏常驻

Continuum 可长期保留在 macOS 顶部菜单栏：

- 关闭详情窗口不会退出菜单栏应用。
- **Launch at login** 会为当前用户设置登录时启动。
- 点击 **Quit** 会关闭菜单栏入口，但特权 helper 仍会继续执行已经生效的安全策略。
- **Restore Keep Awake after reboot** 独立控制系统重启后的行为，默认关闭。

## 系统要求

- macOS 15 或更高版本
- Apple Silicon MacBook；当前主要验证机型为 M5
- Apple Command Line Tools

如未安装命令行工具，请执行：

```sh
xcode-select --install
```

## 快速开始

Clone 仓库后执行：

```sh
cd Continuum
make test
make build
open build/Continuum.app
```

本地构建的应用可以用于查看界面，但系统控制能力需要通过 `make install` 安装特权 helper。

## 安装

```sh
make install
```

安装流程会：

1. 创建 Release 应用包并使用本地 ad-hoc 签名；
2. 请求管理员权限；
3. 替换旧版本前恢复 `SleepDisabled=0`；
4. 安装由 root 所有的应用、helper、状态目录和 LaunchDaemon；
5. 校验 plist、所有权、文件权限和代码签名；
6. 启动 helper，并为当前用户打开 Continuum。

应用安装在 `/Applications/Continuum.app`。从源码构建不需要 Apple Developer 账号。

## 更新

拉取最新源码后重新安装：

```sh
git pull --ff-only
make install
```

## 卸载与恢复

```sh
make uninstall
```

卸载会停止 LaunchDaemon、恢复 `SleepDisabled=0`，并删除应用、helper、系统状态和当前用户的登录启动项。

如果操作意外中断，导致盒盖休眠仍被禁用，可手动恢复：

```sh
sudo pmset -a disablesleep 0
```

## 架构

| 组件 | 职责 | 权限 |
| --- | --- | --- |
| `Continuum.app` | 菜单栏界面、详情窗口和用户设置 | 当前用户 |
| `ContinuumHelper` | 传感器监控、安全状态和经过验证的 `pmset` 修改 | root LaunchDaemon |
| `ContinuumCore` | 共享数据模型和安全状态机 | 共享代码 |
| `CHIDSensors` | 本地 IOKit 温度与电源读取 | 进程内原生桥接 |

GUI 不直接执行特权命令。helper 只开放固定类型的 XPC 操作，并且仅接受安装时记录了代码要求、由 root 所有的 Continuum 可执行文件。系统命令使用固定可执行文件路径和参数数组，不拼接 Shell 命令字符串。

## 硬件与风扇支持

电池数据来自 IOKit 电源 API。测试的 M5 不提供旧版 `powermetrics smc` sampler，因此温度数据来自本机 IOKit HID 事件系统。

Continuum 不提供手动风扇控制。应用每 3 秒只读获取当前风扇转速，风扇始终交由 macOS 管理，不写入任何 SMC 风扇参数。只读键解析沿用 [Stats](https://github.com/exelban/stats/blob/master/SMC/smc.swift) 已验证的方式。

## 开发

```sh
make test    # 运行无第三方依赖的安全状态机自检
make probe   # 只读获取温度、电池、SleepDisabled 和当前风扇转速
make build   # 创建并验证带签名的 Release 应用包
```

自动构建和测试不会修改当前系统的休眠或风扇状态。除只读探测参数外，请勿直接运行 helper 可执行文件；安装后由 launchd 管理其生命周期。

## 项目状态

Continuum 当前以源码形式分发，并持续进行硬件验证。现阶段不包含已公证下载包、自动更新、传感器历史、自定义风扇曲线、Intel Mac 验证或 App Store 分发。

安全问题请按照 [SECURITY.md](SECURITY.md) 报告。贡献方式请参阅 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 许可证

Continuum 使用 [MIT License](LICENSE)。
