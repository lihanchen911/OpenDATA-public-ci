# Third-Party Notices

OpenDATA 采用 **GPL-3.0-or-later** 许可证开源。Swift 源码均为针对温豆季 DATA-S 与电子秤协议事实的独立重写，但协议研究与部分位编码细节参考了下列开源项目与公开规范，在此致谢：

1. **GeeFlow**（GPL-3.0）— `https://github.com/drobekk/GeeFlow`
   - DATA-S Modbus / FF55 寄存器与线圈行为、原生曲线编码格式、跨 18706 固件分界、FF55 附件（电子秤与单剂量磨豆机）状态/指令语义。因参考其 GPLv3 协议实现，本项目整体采用 GPL-3.0 兼容发布。
2. **OpenHOYI**（GPL-2.0）— `https://github.com/boolean93/openhoyi`
   - 产品形态参考（大数字+多曲线萃取首页、曲线库/阶段编辑、HOYI.AI 工具对话、局域网 Open MCP、AI 提案原生确认的安全模型）以及黑镜 ESP 协议测试向量核对。未复制 OpenHOYI 源码（其许可证为 GPLv2，与 GPLv3 不直接兼容）。
3. **LitaLite** — `https://github.com/dallonby/LitaLite`
   - DATA-S 时间寄存器（0.1s 单位）与变流行为实机资料。
4. **Crema**（无公开 LICENSE，仅阅读行为说明，未复制代码）— `https://github.com/dallonby/Crema`
5. **wendougee-data-ha**（MIT）— `https://github.com/bdini13/wendougee-data-ha`
6. **TIMEMORE 官方开放电子秤协议** — `https://github.com/TIMEMORE-COFFEE/open-scale-protocol`
7. **温豆季官方开放电子秤协议仓** — `https://github.com/Wendougee/wendougee-sdk`

OpenDATA 与温豆季（Wendougee）、OpenHOYI、TIMEMORE、BOOKOO 均无官方隶属关系。品牌名称仅用于说明设备兼容性。
