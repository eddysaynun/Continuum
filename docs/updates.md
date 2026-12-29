# Continuum 更新与发布

## 应用行为

「打开详情 → … → 检查更新」立即查询更新。手动检查时，用户确认后才开始下载。「自动更新」默认关闭。开启后，[Sparkle 2](https://sparkle-project.org/documentation/customization/) 在应用运行期间约每 24 小时检查一次，在后台下载符合条件的完整 PKG，然后提示用户授权安装。安装后台服务需要管理员授权，无法静默完成。关闭开关会停用后续自动检查和下载。旧版仅授权检查的用户需要重新开启。此前未内置 Sparkle 的版本需要先手动升级一次。

应用从 GitHub 读取 [appcast.xml](../updates/appcast.xml)。只有开启 Sparkle 发布的版本才会写入清单。应用要求清单签名、应用标识匹配和更新包签名，签名验证失败不会随时间放宽。普通用户进程负责更新，特权服务不接受网络地址、安装路径或任意命令。

应用和服务需要一起更新，因此只接受 [PKG 更新](https://sparkle-project.org/documentation/package-updates/)。合盖模式已开启时会中止本次更新，关闭后可手动重试。若下载开始后才开启合盖模式，应用会在 Sparkle 请求延迟重启决策时等待，待服务已连接、控制命令已完成且确认合盖模式关闭、休眠恢复无待处理操作后，才继续安装。更新前请保持屏幕打开。安装器在停止旧服务前确认正常休眠，保留用户设置并检查新服务是否已注册。更新失败时请保持屏幕打开，使用可信的完整安装包恢复。当前没有自动回滚。

从 0.3.4（构建 14）起，使用配套的应用和服务安装后续更新时，还需要最近 5 秒内确认系统允许休眠，且没有待重试的状态写入。没有近期读数时，应用会主动请求复查。若读取失败或其他工具仍禁止休眠，安装会继续等待。应用连接期间，服务每隔约 15 秒重新检查一次，也可在“运行诊断”中手动复查。只读检查不会修改电源设置。

## 本地验证

在 Apple Silicon Mac 上运行 `make test-updates`，需要 Apple 命令行工具和 Python 3。首次构建由 SwiftPM 下载锁定版本的 Sparkle。测试本身只访问监听在 `127.0.0.1` 随机端口的 HTTP 服务。

测试从本地 PKG 提取 Sparkle，使用同一份更新控制器、独立应用标识、临时签名密钥和模拟用户确认。它检查默认不联网、空清单、版本比较、错误应用、非 PKG、合盖模式和篡改清单。随后确认自动更新无需点击即可下载完整 PKG，在解包安装前退出，验证开关跨重启保存及关闭后不再联网。脚本比对实际下载内容，用 Sparkle 的 `sign_update --verify` 检查原包和篡改包。延迟重启通过回调模拟，不会修改系统休眠状态或覆盖已安装的应用。

## 维护签名密钥

本机签名使用登录钥匙串中的 Sparkle 账户 `com.edward.continuum.sparkle`。公钥保存在 [Info.plist](../packaging/Info.plist) 的 `SUPublicEDKey`。运行以下命令只显示已有公钥。

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account com.edward.continuum.sparkle -p
```

在首次正式发布前，请将私钥安全备份到仓库外的加密存储。PKG 更新无法靠更换 Apple 证书找回丢失的更新密钥。不要提交密钥或在日志中打印。Sparkle 签名与 Apple 签名、公证相互独立。

## GitHub Release 流水线

1. 在 `packaging/Info.plist` 递增版本号和构建号，写好 `docs/releases/<版本号>.md` 的中英文变更说明，更新两份 README 的版本和下载链接，提交到 `main`。Sparkle 比较的是构建号。新构建号必须高于已发布的版本及待升级的测试版本。例如，0.3.4 的本机测试版为构建 13，公开版为构建 14。
2. 打开 [Actions → Release](https://github.com/eddysaynun/Continuum/actions/workflows/release.yml)，选择 `main`。普通推送只运行 CI。
3. 保持 `sparkle` 勾选，点击 **Run workflow**，发布 DMG、校验文件和完整 PKG，并更新签名清单。取消勾选只发布 DMG 和校验文件。勾选 `dry_run` 时不创建 Release、标签或清单提交，开启 Sparkle 时会验证现有清单并用随机数据测试签名。

GitHub Release 的正文取自 `docs/releases/<版本号>.md`，Sparkle 使用其中的纯文本变更说明。若只需修改当前正式版的说明，将修改推送到 `main` 后，在 Release 流水线勾选 `notes_only` 并保持 `sparkle` 开启。流程会验证已有签名、版本和公开 PKG，更新 Release 正文并重新签署清单。标签、构建号和附件保持不变。

常规 CI 在 GitHub 托管的 Intel Mac 上运行完整测试和界面检查，并交叉编译 arm64 应用及后台服务，核对两个二进制文件的架构。Release 在选定的 Mac 上再次运行原生测试、界面检查和发布测试。测试和打包脚本使用 SwiftPM 的 `native` 构建系统，通过 `--show-bin-path` 查找产物。

正式发布默认使用 `macos-26`。如果构建任务因运行器不足被取消，先确认尚未生成同版本标签或草稿，再通过 `build_host` 选择 `xcode-27` 或 `macos-15` 重新运行。所有打包环境都要求同一提交的 CI 通过。`notes_only` 在 Intel Mac 上运行，不受此选项影响。

若 Apple Silicon 队列持续不可用，可选择 `macos-26-intel`。此选项仅供 GitHub 托管的 Release 任务交叉编译。测试和隔离的 Sparkle 客户端在 Intel 上运行，SwiftPM 通过 `--arch arm64` 构建应用和后台服务。安装包仍仅支持 Apple Silicon。Intel 构建机无法启动 arm64 程序，发布前应在 Apple Silicon 上对相同提交运行 `make test` 和 `make ui-previews`。可先使用 `dry_run` 验证云端打包和更新下载。

流水线会核对安装清单、组件版本、程序架构、签名及挂载后的文件内容。Apple Silicon 构建机直接读取整包的安装选项。Intel 构建机必须确认安装器拒绝这个仅面向 arm64 的整包，再直接读取组件选项。其他安装器错误会中止发布。

云端签名使用仓库的 Actions Secret `SPARKLE_PRIVATE_KEY`，内容为 Sparkle 导出格式的单行 Base64 私钥。仅选中 Sparkle 的签名步骤读取它，由标准输入传给签名工具。维护者应限制工作流和主分支的写权限。保留本机钥匙串和独立的加密备份。

Release 先等待同一提交在 `main` 上的 push CI 通过。检查失败、取消、超时或找不到对应运行时，发布停止。确认主分支仍指向该提交后，GitHub 托管的 Mac 才开始打包和签名。若运行器不足，等资源恢复后重试失败的 CI，再重跑 Release。只有 GitHub Actions 负责生成公开发布包，本机可用 `make test-updates` 验证隔离测试包。

发布前检查现有清单签名、应用标识、公钥、构建号和包内版本。先签名，再上传草稿并核对摘要。公开后回下载全部附件，逐字节验证成功才提交 `updates/appcast.xml`，并核对远端提交中的原始字节。若 Release 已发布但推送清单失败，先核对远端标签、附件和清单状态，避免覆盖或重建同名包。清单缓存可能延迟刷新。

此流程发布的 PKG 仍未经 Apple 公证。在本机 macOS 27.2.1 上，已安装的 0.3.3（12）通过回环更新源自动下载 0.3.4（13），验签、用户授权、安装、重启和保护服务重连均通过。其他 macOS 版本和受管理设备的安全策略可能不同。

## 公证版与 Sparkle 发布检查

1. 核对提交与版本，递增 `CFBundleVersion`。将 Developer ID Application 和 Developer ID Installer 证书的完整名称分别设为环境变量 `APP_SIGN_IDENTITY`、`INSTALLER_SIGN_IDENTITY`，将 `notarytool` 凭据配置名设为 `NOTARY_PROFILE`，执行 `make release-dmg`。保留生成的公证 PKG、DMG 和 DMG 校验文件。
2. 在独立测试机验证浏览器首次下载、全新安装、上一版授权升级、取消授权、失败恢复和应用重启。确认保护服务已连接，温度阈值、重启策略、安全事件及登录项均保留。
3. 将纯文本更新日志写入 `build/notes.txt`，执行 `python3 scripts/sign_update.py build/notes.txt`。脚本检查正式 PKG 的公证票据、Gatekeeper、内置版本和公钥，生成签名的 `build/appcast.xml`。不会更改线上清单。
4. 仅在明确决定发布后，将正式 PKG、DMG 和校验文件作为对应 `v<版本>` 的 Release 附件。不要上传任何 `-local` 测试文件。先发布并验证公开 PKG 下载地址和内容，再用生成文件原样替换 `updates/appcast.xml` 并提交推送。改动清单的任何字节都需要重新签名。
