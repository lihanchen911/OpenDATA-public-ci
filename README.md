# OpenDATA — 温豆季 DATA-S 智能控制 App（iOS，OpenHOYI 移植版）

OpenDATA 是以开源项目 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）为源码蓝本，移植到 **iOS SwiftUI** 并接入 **温豆季 DATA-S** 的非官方咖啡机控制与 AI 调参应用。

## 与 OpenHOYI 源码的对齐内容
- **原版界面与视觉**：精确色板（`#F6F4F0` 暖米白、`#087A78` 经典青绿等 4 套主题色板）、原版 17 个 SVG VectorDrawable 矢量图标逐 path 移植（`OHSVGIcons.swift`）、原版表盘几何（`BoilerTemperatureDial.kt` 半径、148°/244° 弧线、25 刻度、薄荷目标胶囊与手绘杯/云图标）1:1 移植为 SwiftUI `Canvas`。
- **首页与导航**：双锅炉圆表盘 + 加热开关 + `−/+` 步进、A–D 直接预设 2×2 网格（`PresetSlots` / `HomeDirectPresetSlots`）、底部导航「首页 / 曲线 / 历史 / 豆子 / 秤 / 设置」（`TaskNavigationModel` primary + tools，支持开关豆子/秤入口）、萃取全屏覆盖并锁定底部导航（`extraction_nav_locked`），底部红色「立即停止萃取」零二次确认。
- **曲线库与原生编辑器**：参考 `curve-library-v2.png` 的阶段阶梯缩略图列表、三栏指标、阶段目标横段图（附「阶段目标示意，不代表实际时间走势」注释）与「用于本杯 →」。原生编辑器严格执行压力/流量互斥、禁末段浸泡、最多 12 段及 `ProfileCompiler` 安全校验，**只有显式点击「保存到曲线库」才保存**；保存成功后直接给出「下发到工作槽」「下发并用于本杯」下一步按钮。
- **HOYI.AI**：内嵌 `AiChatPolicy.SYSTEM` 原版英文安全策略（补充 DATA-S 参数映射说明）+ `AiPromptTemplates.kt` 7 个引导模板与「输入框非空弹窗确认覆盖、自动定位填空光标」规则（`AiPromptTemplates`）。对话工具采用原版命名：`machine_context`、`list_curves`、`custom_curve_document`、`extraction_history`、`extraction_samples`、`bean_inventory`、`bean_detail`、`present_curve_cards`（仅允许本轮读取过的 ID）、`propose_custom_curve`、`propose_bean_entry`、`propose_brew_review`。AI 绝不保存或操作机器。原跨杯自动闭环 L1/L2/L3（默认 L2）与完杯 AI 评价保留。
- **Open MCP**：对齐 `OpenHoyiToolRegistry.kt` 的 21 个工具命名、`McpToolAnnotations` 注解与 Scope 授权模型（`propose` 默认开，`write:curves`/`write:notes`/`write:beans`/`disconnect` 默认关）。提案进入统一「待确认提案收件箱」，只打开预填原生编辑器，绝不写机器。MCP 不提供启动/停止萃取或修改锅炉加热的工具。
- **DATA-S 协议与配件**：基于温豆季公开 SDK 与社区开源协议研究（Modbus/FF55 BLE）实现工作槽曲线写入与回执校验、双锅炉控制、冲洗、手动定压、自由变压/流、机身秤/磨豆机桥接，另支持手机直连泰摩黑镜 ESP/BOOKOO 电子秤。

## 许可证
GPL-2.0-only。移植自 OpenHOYI 的部分详见 `THIRD_PARTY_NOTICES.md` 与 `LICENSE`。
