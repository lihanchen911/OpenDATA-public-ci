# OpenDATA — 温豆季 DATA-S 的 iOS 原生控制 + AI 客户端

参考 **OpenHOYI** 对 HOYI 咖啡机的控制与 AI 架构，为 **温豆季 DATA-S** 独立编写的原生 SwiftUI App（零第三方 SPM 依赖，iOS 16+）。

## 功能概览

- **机身直连控制**：CoreBluetooth BLE（服务 `00010203-...-1910`，Modbus 特征 `2b10`，FF55 控制特征 `2c10`），遥测与线圈状态轮询、冲泡/蒸汽锅炉开关与目标温度、原生曲线（压力优先/流量优先、浸泡等待、目标液重或泵水量）下发 + 逐块 FC03 回读 + 启动/停止、一键槽绑定。
- **手动与自由模式**：手动定压定时萃取、自由变压/变流（reg 15=4、1459 模式、1419 目标）、原生冲洗/清洁。
- **电子秤双路径**：
  - 机身 FF55 关联电子秤（BOOKOO / TFY_ / AiLink_ / ECLAIR / wiseda）：在机身连接并使用机身原生重量目标（同时 App 本地监控作为上限保护）。
  - iPhone 直连电子秤（泰摩黑镜 ESP `0xFFF0` / BOOKOO `0x0FFE`）：硬件去皮并验证零位、4Hz/10Hz 秤重读取、本地按目标液重 + 预滴流补偿精准停萃。
- **曲线库与编辑器**：5 条预置曲线、分段增删（1–12 段）、压力/流量优先切换、水温与目标设置、曲线 JSON 导入/分享、CSV 历史导出、绑定机身一键槽。
- **历史曲线复盘**：每次萃取记录目标与实测压力/流量/液重/水温曲线，支持评分、风味标签、补录液重、DeepSeek 单杯专业复盘。
- **DATA.AI（DeepSeek 工具调用）**：7 个只读/提案工具（读取机器状态、曲线库、历史与采样曲线、豆包/机器配置建议、提交曲线提案），绝不向模型暴露启停与加热工具。AI 提案进入原生待确认卡片，必须手动确认保存与下发；结果旁直接提供下一步按钮。
- **自动闭环调参（L1 / L2 / L3）**：
  - L1 方案建议：按豆子属性生成基线并给调整解释。
  - L2 半自动闭环（默认）：自动调参 → 下发与严格回读 → 自动去皮/稳定基准 → 全部门禁通过 → 人换粉后一键启动 → 秤重/时间/水量上限本地监控停萃 → 口味标签反馈生成下一杯。
  - L3 监督式自动连杯：授权 2–5 杯批次，杯间倒计时（可暂停/改立即开始/取消）结束且门禁全绿时自动启动；严格回读强制开启。
  - **大模型不进入杯内 0.25s 实时停萃回路**：萃取安全完全由本地确定性代码执行（缺水报警、残压、异常高压 >13bar 连续 4 次、泵水量安全上限、最长萃取时长、秤数据超时、断连提醒）。
- **局域网 Open MCP**：Streamable HTTP（`/mcp`）、Bearer Token（存钥匙串）、默认端口 `18765`，供 Claude / Cursor 等外部 AI 读取与提案，提案同样需在 App 原生确认。
- **内置演示模式（Mock）**：不依赖硬件即可体验全部页面、曲线编辑下发、电子秤去皮、AI 工具调用（配置 Key 后）和 L2/L3 自动闭环。

## 本地测试与构建

```bash
# 纯 Swift 核心协议/闭环单元测试（macOS / Linux Swift 工具链）
swift test

# 安装 XcodeGen 后生成 Xcode 工程
brew install xcodegen
xcodegen generate

# 无签名真机构建（IPA 未签名，需 AltStore / SideStore / 爱思助手 / Xcode 自签）
xcodebuild -project OpenDATA.xcodeproj -scheme OpenDATA \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

仓库内 `.github/workflows/build-ios.yml` 会在 GitHub Actions `macos-15` 上自动跑单元测试并打包 `OpenDATA-unsigned.ipa`。

## 真机安全提示

1. 使用真机控制前，请先在旁边观察。任何异常优先按 DATA-S **机身物理停止键**。
2. 首次连接建议先确认固件号与曲线格式（固件 18706 为压缩格式分界），并在机身水箱充足、锅炉升温稳定时测试下发与停止。
3. 大模型生成的曲线会经过本地硬边界清洗（水温 85–96°C、压力上限、液重 ≤120g 等），仍需通过“回读校验”门禁才允许进入自动闭环。

## 许可证

GPL-3.0-or-later。详见 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`。
