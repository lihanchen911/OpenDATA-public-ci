# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.8
- **彻底修复首页点击「DATA.AI ↗」进入后的界面 Bug（真机 iOS 模拟器实测复现 + 回归验证）**：
  - **输入框高度失控撑出大白块**：原底部 `PromptTextField`（UIKit `UITextField` 桥接）只设了 `minHeight: 40` 未锁高度也未实现 `sizeThatFits`，导致输入框在 SwiftUI 高度协商中吃掉剩余高度变成约 350pt 高的巨型白块挤压聊天区。现改为 `.frame(height: 40)` 固定高度，并在 `PromptTextField` 中实现 `sizeThatFits` 固定返回 40pt，双保险锁死高度；同时支持下滑消息列表交互式收起键盘。
  - **输入文字与提示文字白底白字隐形**：原 `UITextField` 未设置 `textColor` 与 `attributedPlaceholder` 颜色，深色模式下白色文字画在写死白色底的输入框上完全看不见。现显式设置文字色（深色模式白字、浅色模式深黑字）与 placeholder 颜色（对应灰阶），输入框底色改为随模式自适应的 `studioCard`，深浅色对比度均清晰可读。
  - **深色模式下标题与卡片文字隐形**：原聊天页背景写死浅米灰 `#F2F2EF`、卡片写死 `cardStyle()` 白底，而标题/正文用默认 `Color.primary`（深色模式下为白字），导致「我是你的咖啡师调参搭档」、未配 Key 说明、入口模板卡文字全部白字浅底几乎看不见。现 AI 聊天页整体（背景、卡片、文字、边框、工具胶囊、曲线/提案卡）改为与首页一致的 STUDIO 深浅色自适应配色（`Theme.studioPage` / `studioCard` / `studioInk` / `studioMuted` / `studioBorder`）。
  - **未配 Key 填写入口发消息后永久消失**：原未配 Key 引导卡放在欢迎页内部且被巨型输入框挤出首屏，一旦发消息进入消息列表模式，该卡片就再也看不到。现改为固定在导航栏下方顶部的紧凑「尚未配置 Key → 去填写」常驻横条（`apiKeyBanner`），首屏无需滚动即可见，发消息后也永不消失，配好 Key 自动隐藏；点击「去填写」关闭聊天弹窗、跳转设置页并自动滚动定位到「1. 选择服务商 / 2. 填写 API Key」区块（已在模拟器实测精确落位）。
  - **发送按钮与键盘细节打磨**：发送按钮改为高对比「圆底 + 独立箭头」双层绘制（深色模式有字时白圆黑箭头、浅色模式黑圆白箭头），解决默认主题近黑色圆底在深色输入框内融成一片看不见的问题；点击发送自动收起键盘露出回复气泡。
  - **收件箱黑底黑字修复**：「待确认提案收件箱」空态标题原写死近黑 `Theme.ink`，在深色模式下黑底黑字几乎不可读；现改为 `Theme.studioInk` / `studioMuted` 自适应配色，实测白字清晰显示。
  - **设置页深色链接颜色修复**：`SettingsView` 全局 `.tint(Color(hex: 0x111113))` 把深色模式下的「去官网获取 Key ↗」等链接染成近黑色看不见，现改为深色浅亮蓝、浅色保持原近黑的自适应 tint。
- 版本号同步 **0.3.8 (11)**；包含 v0.3.7 AI 填写入口动线重排、v0.3.6 主图精抠去白边与 Motto80 连接增强全部能力。

## 历史版本 v0.3.7
- **AI 填写入口（设置 → AI 助手）按真实操作动线彻底重排**，解决原布局「协议/BaseURL 挡在 Key 前、获取 Key 链接藏最底、手动保存后清空框且切服务商丢未存 Key、下拉与已存胶囊割裂」的不合理格局：
  1. **选服务商（2 列网格）**：9 家内置服务商 + 「自定义接口」共 10 格 5 行排开，左圆点绿色代表已存 Key、灰色代表未配置，替代原先的下拉框 + 单独的「已存 Key 胶囊」两处冗余控件；切换服务商后「接口地址与协议」自动按类型展开（自定义）或收起（内置）。
  2. **填 API Key（核心框居中）**：「去官网获取 Key ↗」链接移到输入框正上方右侧（拿 Key → 回来粘贴动线最短）；输入框内右侧提供「粘贴」（剪贴板有文本时出现，一键填入并保存）与「眼睛」明文/密文切换；**输入即实时自动保存到钥匙串（按服务商隔离）**，切走或离开设置页不再丢未存字符；已存 Key 自动回填显示圆点，底部实时显示「尾号 xxxx」状态，清空输入框时明确提示原 Key 仍在钥匙串（避免误删，删除需点「清除 Key」经二次确认）。
  3. **选模型**：模型手填框 + 全部推荐模型胶囊用自适应流式布局（`AIChipFlow`）自动换行全部展示，不再藏进横向滚动里找不到。
  4. **接口地址与协议（折叠高级项）**：普通内置服务商默认折叠（折叠态摘要行也能看到当前 Base URL），展开后可改协议与 Base URL，并提供「恢复官方默认接口与模型」一键防呆回滚；自定义接口切过去自动展开。补充说明路径自动补全规则（支持根域名、`.../v1` 或完整请求路径）。
  5. **测试连接与结果反馈**：底部通栏「测试连接」主按钮（测试中显示进度指示与服务商名），点击自动收起键盘、先兜底保存输入框新 Key，再校验 Key/BaseURL/模型完整性；结果带绿/红状态图标显示在按钮下方并支持长按复制报错文本。
