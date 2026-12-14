# Dorm

**Dorm Organizes Roommates' Matters**

一款离线优先、无需自建服务器的跨平台寝室日常协作与娱乐应用。  
数据默认保存在本机 SQLite，可选通过私有 GitHub 仓库实现多端云同步，也支持一键开启局域网网页工作台。

- 最新安装包下载：[GitHub Releases](https://github.com/Copper0SO4/dorm/releases)
- 支持平台：**Linux (x86_64 AppImage)** · **Windows (x64)** · **Android (APK)** · **局域网网页**

---

## 核心功能

主界面采用 4 个一级页面（宽屏侧边栏 / 窄屏底部导航）：

### 1. AI 助手
把聊天记录、口语指令或消费截图直接变成结构化操作，降低平时手动录入的门槛：
- **自动区分查询与操作**：既可以直接提问汇总（如某人还欠多少钱，支持一键复制回复），也可以直接记账、登记收款、结算、安排排班、更新物资与待办。
- **多模态截图输入**：支持选择图片或在桌面端直接 `Ctrl+V` 粘贴截图附件，结合文字说明由模型统一识别。
- **信息缺失主动反问**：遇到未说明付款人、未指明参与分摊成员、出现未知人名/「我」，或命中同日多笔同名账单时，按时间粒度给出可点选的确认卡片。
- **本机多模型预设**：支持 Google AI Studio（Gemini）、DeepSeek、OpenAI 兼容接口及 Anthropic，可保存多份命名配置一键切换。**所有模型配置与 API Key 仅保存在本机，不参与云同步与备份导出。**

### 2. 公共账本
- 支持**公共平摊 + 个人专属费用**混合记账，所有金额按整数分持久化，避免浮点误差。
- 支持成员别名、自定义消费时间、部分/全额转账登记、跨账单批量核销（结算中心）、月度支出分析、CSV 导出与修改记录追踪。

### 3. 寝室日常
将高频度较低的三项事务统一收口在顶部切换栏中：
- **卫生排班**：按日/周自动轮换，支持日历回看、打卡、改派与互换班次。
- **公共物资**：记录库存、位置与状态，支持低库存提醒，采购时可直接关联生成账单。
- **寝室事务**：看板/列表视图，支持指派负责人、截止日期、优先级与归档。

### 4. 寝室工具箱
- **随机工具**：3D 抽签、随机分组、骰子、数字炸弹（支持自定义惩罚清单），均适配减少动态效果与墨水屏模式。
- **斗地主**：
  - 支持 2–8 人、1–4 副牌、经典 / 单癞子 / 天地癞子、连炸、全员记牌器与自定义局数。
  - 支持**本地电脑**与**大模型 API 电脑**陪玩，以及局内 AI 出牌提示、托管和牌桌聊天。
  - 支持**本机单人**、**局域网联机（含手机/电脑浏览器免安装 Canvas 牌桌）**以及**基于 GitHub 仓库的在线异步联机**。
  - 房主可在牌桌菜单「调试」中输入 `/gui on` 开启可视化调试面板（`/gui off` 关闭）。

---

## 数据存储、云同步与局域网

### 本机数据与备份
- 本机数据库位于各平台应用支持目录下的 `dormos/dormos.sqlite3`（Linux 支持通过环境变量 `DORM_DATA_DIR` 指定独立目录，Windows 可在设置中更换配置目录）。
- 支持在「设置 → 本机数据」中导出 `.dormbak`（SQLite 格式，不含本机密钥与同步配置）或执行恢复出厂设置。

### GitHub 云同步（零服务器方案）
1. 在 GitHub 创建一个**私有仓库**。
2. 打开 Dorm「设置 → 云同步 → 生成 SSH 密钥 → 复制公钥」，添加到仓库的 `Settings → Deploy keys` 并勾选 **Allow write access**。
3. 回到 Dorm 填入仓库地址与操作者名称并保存即可。

- **内置 Git/SSH 运行库**：无需在系统另装 Git，私钥仅存于本机受权限保护的 `cloud-credentials` 目录，连接使用 GitHub SSH 443 端口并核验官方主机指纹，支持 HTTP CONNECT / SOCKS5 代理。
- **一键邀请室友**：配置完成后可通过「分享仓库二维码」或导出 `.dorm` 文件让室友扫码/导入加入（Android 支持摄像头直接扫码）。
- **冲突处理与退出保护**：业务快照写入独立分支 `dormos-data`；检测到并发冲突时提供逐条对比保留界面；存在未推送的本地改动时，退出应用会弹出同步提醒。

### 局域网工作台
在桌面端或手机端打开「设置 → 局域网服务器」启动服务后，同一 Wi-Fi 下的室友扫码或打开链接即可在浏览器中直接记账、打卡、管理物资或加入斗地主牌桌。

---

## 开发与构建

环境要求：Flutter `3.50+`、Dart `3.14+`。

### 代码检查与测试
```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

### Linux (x86_64)
```bash
flutter build linux --release --target-platform linux-x64
# 可选：打包为 AppImage（需安装 appimagetool）
./tool/package-linux-appimage.sh
```

### Android (APK)
```bash
flutter build apk --release
# 或仅构建 ARM64 分包
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

### Windows (x64)
```powershell
flutter build windows --release
# 可选：使用 Inno Setup 打包安装程序
.\tool\package-windows.ps1 -InnoCompiler $iscc -ReleaseDir .\build\windows\x64\runner\Release -OutputDir .\dist
```

---

## 项目结构

| 路径 | 说明 |
| --- | --- |
| `lib/domain/` | 业务模型、整数分结算算法、AI 助手 Prompt 与上下文解析、仓储接口 |
| `lib/data/` | SQLite schema、事务实现、GitHub 云同步、SSH 密钥库、局域网服务 |
| `lib/game/` | 斗地主规则引擎、联机房间状态机与多平台大模型 HTTP 客户端 |
| `lib/ui/` | Material 3 跨平台界面与交互组件 |
| `test/` | 业务规则、云同步、AI 解析与 Widget 测试 |
| `tool/` | Linux AppImage 与 Windows Inno Setup 打包脚本 |

---

## AI 辅助开发说明

本项目在研发全流程中结合了多类 AI 编程工具协作完成：
- **架构设计与从零搭建**：利用 AI 进行需求拆解、跨平台数据模型（SQLite Schema / 整数分账本 / GitHub 无服务器同步协议）与核心页面原型生成。
- **功能迭代与工程打磨**：借助 AI 辅助实现多模态 AI 助手、歧义反问交互、4 页面导航整合、跨平台打包脚本与自动化测试修复；所有关键业务逻辑、真机/桌面联调与发布验证均由团队成员人工把关完成。
- 更详细的迭代记录见 [docs/development.md](docs/development.md)。

---

## 开源许可与参考

- 本项目源代码基于 **[MIT License](LICENSE)** 开源。
- 中文字体内置 [Noto Sans SC](https://github.com/google/fonts/tree/main/ofl/notosanssc)（SIL Open Font License 1.1，见 [assets/fonts/OFL-NotoSansSC.txt](assets/fonts/OFL-NotoSansSC.txt)）。
- 斗地主计分与自定义牌型参考 [浙江大学智力运动会斗地主计分规则](https://mse.zju.edu.cn/_upload/article/files/98/21/4d4cd29e4ecb841f5c14bb54499c/fa1f054b-5b23-4432-87f1-5df1219e3b33.pdf)、[JJ 斗地主帮助](https://www.jj.cn/news/320/20110920103700018196.shtml) 与 [波克癞子斗地主说明](https://www.pook.com/games/lzddz.html)。
