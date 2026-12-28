**简体中文** · [English](release.md)

# 构建与分发

本项目通过 **GitHub Releases** 分发，无需付费 Apple 会员或上架 App Store。
免费签名不会获得 Apple 公证，首次打开时可能需要单独确认，详见[安装说明](install.zh_CN.md)。
正式发布状态以每个版本的验收记录为准。

## 桌面端更新签名

构建脚本按 SHA-256 固定 Sparkle 2.11.1，首次构建可能需要联网。单独构建 Agent 命令行辅助程序，让它可以脱离应用包运行。每次发布要提升版本，每段范围 0 到 999。内部构建号为主版本 × 1,000,000 + 次版本 × 1,000 + 补丁版本。

沿用现有应用签名身份。在限制发布标签的 `macos-signing` 环境额外配置 `VIBE_SPARKLE_ED25519`，值为 32 字节 Sparkle 签名种子的 Base64。密钥在仓库外单独备份，对应公钥必须匹配 `macos/app/Info.plist` 的 `SUPublicEDKey`。丢失时需人工迁移。切勿用正式密钥签署测试应用。此密钥与固件密钥相互独立。

标签发布和仅桌面端发布都应开启正式签名，配置两种桌面端签名材料后执行 `bash macos/build.sh`。每次最新正式 Release 都要上传**保持原样**的 `appcast.xml` 和对应版本 ZIP、DMG、校验和。清单内嵌版本说明并指向具体标签。客户端通过 `releases/latest/download/appcast.xml` 校验签名清单，解压前验证 ZIP 签名。新版缺少清单将导致自动检查失败。未配置更新密钥的开发构建不会生成清单。

用隔离的两版应用检查清单和 ZIP 分别切换线路、篡改拒绝、原位升级。更新后核实设置、辅助功能、设备重连、语音和独立 Agent 辅助程序。现有固件没有安装完成通知，桌面端收到已认证设备的手动固件检查请求后，保守推迟重启七分钟，覆盖常规下载和首次启动时间。

## 本地固件

安装并激活 ESP-IDF **5.5.3**，目标 ESP32-C3，工具链不要加入提交。
运行 `./tools/validate.sh`，包含官方与本应用的主机测试、独立目录构建、合并镜像校验和配套调试归档。
**首次从单 factory 版 Vibe 迁移**。使用同一次构建的 `build/Vibe-USB-migration.zip`，只适用于原 NVS 位于 `0x9000`、大小 `0x6000` 的 Vibe 布局。解压并校验 `SHA256SUMS.txt`。在获得本次烧录许可后，使用 ESP-IDF 5.5.3 环境，在解压目录执行以下命令，把 PORT 换成已确认的设备端口。

```sh
python -m esptool --chip esp32c3 --port PORT write_flash @flash_args
```

分段包写引导程序、分区表、应用和空的 OTA 选择数据，跳过 NVS 与 PHY。不要擦除全片。首次 USB 迁移没有可回退的旧槽。完整镜像从 0x0 写入可能重置设置和配对，仅用于新设备或明确需要全量重刷时。用 `tools/archive_firmware.py verify` 校验对应的 `build/firmware/<sha256>/` 归档。

**发布密钥**。门禁默认生成并复用被 Git 忽略的 `.work/ota-dev.pem`，仅供开发测试。正式构建需把 `VIBE_OTA_SIGNING_KEY` 设为仓库外受保护的 RSA-3072 私钥绝对路径。使用 ESP-IDF 的 `espsecure.py generate_signing_key --version 2` 一次性创建并安全备份。GitHub 发布标签使用受保护的 `firmware-signing` 环境中的 `VIBE_OTA_RSA_PEM_BASE64`，值为该 PEM 的 Base64。首个正式迁移包和以后 OTA 包必须使用同一签名密钥。设备不会接受其他密钥的 OTA，换密钥需重新分段迁移。未启用硬件安全启动，不烧写 eFuse。