- **聊天页未配 Key 卡片直达填写区**：DATA.AI 对话首页的「尚未配置 Key」卡片新增「去选择服务商并填写 Key →」主按钮，一键关闭聊天弹窗、跳转设置页并自动滚动定位到「AI 助手（DATA.AI）」区块。
- 版本号同步 **0.3.7 (10)**。

## 历史版本 v0.3.6
- **DATA 首页主图重新精抠（解决白边与细杆断线）**：
  - 原 `data_machine.png` 上游素材本身是已被粗抠过的低分辨率 webp，边缘残留大量不透明白像素形成白边/锯齿，左侧细金属热水杆被抠成断续虚线。
  - 现换用同机位、同朝向（朝左 3/4，`DATA` 字样正向不镜像、宽高比 0.9378 不变）的 835px 高清未抠原图重新精细抠图：GrabCut + 支脚/平板/细金属双杆硬保护、内部反光与表盘高光完整保留；抗锯齿边缘全部替换为最近内侧实体像素颜色（零白污染）；输出 1127×1197 透明 RGBA。首页 hero 与连接弹窗自动共用新图，不改任何 STUDIO 布局。
- **BOOKOO Motto80 磨豆机连接可靠性与体验自查改进**：
  - **扫描不漏设备**：BLE 扫描开启 `AllowDuplicatesKey`（解决官方广播名 `BOOKOO MT80 xxxxxxxx` 较长、名字在 Scan Response 里晚一包到时首包无名被过滤后不再回调的问题）；在名称过滤前先缓存 `peripherals`；上层对候选列表做 1.5s / RSSI 变化 ≥4 的节流去抖，避免高频重复广播触发整页刷新。
  - **写入分片对齐官方保守值 20 字节**：不再随手机协商的高 MTU 放宽到 128 字节，按官方参考客户端 `SAFE_WRITE_PACKET_LEN = 20`（ATT MTU 23 最安全值）分片发送，降低固件接收缓冲溢出/分片丢失风险。
  - **5Hz 待机广播去抖省重绘**：`baseInfo`/`periodInfo`/`settings` 仅在数值真正变化时赋值更新，在线心跳 `lastSampleAt` 按 1s 节流更新——待机不再每秒 5 次重绘整页（降低约 80% 无效刷新），研磨运转中数值变化仍实时刷新，状态灯不会因心跳节流误判离线。
  - **新增磨豆机预设「回收站」（官方 tombstones + restore 完整闭环）**：
    - 预设卡右上角新增「回收站」按钮（实时显示待恢复条数），弹 STUDIO 极简回收站页：列出已删除预设名称、删除时间与是否保留统计、下拉/按钮刷新；点「恢复」即可恢复到当前列表末尾（官方规则自动重排 index）。
    - 当前预设已满 10 个时禁用恢复按钮并给出橙色中文提示（对应设备端 `CONFLICT: preset count exceeded`）。
    - 删除预设后自动刷新回收站并轻提示「可在回收站恢复」；删除确认文案同步更新。
    - 离线演示磨豆机完整模拟回收站（预置 1 条已删除示例，删除写入回收站、恢复移除并放回列表重排）。
    - Core `Motto80Protocol` 新增 `Moto80Tombstone`（`intValue`/`boolValue` 严格区分 NSNumber 0/1 与布尔）与 `grindPresetGetTombstones()` / `grindPresetRestore(uid:index:)`，新增 2 项单测（回收站请求构造与参数边界、响应解析降序与数值/布尔区分），Motto80 协议单测达 **16 项**。
- 版本号同步 **0.3.6 (9)**；已内置的多 AI Key（DeepSeek / 豆包 / Kimi / 智谱 / 通义 / OpenAI / Claude / Gemini / 硅基流动 + 自定义接口，OpenAI 兼容与 Anthropic 原生双协议）与 v0.3.4 曲线卡片修复保持不变。

## 历史版本 v0.3.5
- **新增 BOOKOO Motto80 磨豆机蓝牙连接（官方开放 GATT 协议）**：
  - 协议栈纯函数位于 Core `Motto80Protocol.swift`（`A5 01` 8 字节小端分片、2 秒重组超时、`appHello` 握手、同包 `baseInfo`/`periodInfo`/`response` 拆分、`geneSetting` / `grindPreset` / `grindSection` 请求构造、官方 FNV-1a 双哈希 32 位 UID），附 `Motto80ProtocolTests` 协议单测（v0.3.6 起扩充至 16 项）。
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
