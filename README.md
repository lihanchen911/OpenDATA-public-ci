# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.5
- **新增 BOOKOO Motto80 磨豆机蓝牙连接（官方开放 GATT 协议）**：
  - 协议栈纯函数位于 Core `Motto80Protocol.swift`（`A5 01` 8 字节小端分片、2 秒重组超时、`appHello` 握手、同包 `baseInfo`/`periodInfo`/`response` 拆分、`geneSetting` / `grindPreset` / `grindSection` 请求构造、官方 FNV-1a 双哈希 32 位 UID），附 `Motto80ProtocolTests` 13 项官方测试向量单测。
  - `DirectGrinderManager` 独立 `CBCentralManager`，与咖啡机、BOOKOO/黑镜电子秤**同时共存**；按广播名 `BOOKOO MT80 …` 识别（官方 Custom Service UUID 不在广播包内），`withResponse` 严格串行分片写入、单在途请求按业务模块键关联（不按 sequence）、5s 握手超时、6s 请求超时与断线自动清理。
  - **实时遥测（5Hz）**：传感器实测刀盘间距 µm、研磨转速、下豆速度、刀仓湿度、累计研磨次数、运行状态（兼容新旧固件 `HighSpeedClean`/`HIGHSPEEDCLEAN` 等大小写）、当前预设档位、固件版本（`releaseVer` 自动格式化为 `x.y.z.bbbb` 并检查最低 `v1.2.19.0820`）。
  - **远程控制**：研磨转速 500–1500 RPM、下豆速度 10–65 RPM、切换 N 档 / 预设 0–9、自动停止/放杯检测/加速清粉开关、背光亮度、休眠时间。
  - **预设 CRUD**：读取/新增/编辑/删除机器本机预设（保留原 UID，删除前二次确认并自动重排下标），另展示 `grindSection` 研磨区间。
  - **STUDIO 极简 UI 与入口**：新增「磨豆机」页面（`GrinderView`，自适应宽屏双栏/窄屏单栏，带离线演示磨豆机）；左轨（非紧凑态）底部新增磨豆机状态卡，快捷「设备连接」弹窗新增磨豆机卡与实时间距卡；设置新增「磨豆机连接（BOOKOO Motto80）」区块可原生 push 进控制台，支持「导航显示磨豆机」开关。DATA-S 机身桥接磨豆机标注「仅 BGM_/Milo」，避免混淆。
  - **官方边界如实标注**：官方当前固件尚未开放 BLE 远程启动/停止研磨（安全评估中），且远程写 `bladeGap` 只改设定数值不改物理刀盘（物理调磨需手动），App 不伪造这两个能力。

## 历史版本 v0.3.4
- **多 AI 服务商与自定义 Key（不再绑定 DeepSeek）**：
  - 内置 9 家预设 + 自定义接口：DeepSeek、豆包（火山方舟）、Kimi（月之暗面）、智谱 GLM、通义千问（阿里云百炼）、OpenAI、Claude（Anthropic 原生）、Gemini（Google 官方 OpenAI 兼容端点）、硅基流动 SiliconFlow，以及「自定义接口」。
  - **双协议支持**：OpenAI 兼容 `/chat/completions`（Bearer 认证）与 Anthropic 原生 `/v1/messages`（`x-api-key` + `anthropic-version: 2023-06-01`），Anthropic 自动完成 system 分离、工具定义 `input_schema` 转换、连续 `tool_result` 合并进单个 user 消息、`tool_use` ↔ `tool_calls` 转换与角色交替规整（纯函数位于 Core `AIProviders.swift`，附 `AIProviderTests` 单测）。
  - **每家独立记忆 Key 与端点**：每个服务商的 API Key 分开存 iOS 钥匙串（`ai.apikey.<id>`，旧 `deepseek.apikey` 自动兼容读取不丢 Key），Base URL / 模型 / 协议各自独立记忆；切换服务商立即换用该家的 Key，「已存 Key 的服务商」胶囊可一键切换。
  - 常用模型胶囊一键选 + 模型框自由手填（支持火山方舟 `ep-...` 接入点 ID 或任意新模型名），API Base URL 可改；「接口协议」也可手动在 OpenAI 兼容 / Anthropic Claude 间切换；提供各家官方 Key 管理页快捷链接。
  - 400 参数自动降级：遇到模型不支持 `response_format` / `temperature` / `tool_choice` 时自动去掉该参数重试（不再丢失工具列表）；AI 闭环调参 JSON 提取支持截取首个 `{...}` 容错代码块与前后说明文字。AI 身份统一为 **DATA.AI**（系统提示词、聊天页、设置、提案来源 `DATA.AI`）。
- **App 图标去 HOYI 改 Open DATA**：`AppIcon.png` 重绘为与原版同款 Helvetica 系黑底白字字标（上方 `Open`、下方粗体 `DATA`），RGB 无透明通道 1024×1024；桌面显示名保持 `OpenDATA`，「关于」版本号同步 0.3.4。
- **压力/流量曲线卡片修复（IMG_2312）**：
  - 补齐卡片内边距（详情卡 `top 14 / 左右 14 / bottom 12`，萃取前摘要卡 `padding 14`），标题、轴标签、右上角分段器不再贴边或顶出卡片右边框。
  - 去掉重复的「阶段目标示意，不代表实际时间走势。」（组件内保留一份，编辑器页需追加互斥说明时传 `showsFootnote: false`）。
  - 图表容器与图例行补 `maxWidth: .infinity`；网格线改为深浅色自适应细灰线（深色下不再刺眼亮白），刻度与说明文字统一 `studioMuted`，流量标签补齐 `ml/s` 单位。

## 云端编译与下载
- 分支：`main`；GitHub Actions workflow：`Build unsigned IPA (Xcode 26 / macOS 15)`（`.github/workflows/build-ios.yml`）
- 产物：未签名 `OpenDATA-unsigned.ipa`（Bundle ID `io.opendata.mobile`，iOS 16.0+，arm64，`TARGETED_DEVICE_FAMILY=1,2` 原生支持 iPhone 与 iPad）
- 自签安装：Sideloadly / AltStore / SideStore / TrollStore。真机协议请先演示模式再小水量联调。

## 许可证与来源声明
- 本项目遵循 **GPL-2.0-only**（见 `LICENSE`）。
- UI 布局、Studio 组件、文案键、矢量图标路径与提示词策略参考并改编自 OpenHOYI（GPL-2.0-only）。
- DATA-S 蓝牙协议参考公开开源社区（GeeFlow、wendougee-data-ha、Crema 等）公开实现交叉核对，非温豆季官方或 OpenHOYI 官方出品。
