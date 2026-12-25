# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.4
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
