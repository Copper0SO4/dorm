# Dorm 项目交接文档 (agents.md)

## 1. 项目概览

- **应用名称**：Dorm（全称：`Dorm Organizes Roomates' Matters`，包名：`dormos`，当前版本：`0.18.14+41`）
- **定位**：离线优先的跨平台寝室协作应用，支持公共账本/结算、AI 闪记与外卖拼单小票、卫生排班、公共物资、寝室事务、可选 GitHub Git/SSH 云同步、局域网网页工作台以及原生/网页斗地主牌桌。
- **技术栈**：
  - Flutter（`>=3.50.0`）/ Dart（`>=3.14.0 <4.0.0`），`material_ui`
  - 本地存储：`sqlite3`（Schema v8）
  - Git 同步与加密：`git2dart`、`cryptography`、`crypto`
  - 桌面与移动端能力：`file_selector`、`path_provider`、`url_launcher`、`zxing2`、`mobile_scanner`（Android 扫码）
- **平台支持**：Windows x64、Linux x64、Android ARM64、局域网 Web。更多历史演进见 [docs/development.md](docs/development.md)。

---

## 2. 目录结构

- `lib/main.dart`：应用入口（`DormBootstrap`、`_openDorm`），负责打开本地数据库与初始化 `CloudSync`。
- `lib/app_identity.dart`：应用名称常量（`dormName`、`dormFullName`）。
- `lib/domain/`：纯 Dart 领域模型与业务计算
  - 账本与分摊：`ledger.dart`、`settlement.dart`、`spending.dart`、`models.dart`（`Member` 支持 `aliases` 室友别名；`BillDraft` 支持自定义 `createdAt` 消费时间与混合分摊）
  - 协作业务：`matters.dart`、`schedule.dart`、`procurement.dart`、`draw.dart`、`party_tools.dart`
  - AI 闪记与拼单：`ai_flash_note.dart`（多模态截图/口语结构化解析、室友别名匹配、未指定参与人/付款人/陌生人名反问、外卖满减最大余数法精准分摊、离线规则兜底、复古小票数据生成）、`clipboard_image.dart`（桌面端剪贴板图片读取）
  - 配置与协议：`preferences.dart`（`selectAllParticipants` 默认 `false`；`botProviderConfigs` 按 AI 平台独立分槽存储）、`cloud.dart`、`identity.dart`
- `lib/data/`：SQLite 仓储与传输层（`sqlite_repository.dart`、`sqlite_cloud.dart`、`sqlite_identity.dart`、`data_location.dart`、`local_directory.dart`、`cloud_sync.dart`、`github_transport.dart`、`ssh_vault.dart`、`cloud_proxy.dart`、`dorm_invite.dart`、`invite_qr.dart`、`qr_image.dart`、`lan_server.dart`、`lan_api.dart`）。
- `lib/game/`：斗地主规则、房间状态、AI 机器人与通用多模态 HTTP 客户端（`bot_profile.dart` 支持 Google AI Studio Gemini / DeepSeek / OpenAI 兼容 / Anthropic，`bot_api.dart` 提供 `completePrompt` 支持文本与图片 Base64 直传）。
- `lib/ui/`：Flutter 页面与组件（`ai_flash_note_page.dart`、`bot_api_dialog.dart`、`members_dialog.dart`、`ledger_page.dart`、`settings_page.dart`、`card_table.dart`、`camera_qr.dart`、`save_document.dart`、`tools/` 等）。
- `assets/`：内置字体 `NotoSansSC.ttf`、局域网工作台前端资源 `assets/lan/`、牌桌音效 `assets/cards_audio/`。
- `test/`：单元测试与 Widget 测试（含 `test/ai_flash_note_test.dart`、`test/bot_api_test.dart`、`test/bot_api_settings_test.dart`、`test/repository_test.dart`、`test/app_test.dart` 等）。
- `linux/`、`windows/`、`android/`：各平台原生 Runner。

---

## 3. 平台差异与实现细节

- **数据目录（`lib/data/local_directory.dart`）**：
  - 支持通过环境变量 `DORM_DATA_DIR` 指定独立数据目录（Windows 与 Linux 均生效）。
  - 默认路径：Windows 为 `%APPDATA%\org.dormos\dormos\dormos`；Linux 为 `getApplicationSupportDirectory()/dormos`（通常为 `~/.local/share/org.dormos.dormos/dormos`）。
  - 数据目录迁移向导（`DormDataLocation.open`）仅在 `Platform.isWindows` 启用。
- **桌面剪贴板截图（`lib/domain/clipboard_image.dart`）**：
  - Linux 自动探测 `wl-paste`（Wayland）或 `xclip`（X11）读取 `image/png`；Windows 通过 PowerShell `System.Windows.Forms.Clipboard` 读取图片。
- **SSH 凭据权限（`lib/data/ssh_vault.dart`）**：
  - Windows 使用 `icacls.exe` 限制目录 ACL；Linux 等非移动平台使用 `chmod 700`（目录）和 `chmod 600`（文件）。
- **原生 MethodChannel**：
  - `dorm/cards/audio`：Windows 通过 `PlaySoundW` 播放 WAV 音效；Linux/Android 回退至 `SystemSound.play(SystemSoundType.click)`。
  - `dorm/cards/window`：Windows 与 Linux 支持 F11 牌桌全屏切换；Android 用于进出牌桌横屏切换。
  - `org.dormos.dormos/documents`：Android SAF 导出保存文件。

---

## 4. 常用开发与验证命令

```bash
flutter analyze
flutter test
flutter build linux --debug
flutter build linux --release --target-platform linux-x64
flutter build windows --release
flutter build apk --release --target-platform android-arm64
```