**社区更新**。递增 `version.txt` 的三段数字版本，每段 0 到 999。验证后按授权将 `build/FoloToy-AI-Passport-full.bin` 上传到玩法 2174，核对审核上线后的 SHA-256、大小与应用头版本。仅发布 Mac 或 GitHub Release 不会触发设备升级。发布前用两版同签名固件验证保留设置、蓝牙重连、下载中断、错误签名拒绝、首次启动失败回滚和双向换槽。

## 本地 Mac App

开发机需要 Swift 和 macOS SDK，通常来自 Xcode Command Line Tools 或完整 Xcode。
只有开发者需要编译器，最终用户不需要。

```bash
bash macos/build.sh
```

脚本构建 `arm64` 和 `x86_64`，合并成通用应用，签名，运行原生协议测试，
再在 `build/macos/` 生成 DMG 和 ZIP。仅开发自用时可以设置 `VIBE_ARCHS=arm64`。
App 包含 Sparkle，最终用户无需安装 Python、Homebrew 或 JavaScript 运行环境。
语音输入另需安装 BlackHole 2ch 和微信输入法等兼容输入法；只用 Agent 提醒无需安装这些组件，
也无需快捷键控制权限。组件安装和辅助功能／局域网权限不能由 App 静默授予。

DMG 内包含 App、指向“应用程序”的快捷方式和中英文安装说明。
ZIP 是包含同一个 App 的替代下载。App 资源中包含许可及第三方声明。
`SHA256SUMS.txt` 使用可移植的文件名，默认不使用 Apple 证书或账号秘密。

### 更新与辅助功能授权

临时签名随构建内容变化，macOS 可能要求重新授权。要让本机开发版保持同一身份，
在开发机执行一次 `bash macos/sign.sh --setup-local`，之后照常执行 `bash macos/build.sh`。
脚本在登录钥匙串导入不可导出的自签名代码签名密钥，并将证书指纹保存在
`~/Library/Application Support/Vibe Companion Signing/local.sha1`。保留两者。
该操作不更改系统信任，也不授予辅助功能权限。只用这台机器签署可信代码。

正式发布使用独立证书。发布维护者可运行一次
`bash macos/sign.sh --create-release "$HOME/VibeReleaseSigning"`，在仓库外的新目录生成签名材料。
将 `macos-signing` 环境限制为 `v*` 标签，签名不需要人工审核。`macos-checks` 环境不放密钥。
将 `signing.p12` 的 Base64 编码和 `password` 内容分别保存为 `macos-signing` 的环境 Secrets
`VIBE_RELEASE_P12_BASE64`、`VIBE_RELEASE_P12_PASSWORD`，把 `certificate.sha1` 的指纹保存为
仓库变量 `VIBE_RELEASE_CERT_SHA1`。将签名文件和密码分开安全备份，限制工作流和标签写权限。
切勿将这些文件加入源码或附件。保留同一身份，不要每次发版重新生成。
标签构建缺少签名材料或指纹不匹配时停止。未配置签名的开发构建沿用临时签名。
`bash macos/test-signing.sh` 使用隔离的临时身份验证两个不同程序之间的签名连续性和失败处理。
从临时签名迁移、切换签名或渠道时可能需要重新授权。验收时应先授权已安装的固定签名版，
再原位替换为另一份同签名构建，验证实际按键发送权限和设备语音输入。

