# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.2
- **v0.3.2 真机反馈修复**：
  - DATA 主图按机身实体像素重抠（去除官方原图自带半透明灰底板在黑底上的灰框），Hero 改叠放布局、机器高度近翻倍（竖屏 Hero 220pt）。
  - 修复直连 BOOKOO 秤「一直未连接 / 未找到写入特征」根因：CoreBluetooth 对 16 位标准 UUID 的 `uuidString` 返回 4 位短串（如 `FF12`），旧版与 36 位字符串直接比较导致永远匹配失败；现改为 `CBUUID` 对象比较 + 短码规范化，全服务特征发现完统一匹配，订阅通知完成即触发连接，初始化按原版 500/500/1000ms 相对间隔发送，`withResponse` 串行写入，并加 18s 连接超时、弱信号与配对提示、`isScanning` 状态复位。
  - 电子秤页全面改用 STUDIO scheme 配色与卡片（修复深色模式白字白底），兼容竖屏、横屏与 iPad 双列。
  - 横屏细节修复：左轨设备卡状态与按钮分行不挤压、锅炉步进条目标温度不截断、A–D 预设等宽铺满同屏完整显示、左 Hero 与右栏顶底对齐。
- **严格 1:1 Studio UI**：完整保留 OpenHOYI 默认 STUDIO 皮肤（`#F2F2EF` 底、白卡圆角、5×7 点阵数字与 7 行点阵阶段柱、莫兰迪配方封面、黑胶囊选中 6 Tab），不改配色、不塞额外卡片。
- **首页机器图与命名换成 DATA**：Hero 换为温豆季官方 DATA-S 高清透明主图（已去除投影雾边，深浅色底均干净），徽标改为 `DATA`、底部胶囊与 AI 对话页改为 `DATA.AI`。
- **横屏与 iPad 原生适配（对齐 OpenHOYI `TaskLayoutPolicy`）**：
  - 左导航轨：横屏且窗口宽 `>=600pt` 时启用左侧 108pt 竖向导航轨（上方 6 项导航、下方紧凑咖啡机/电子秤状态卡）；竖屏（含 iPad 竖屏）保持原版底部 6 Tab + 顶部双状态卡。
  - 横屏首页：左侧 DATA 大图 Hero + 右侧冲泡/蒸汽双锅炉并排与横向紧凑 A–D/LAST 预设条；极窄窗口自动回落竖向叠放。
  - 横屏萃取页：左侧实时曲线大图 + 右侧支撑栏（紧凑横屏高度 `<=500pt` 时顶栏直接显示秒数与水温、右栏 2×2 紧凑遥测；更高窗口使用完整点阵遥测面板），底部固定 48–54pt 开始/立即停止大键。
  - iPad 曲线库：窗口宽 `>=620pt` 自动 2 列、`>=980pt` 自动 3 列曲线卡片。
- **DATA-S 协议核对与传输加固**：核心 Modbus/寄存器/曲线编码/FF55 与已在 DATA-S 真机运行的开源实现 GeeFlow、wendougee-data-ha 逐项一致，并补齐 12 组硬编码帧与编码向量单测；加固了点动线圈必释放（finally 语义）、启动萃取确认、双特征通知订阅完成后再初始化、BLE 分包与 `withResponse` 写入流控。

## 云端编译与下载
- 分支：`main`；GitHub Actions workflow：`Build unsigned IPA (Xcode 26 / macOS 15)`（`.github/workflows/build-ios.yml`）
- 产物：未签名 `OpenDATA-unsigned.ipa`（Bundle ID `io.opendata.mobile`，iOS 16.0+，arm64，`TARGETED_DEVICE_FAMILY=1,2` 原生支持 iPhone 与 iPad）
- 自签安装：Sideloadly / AltStore / SideStore / TrollStore。真机协议请先演示模式再小水量联调。

## 许可证与来源声明
- 本项目遵循 **GPL-2.0-only**（见 `LICENSE`）。
- UI 布局、Studio 组件、文案键、矢量图标路径与提示词策略参考并改编自 OpenHOYI（GPL-2.0-only）。
- DATA-S 蓝牙协议参考公开开源社区（GeeFlow、wendougee-data-ha、Crema 等）公开实现交叉核对，非温豆季官方或 OpenHOYI 官方出品。
