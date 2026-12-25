# OpenDATA · 温豆季 DATA-S × OpenHOYI Studio（iOS）

基于 [boolean93/openhoyi](https://github.com/boolean93/openhoyi)（GPL-2.0-only）默认 **STUDIO**（xBloom/Braun 风格）界面移植并适配温豆季 DATA-S 的 iOS App（SwiftUI，未签名 IPA）。

## 当前版本 v0.3.3
- **v0.3.3 横屏布局与 HOYI 风主图重构（对应 IMG_2311 反馈）**：
  - 主图改为 DATA-S **3/4 侧视立体高清透明产品图**（黑机侧面 `DATA` 字、胡桃木手柄、压力表、曲线斜屏齐全，纯透明无白底/灰框，体块饱满像 HOYI 原版），`data_machine` 全局统一替换（含首页、引导页与连接面板）。
  - 首页 Hero 还原 OpenHOYI `MachineHomeView.createMachineHero` STUDIO 原版 VStack：左上 `DATA` 徽标 + 中间自适应大图（重量占比 1）+ 底部居中 `DATA.AI ↗` 胶囊 + 径向渐变光晕，右上角叠放「今日豆单」按钮，文字与机器图不再互相叠压。
  - 横屏首页按原版 `HomeFragment` + `HomeViewportBudget` 重排：
    - 预设 A–D **移到 Hero+锅炉整行下方通铺**（`quickRow` 在 `boilerRow` 外），不再塞在右栏导致左下大片黑空白。
    - 右栏改为「双锅炉并排 + 下方 `机器模式` 控制条」在可用高度内**垂直居中**（`Gravity.CENTER_VERTICAL` 语义），容器撑满视口高度（等价 `isFillViewport`），底部预设条靠底，放不下时仍可滚动。
    - `机器模式` 条绑定 DATA-S **真实自由变压 / 变流**（`变压/变流` STUDIO 胶囊分段选择 + `启动/停止` 胶囊按钮，复用 `startFreeVariable` / `stopBrewing`；绝不写 HOYI 拉杆机 `0x80/0x40` 硬件位）。
    - 横屏锅炉卡参数按原版 `StudioBoilerPanel` compactLandscape 对齐（点阵 pitch 3.9、边距 8/12、步进钮 38×40、圆角 14、深色模式步进钮无边框），目标温度完整不截断。
    - 预设卡还原原版 STUDIO 两行结构（上行 20pt 莫兰迪字母块 + 右侧「预设 X」小字，下行独立曲线名），单行通铺 4 张，名字完整显示不再省略号。
  - 左轨导航按 `TaskNavigationView` STUDIO compactStudioRail 重排：改为**横向胶囊**（18pt 图标 + 6pt 间距 + 14pt 文字，高 48pt，999 全圆角，选中白底深字），间距按 `phoneLandscapeRailNavGapDp` 公式分配（上限 8pt）；底部改为原版单张 `compactSummaryCard` 汇总卡（显示咖啡机状态与电子秤电量），**点卡片弹出「设备连接」面板**可直接连接/断开咖啡机、电子秤与设备设置。
- **BOOKOO 秤连接修复（v0.3.2 已真机验证连通）**：`CBUUID` 对象比较 + `canonicalBLEUUID` 规范化修复 16 位 UUID 短串匹配失败，全服务特征收齐统一匹配、`isNotifying` 就绪、初始化相对间隔 500/500/1000ms、`withResponse` 串行写入、18s 超时与配对/弱信号提示；电子秤页全 STUDIO 配色。

## 云端编译与下载
- 分支：`main`；GitHub Actions workflow：`Build unsigned IPA (Xcode 26 / macOS 15)`（`.github/workflows/build-ios.yml`）
- 产物：未签名 `OpenDATA-unsigned.ipa`（Bundle ID `io.opendata.mobile`，iOS 16.0+，arm64，`TARGETED_DEVICE_FAMILY=1,2` 原生支持 iPhone 与 iPad）
- 自签安装：Sideloadly / AltStore / SideStore / TrollStore。真机协议请先演示模式再小水量联调。

## 许可证与来源声明
- 本项目遵循 **GPL-2.0-only**（见 `LICENSE`）。
- UI 布局、Studio 组件、文案键、矢量图标路径与提示词策略参考并改编自 OpenHOYI（GPL-2.0-only）。
- DATA-S 蓝牙协议参考公开开源社区（GeeFlow、wendougee-data-ha、Crema 等）公开实现交叉核对，非温豆季官方或 OpenHOYI 官方出品。