构建脚本仍保留未来可选的 Developer ID 签名和公证能力，但它不属于这次选定的免费分发流程。
可选方案需要自己的 [Developer ID](https://developer.apple.com/developer-id/)、钥匙串证书和 `notarytool` 配置：

```bash
VIBE_VERSION=0.1.0 \
VIBE_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
VIBE_NOTARIZE=1 VIBE_NOTARY_PROFILE=vibe-notary \
bash macos/build.sh
```

脚本开启 Hardened Runtime，将 ZIP 提交公证，附加并验证票据，使用 Gatekeeper 检查，最后重建 ZIP。
如果 Command Line Tools 缺少 `notarytool`／`stapler`，使用完整 Xcode。
无需 App Store 审核。证书、私钥、Apple 凭证不要放进仓库或 Release 附件。

Release 的独立安装说明附件包含完整连接指南，离开源码目录后也能阅读，不依赖仓库相对链接。

## GitHub Actions

现有工作流执行仓库／主机检查，并构建设备固件和通用 Mac App。
手动运行只产生可下载的 Actions 构建产物，不发布 Release。
主动推送 `vMAJOR.MINOR.PATCH` 格式标签（如 `v0.8.4`）后，三类检查／构建全部通过时，**公开包含两端安装包的 Release**。
只有发布任务有仓库写权限。标签构建使用上方配置的发布签名，分支测试构建使用临时签名。
`tools/package_release.py` 生成双语安装附件、合并的[发布说明](release-notes.zh_CN.md)，
以及所有上传文件的校验值。

附件包含合并固件、USB 迁移 ZIP、通用 DMG、通用 ZIP、`appcast.xml`、`INSTALL.txt`、`INSTALL.zh_CN.txt`、
`THIRD_PARTY_NOTICES.txt` 和 `SHA256SUMS.txt`。
本地生成相同发布目录时，将固件、迁移 ZIP、DMG、ZIP、`appcast.xml` 和许可声明复制到一个空目录，
执行 `python3 tools/package_release.py <目录>`。

正式发布前：完成设备验收，在干净的 Apple Silicon 和 Intel Mac 上测试，
准备中英文 changelog，选择版本和 `v0.8.4` 一类标签，
检查并更新双语发布说明，保留免费安装包，不引入付费签名依赖；附上字体／源码许可和 SHA-256 校验值。
本地命令行测试不代表 GitHub Actions 已实际运行成功。

创建仓库、推送源码和公开 Release 都是对外生效的操作。
应先完成具体文件审阅和检查，并在推送发布标签前取得发布授权；标签会启动自动公开流程。

标签与 Release 标题只使用版本号，不加应用名后缀；已有 Release 保留原名。

## 仅桌面端维护发布

没有设备运行时代码变化时，可以仅发布桌面端 GitHub Release，并醒目标明兼容的既有固件版本。不附加重新构建的固件，也不更新社区固件页面。更新产品版本、双语更新日志和发布说明，为该正式版本构建并验证通用桌面包。

上面的标签工作流总会同时发布固件；通过手动 GitHub Release 创建标签也可能触发它。仅桌面端发布时，将审查后的源码提交推送到 `main`，使用 `gh workflow disable build-firmware.yml` 临时禁用组合流程，再用 `gh release create <version-tag> --target <full-commit-sha> --notes-file <notes-file>` 附加已验证的桌面资源。确认公开附件后，用 `gh workflow enable build-firmware.yml` 恢复流程；发布失败时也必须恢复。组合流程启用时不要推送发布标签。附加 DMG、ZIP、`appcast.xml`、许可、独立安装说明及可移植 SHA-256 校验和，记录实际验证限制，并确认公开附件不含固件。

## 本地发布审阅

每轮候选包使用新的输出目录，避免混入旧版本：

```bash
VIBE_MAC_OUTPUT="$PWD/build/review/macos" bash macos/build.sh
```

真正准备发布时，通过 `VIBE_VERSION` 选择最终语义版本；上述示例不代表已选定公开版本。
打标签前审阅中英文发布概览，补充候选版本的实际验证结果。安装附件和发布说明应在
离开源码目录后仍然可读。发布打包主机测试检查完整／缺失／多版本冲突、可重复且使用
相对文件名的校验值，以及保留许可。

PR／分支检查新增独立的 `macos-checks.yml`，覆盖原生 Swift 测试和通用安装包。
两个 Mac 工作流也用 `tests/vibe/test_radio_playback.py --executable` 对安装包可执行文件
运行本地解码／网络样本；FFmpeg 仅生成测试输入，不是最终用户的运行依赖。
上游基线同步仅手动运行，发布本应用时不自动把上游合并到应用工作中。

Mac 上解析好托管组件后，运行 `bash tools/render_readme.sh` 重新生成 README 图片。
工具以示例数据渲染生产 UI，不替换已安装 App，不与设备通信。

社区图文维护在[玩法发布文案](community-copy.zh_CN.md)。图组按顺序使用 `assets/brand/v110-real/` 中编号 1 至 5 的界面特写。更新目标为 FoloToy 已有玩法 2174，提交需要当次有效的限定授权。
