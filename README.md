# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.0
- **严格 1:1 Studio UI**：恢复 OpenHOYI 默认 STUDIO 皮肤（`#F2F2EF` 底、白卡圆角、5×7 点阵数字与 7 行点阵阶段柱、莫兰迪配方封面、黑胶囊选中 6 Tab），不再使用 Classic 青绿圆表盘，也不再在首页私加卡片。
- **原版图像资产**：内置原版 `hoyi_machine.png` 与官方 App 图标。
- **DATA-S 功能适配**：顶栏双设备状态卡、双锅炉点阵温控卡（85–100°C / 105–135°C）、A–D + LAST 莫兰迪槽位、曲线库/详情/原生编辑器、萃取页点阵遥测与无确认「立即停止」。
- **AI 与闭环**：HOYI.AI（DeepSeek）、Open MCP 工具服务、待确认提案收件箱、跨杯闭环调参（L1/L2/L3，默认 L2）。

## 云端编译与下载
- 分支：`main`；GitHub Actions workflow：`Build unsigned IPA (Xcode 26 / macOS 15)`（`.github/workflows/build-ios.yml`）
- 产物：未签名 `OpenDATA-unsigned.ipa`（Bundle ID `io.opendata.mobile`，iOS 16.0+，arm64）
- 自签安装：Sideloadly / AltStore / SideStore / TrollStore。真机协议请先演示模式再小水量联调。

## 许可证与来源声明
- 本项目遵循 **GPL-2.0-only**（见 `LICENSE`）。
- UI 布局、Studio 组件、文案键、矢量图标路径与提示词策略参考并改编自 OpenHOYI（GPL-2.0-only）。
- DATA-S 蓝牙协议实现参考公开开源社区资料，非温豆季官方或 OpenHOYI 官方出品。
