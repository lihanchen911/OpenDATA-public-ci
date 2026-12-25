# Third-Party Notices / 第三方声明

## OpenHOYI (https://github.com/boolean93/openhoyi)
- License: **GNU General Public License v2.0 only (GPL-2.0)**（见本仓库 `LICENSE` 全文）
- Copyright: Copyright (C) boolean93 and OpenHOYI contributors
- 本项目 OpenDATA 是一款面向 **温豆季 Wendougee DATA-S** 的 iOS 衍生应用。其以下部分直接移植或改编 OpenHOYI 源码与资源，并按 GPL-2.0 授权与开源：
  - 主题色板与导航视觉（`theme_palettes.xml`、`shell_colors.xml`、`colors.xml`）
  - 矢量导航与分类图标（`res/drawable/nav_*.xml`、`settings_category_*.xml` 等，转为 SwiftUI `Path`）
  - 首页双锅炉圆形温控表盘几何与绘制逻辑（`BoilerTemperatureDial.kt` → `BoilerTemperatureDial` SwiftUI View）
  - 首页预设槽位模型（`PresetSlots.kt`、`HomeDirectPresetSlots.kt` 的 A–D 四槽定义）
  - 导航模型与可见性规则（`TaskNavigationModel.kt`、`NavigationVisibilityPreference.kt`）
  - HOYI.AI 系统提示词安全策略、分页/调用预算参数与 7 个引导模板（`AiChatPolicy.kt`、`AiPromptTemplates.kt`、`res/values/ai_chat.xml`）
  - Open MCP 工具命名、Scope 权限模型、提案收件箱与原生确认语义（`OpenHoyiToolRegistry.kt`、`open-mcp-core`）

## 温豆季 DATA-S 协议参考
- 温豆季公开资料与社区实现：`Wendougee/wendougee-sdk`、`drobekk/GeeFlow`（FF55 附件桥、Modbus 曲线编码与遥测寄存器）、`dallonby/Crema`、`dallonby/LitaLite`、`bdini13/wendougee-data-ha`。
- 本仓库 `Sources/OpenDATACore/WendougeeProtocol.swift` 等为独立 Swift 实现，并通过单元测试校验编解码与已知向量。

## 电子秤协议
- TIMEMORE Coffee `open-scale-protocol`（泰摩黑镜 ESP / DOT 公开蓝牙协议文档与实机抓包向量）。
- BOOKOO 蓝牙秤社区公开协议格式（OpenHOYI `Protocol.kt` 测试向量核对）。
