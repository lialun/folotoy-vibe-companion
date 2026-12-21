**简体中文** · [English](install.md)

# 在 Mac 安装 Vibe 伴侣

**请搭配使用 [Mac 客户端 1.1.2](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.2) 和[设备固件 1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0)。** 已使用 1.1.0 固件的设备只需更新 Mac 客户端。完整刷机可能重置配对和设置，请先记下重要配置。

支持 **macOS 13+**，Apple Silicon 和 Intel 通用。从
[GitHub Releases](https://github.com/lialun/folotoy-vibe-companion/releases/latest) 下载 DMG 或 ZIP。

1. **安装：**把 **Vibe 伴侣.app** 拖入“应用程序”，从那里打开。
   更新时先退出旧版，再替换 App。
2. **允许打开：**若被系统拦截，进入**系统设置 → 隐私与安全性 → 仍要打开**。
   若提示“已损坏”且没有“仍要打开”，确认文件来自本项目 Release，核对附件
   `SHA256SUMS.txt` 后，在终端执行以下命令，再重新打开：

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Vibe 伴侣.app"
   ```

3. **连接设备：**安装配套固件，在 App 点击设备的“连接”，再在设备上按上键确认。
   同一设备的 Wi-Fi／BLE 合并显示，可同时连接并自动切换。允许局域网／蓝牙访问。
   换电脑也通过设备确认，详见[设备连接](connections.zh_CN.md)。
4. **配置语音（可选）：**安装 [BlackHole 2ch](https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg) 和
   支持按住说话的输入法。安装 BlackHole 后重启电脑。
   在“连接与语音 → 本机快捷键”选择[微信输入法](https://z.weixin.qq.com/)或豆包输入法，
   伴侣会重新读取该输入法当前的长按快捷键，并用于设备语音输入。
   “其他输入法”始终可用，录入与输入法一致的长按快捷键即可。切换后仍会保留手动组合。
   伴侣不会改变系统输入源或修改输入法设置。
   在下方“语音通道”核对长按语音、麦克风和全局唤起。点对应行的“打开设置”，
   为微信“按住说话”和豆包“长按模式”设置不同组合，麦克风选 **BlackHole 2ch**。
   返回伴侣会重新检测。其他输入法及无法识别的版本请手动核对。
   在**系统设置 → 隐私与安全性 → 辅助功能**中开启 **Vibe 伴侣**。
   只用 Agent 提醒时跳过本步。

需要授权时，点“本机快捷键”中的“前往授权”，打开“Vibe 伴侣”开关，返回后自动检测。
从 v1.1.1 或更早的公开版本升级到固定签名版时，macOS 可能要求重新授权一次。若开关已打开但仍提示未授权，
再移除旧条目，从“应用程序”添加当前 App。

保持电脑唤醒，选中输入框。按住设备上键说话，松开结束，短按下键回车。
关闭窗口后 App 仍在菜单栏运行；退出 App 才停止接收。设备配对信息不保存在钥匙串中。
