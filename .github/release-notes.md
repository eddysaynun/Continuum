**Apple Silicon MacBook · macOS {{minimum}}+ · Build {{build}}**

> [!WARNING]
> 此版本的安装包没有 Developer ID 签名，未经 Apple 公证。安装会以管理员权限注册后台保护服务。仅在信任来源、确认文件完整并理解风险后继续。
>
> The installer has no Developer ID signature or Apple notarization. It requires administrator approval to install a privileged background service. Proceed only if you trust the source and have verified the download.

{{changes}}

## 安装与升级

1. 下载下方的 `Continuum-{{version}}-arm64.dmg` 和 `.dmg.sha256`。在下载目录执行下方校验命令，确认显示 `OK`。校验和只能验证文件一致性。
2. 保持屏幕打开。升级前关闭盒盖模式，无需卸载。打开 DMG，双击里面的 PKG，按提示授权安装。
3. 若 macOS 无法验证开发者，仅在确认来源可信且文件未被篡改后，按 [Apple 安全说明](https://support.apple.com/zh-cn/102445) 在“系统设置 → 隐私与安全性”中为这个安装包选择“仍要打开”。请勿关闭 Gatekeeper。若校验失败、文件损坏或系统提示恶意软件，请停止安装。
4. 从“应用程序”打开 Continuum，确认主窗口显示“已就绪”且传感器读数正常。使用盒盖模式时请保持通风。

本版仅供手动下载安装，未推送到 Sparkle。[中文安装与恢复说明](https://github.com/eddysaynun/Continuum/blob/v{{version}}/README.zh-CN.md#安装)

## Verify the download / 校验下载

```sh
shasum -a 256 -c Continuum-{{version}}-arm64.dmg.sha256
```

## Install or upgrade

1. Download the DMG and its matching SHA-256 file. Run the command above in the download folder and check for `OK`. A checksum verifies file consistency only.
2. Keep the lid open. Turn off Keep Awake before upgrading and leave the old version installed. Open the DMG and double-click the PKG to install the app and helper together.
3. If macOS cannot verify the developer, follow [Apple’s guidance](https://support.apple.com/en-us/102445) to use **System Settings → Privacy & Security → Open Anyway** only if you are sure the installer is trustworthy and intact. Keep Gatekeeper enabled. Stop on a checksum mismatch or a malware or damage warning.
4. Open Continuum from Applications. Check for “已就绪” (Ready) and valid sensor readings. Keep your Mac ventilated when using Keep Awake.

This release is a manual download only. It is not in the Sparkle feed. [Installation and recovery guide](https://github.com/eddysaynun/Continuum/blob/v{{version}}/README.md#install)
