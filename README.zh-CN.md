# Continuum

[English](README.md) | [简体中文](README.zh-CN.md)

Continuum 是一款原生 macOS 菜单栏工具，可让 MacBook 在盒盖后继续运行，并在电量过低或温度过高前恢复系统休眠。

它旨在替代长期启用以下命令的高风险做法：

```sh
sudo pmset -a disablesleep 1
```

## 功能

- 明确启用 **Keep Awake** 后阻止盒盖休眠。
- 通过 root 所有的轻量 LaunchDaemon 持续保护，退出 GUI 后仍然有效。
- 电量低于 20% 或温度达到设定阈值时立即恢复正常休眠；默认阈值为 85°C，可在 75–90°C 之间调整。
- 电池或温度传感器连续 15 秒不可用时恢复休眠。
- 支持可选的登录时启动，以及独立且默认关闭的“重启后恢复 Keep Awake”设置。
- 自动跟随系统外观和主题色，不包含遥测或网络访问。

当硬件无法通过安全的写入、回读和复位验证时，Continuum 会保留 macOS 系统自动风扇控制。当前测试的 M5 MacBook Pro 暂不支持手动风扇控制；应用不会冒险写入未经验证的私有参数。

## 系统要求

- macOS 15 或更高版本
- Apple Silicon MacBook（当前主要验证机型为 M5）
- Apple Command Line Tools，无需安装完整 Xcode

如果尚未安装命令行工具，请执行：

```sh
xcode-select --install
```

## 构建和运行

```sh
git clone https://github.com/YOUR_ACCOUNT/Continuum.git
cd Continuum
make test
make build
open build/Continuum.app
```

未安装的应用可以展示界面，但无法连接特权 helper。需要控制盒盖休眠时，请完成系统安装。

## 安装

```sh
make install
```

安装目标会在本地完成构建，请求一次管理员权限，将应用安装到 `/Applications`，安装 helper 和 LaunchDaemon，先恢复 `SleepDisabled=0`，然后打开 Continuum。本地构建使用 ad-hoc 签名，不需要 Apple Developer 账号。

关闭窗口或菜单栏应用后，helper 仍会继续监控。需要登录后显示菜单栏入口时，可在 Continuum 中启用 **Launch at login**。它与默认关闭的 **Restore Keep Awake after reboot** 相互独立。

## 卸载

```sh
make uninstall
```

卸载会停止 helper、恢复 `SleepDisabled=0`，并删除应用、系统状态、helper、LaunchDaemon 和当前用户的登录启动项。

如果安装或卸载意外中断，导致盒盖休眠仍被禁用，可手动恢复：

```sh
sudo pmset -a disablesleep 0
```

## 安全策略

达到安全阈值后，Continuum 会强制设置 `SleepDisabled=0` 并锁存安全事件。即使电量或温度恢复，也不会自动重新启用 Keep Awake；用户必须先确认事件，再主动启用。Continuum 不会调用 `pmset sleepnow`，因此不会让正在打开使用的 Mac 突然休眠。

温度数据来自本机 IOKit HID 传感器服务，电池数据来自 IOKit 电源 API。任何传感器数据都不会离开本机。无法验证关键数据时，Keep Awake 会按安全策略关闭。

## 安全模型

GUI 不直接执行特权命令。helper 只暴露受限的 XPC 协议，并且仅接受安装时记录了代码签名要求、由 root 所有的 Continuum 可执行文件。它使用固定参数调用 `/usr/bin/pmset`，不提供 Shell、任意命令路径、环境变量或原始硬件键操作接口。

安全问题报告方式请参阅 [SECURITY.md](SECURITY.md)。

## 开发

```sh
make test    # 无第三方依赖的安全状态机自检
make probe   # 只读探测温度、电池和当前 SleepDisabled 状态
make build   # 构建 Release 应用并验证签名
```

`make probe` 是只读操作。自动构建和测试不会修改当前系统的休眠或风扇状态。除探测参数外，请勿直接运行 helper 可执行文件；安装后的 LaunchDaemon 负责其生命周期。

## 已知限制

- 盒盖后继续运行依赖由 `pmset` 控制的 macOS 私有行为，未来系统版本可能发生变化。
- 传感器发现使用 Apple 未作为第三方公开 API 文档化的 IOKit 接口。
- 在每个硬件系列通过安全能力验证前，手动风扇控制保持禁用。
- 首个版本不提供已公证下载包、自动更新、历史记录、自定义风扇曲线、Intel Mac 验证或 App Store 分发。

## 许可证

MIT
