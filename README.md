# 三色打印（wifi_print）

连接 WiFi 打印机的 iOS / Android 跨平台打印工具。基于 Flutter 构建，底层使用开源的
[`printing`](https://pub.dev/packages/printing)（DavBfr/dart_pdf，Apache-2.0）：

- **iOS** → AirPrint（`UIPrintInteractionController`），支持直接打印到指定打印机
- **Android** → 系统 Print Framework（IPP / Mopria 打印服务）

面向家用 / 办公喷墨与激光网络打印机，不是热敏小票机方案。

## 功能

| 模块 | 说明 |
| --- | --- |
| 打印内容 | PDF 原样打印；图片自动排版为 PDF；纯文本自动分页排版；Word（.docx）与 Excel（.xlsx）转换为 PDF |
| 导入方式 | 文件选择器（PDF / 图片 / txt / md / csv / docx / xlsx / doc / xls / ppt / pptx，旧版 Office 自动离线转换为 PDF）、相册多选、拍照、微信 / QQ「分享」到本应用 |
| 打印机 | mDNS/Bonjour（`_ipp._tcp`、`_ipps._tcp`、`_printer._tcp`、`_pdl-datastream._tcp`）自动发现，可保存与设为默认 |
| 打印属性 | 纸张（A3/A4/A5/B5/Letter/Legal/4×6/5×7/自定义）、方向、边距、缩放、灰度、份数、双面、质量 |
| 预览 | 生成后的 PDF 逐页栅格化预览，可直接改设置或分享 PDF |
| Office | Word 保留标题层级、加粗斜体、列表与表格；Excel 逐工作表输出，含表头底色、按内容自适应列宽 |
| 网络 | 显示当前 SSID、IP、网关、子网掩码 |
| 偏好 | 打印参数、已保存打印机、默认打印机、直连打印机持久化 |

> 说明：纸张尺寸、方向、边距、缩放、灰度由本应用生成 PDF 时生效；
> 份数、双面、彩色等最终以系统打印对话框中的硬件设置为准（不同打印机能力不同）。

### Office 文件支持范围

- **旧版二进制格式**：`.doc` / `.xls` / `.ppt` / `.pptx` 在导入时由内置的
  LibreOfficeKit（MPL-2.0，纯本地运行、不上传文件）自动转换为 PDF，
  列表里直接显示生成的 PDF，点按即可预览与打印。
- **Office Open XML**：`.docx` / `.xlsx` 仍使用应用内解析器，保留标题层级、
  表格、Word 公式等已有能力。
- Word 转换会读取段落、`Title`/`Heading1-3` 等标题样式、加粗/斜体、
  编号与项目符号列表、表格（首行自动作为表头），图片与文本框暂不渲染。
- Excel 转换会读取所有含数据的工作表，逐表输出并标注工作表名；
  日期/时间单元格会按 `styles.xml` 中的格式识别并显示为 `YYYY-MM-DD`，
  公式取打开文件时保存的缓存结果。
- Excel 列数大于 6 时自动切换横向输出；列数越多字号越小（6–8pt）。
- 为控制文件体积与耗时，超过 **400 行** 或 **26 列** 的数据会被截断，
  表格下方会打印一行截断提示。

## 目录结构

```
lib/
├── main.dart                 # 入口，注入 Provider
├── app.dart                  # Material 3 主题
├── models/
│   ├── paper_size.dart       # 纸张尺寸 → PdfPageFormat
│   ├── print_settings.dart   # 打印参数（含 JSON 序列化）
│   ├── print_document.dart   # 待打印文件
│   ├── office_content.dart   # Word / Excel 中间结构
│   └── printer_device.dart   # mDNS 发现的打印机
├── services/
│   ├── print_service.dart    # 文档 → PDF → 系统打印栈（含 Office 渲染）
│   ├── office_parser.dart    # docx / xlsx 解析
│   ├── document_service.dart # 选择/导入/恢复文件
│   ├── printer_discovery_service.dart  # Bonsoir mDNS 发现
│   ├── network_service.dart  # Wi-Fi 信息
│   └── settings_store.dart   # SharedPreferences 持久化
├── state/app_state.dart      # 全局状态（ChangeNotifier）
├── screens/
│   ├── home_shell.dart       # 底部导航
│   ├── print_screen.dart     # 首页：选文件、选打印机、一键打印
│   ├── printers_screen.dart  # 扫描 / 保存 / 直连打印机
│   ├── documents_screen.dart # 文件列表与筛选
│   ├── print_preview_screen.dart # PDF 预览
│   └── settings_screen.dart  # 网络、参数、测试页
└── widgets/
    ├── common.dart           # 通用卡片/列表行/标签/空状态
    └── print_settings_panel.dart # 打印参数面板
```

## 界面设计约定

- 渐变页面底 + 柔和光斑（`AppBackdrop`），纯白卡片浮在上面。
- 品牌蓝 `#2F5BFF` 只用于主操作、选中态和状态点。
- 首页只有三层：当前文件（含总页数）→ 打印机 → 打印设置，打印/预览在底部固定操作栏。
- 打印范围支持 `1-5`、`1,3,7`、`3-`、奇数页 / 偶数页，预览只显示真正会打印的页。
- 打印机按设备名合并，一台机器只显示一条；点整行即选中。
- 面向普通用户，界面不放协议名、IP、端口等技术细节。
- 深色模式跟随系统，卡片层级用 `surfaceContainer*` 系列色而不是阴影。
- 修改界面后运行 `flutter test test/golden/screens_golden_test.dart --update-goldens`，
  并逐张查看 `test/golden/goldens/` 下的截图确认排版。

## 开发运行

```bash
flutter pub get
flutter run          # 需要已连接的 iOS / Android 设备或模拟器
flutter test         # 单元测试（PDF 生成、Office 解析、序列化）
flutter test test/golden/screens_golden_test.dart --update-goldens  # 更新界面截图
flutter analyze
```

### iOS

- 最低部署版本 iOS 15.0，使用 Swift Package Manager 管理插件。
- `Info.plist` 已声明局域网与相册/相机用途说明，以及 Bonjour 服务类型：
  `_ipp._tcp`、`_ipps._tcp`、`_printer._tcp`、`_pdl-datastream._tcp`。
- 首次扫描时系统会弹出「本地网络」权限，必须允许，否则 mDNS 无法工作。
- 需要在 Xcode 中配置签名 Team 后才能上真机。

### Android

- `AndroidManifest.xml` 已添加 `INTERNET`、`ACCESS_NETWORK_STATE`、
  `ACCESS_WIFI_STATE`、`CHANGE_WIFI_MULTICAST_STATE` 权限。
- Android 端必须依赖系统打印服务（如 Mopria Print Service 或厂商插件），
  打印时会打开系统打印对话框，`directPrint` 不可用。
- 读取 SSID 在 Android 10+ 需要定位权限，已声明 `ACCESS_FINE_LOCATION`（maxSdk 32）。

#### 旧版 Office 转换运行库

`.doc` / `.xls` / `.ppt` / `.pptx` 的离线转换依赖 LibreOfficeKit 运行库。
核心 `liblo-native-code.so` 约 187MB，超过 GitHub 单文件 100MB 限制，因此
以下运行库未纳入版本库，克隆后需自行放置：

```text
android/app/src/main/jniLibs/arm64-v8a/*.so
android/app/src/main/assets/program/
android/app/src/main/assets/share/
android/app/src/main/assets/unpack/
```

JNI 绑定源码（`android/app/src/main/java/org/libreoffice/kit/`）和
`OfficeConverter.kt` 已入库。缺少运行库时应用仍可正常构建，仅旧版 Office
转换会给出「转换失败」提示，`.docx` / `.xlsx` 不受影响。

## RAW 直连打印（ESC/P-R）

部分入门级 Epson 喷墨机（如 L3150 / L3110 等 EcoTank 系列）固件里没有
IPP / AirPrint 模块：631 端口直接拒绝连接，只开放 9100 原始数据流，
因此无法通过 Android Print Framework 或 iOS AirPrint 打印。

`lib/services/epson_raw_printer.dart` 实现了 Epson 的 ESC/P-R 光栅协议，
直接连 9100 端口发送位图，绕开系统打印框架。协议依据 Epson 官方
Linux 驱动 `epson-inkjet-printer-escpr` 的命令定义和作业流程。
当前修复已通过协议、本地 TCP 测试和一次真机发送测试；设备计数增加一页，
纸面内容仍待现场目视确认，不能仅凭页数认定打印内容正确。

工作方式：

1. 文档先渲染成 PDF（沿用现有的 `PrintService.buildPdf`）。
2. 用 `Printing.raster` 逐页光栅化成 360 dpi 位图（原生渲染，中文不缺字）。
3. 按 ESC/P-R 组装命令流并逐页写入 9100 端口。

选中的 Epson RAW 打印机走这条链路，不需要系统打印服务插件。
没有明确选择时可自动使用发现的 Epson RAW 设备；已选择其他默认设备
或系统打印机时不会被附近的 RAW 打印机替换。RAW 只是传输方式，
不能据此认定 HP、Brother 等设备支持 Epson ESC/P-R。

部分 Epson（包括已验证的 L3150）在 Bonjour 中只公布 LPD 515 服务，
但其 RAW 打印端口是同一主机的 9100。选择这类已识别的 Epson 时，应用
会将打印路由到 RAW 9100，而不是将 PDF 送进 Android 系统打印选择器。

几个踩过的坑（改代码前请先看）：

- `setq` 的 `colorPlane` 必须是 `0`（24 位全彩）。填 `1` 会切到 256 色
  索引模式，整页数据无法解析，打印机会静默丢弃作业只吐白纸。
- `setq` 的 `colorMode` 在 Epson 驱动中彩色为 `0`、单色为 `1`。
  写反会使彩色作业中的红色内容在纸面消失。
- 命令字节和 4 字符命令名是两套值，不能互相推导：
  开始页 `ESC 'p' "sttp"`、结束页 `ESC 'p' "endp"`、结束作业 `ESC 'j' "endj"`。
- 光栅是 RGB 三字节一像素，行内用 Epson 变体 RLE 压缩。
- REMOTE1 的长度必须与 payload 完全一致：`JS` 为 4 字节，`JH` 为
  14 字节（6 个零加 `ESCPRLib`），多发零会使后续命令解析错位。
- 发完数据必须发送 `endj`，再复位并重新进入 REMOTE1 发送 `JE`。
  `LD` 是恢复 NVR 默认参数，不是送纸；单面作业按官方流程不发送。
- 多页作业的 `endp` 只有最后一页为 `0`，其他页必须提示还有后续页面。

`test/epson_raw_printer_test.dart` 按长度及模式逐条解析完整作业，
并独立校验驱动定义的参数。旧 `test/fixtures/escpr_reference.bin`
包含协议错误，仅保留为应被拒绝的历史样本，不再作为成功打印依据。
`test/epson_raw_transport_test.dart` 验证实际 TCP 发送的单页、多页、
多份作业及透明像素合成。单面作业尾遵循官方 `SendEndJob()`：

```
endp → endj → ESC @ → REMOTE1 → JE → ESC 00 00 00
```

**实机验证状态**：历史记录中 EPSON L3150（固件 01.37.VD15K4）
曾出现空白页，本次反馈为发送后空转、不出纸。此次修复了可由源码
和测试确认的 JS/JH 错位及作业结束错误。2026-12-07 已向同固件的
`192.168.1.7:9100` 真机发送一张测试页：SNMP 状态从 idle → printing → idle，
`prtMarkerLifeCount` 从 3051 增至 3052，错误位为 `00`。
这证明设备报告处理了一页，不代表目视确认出纸或纸面有内容。
RAW 的“数据已发送”只代表 socket 发送完成，不代表设备确认打印成功。
请先打印单页测试页，再验证两页文档和两份打印；若仍不出纸，
记录型号、固件、指示灯状态及应用外部目录中的 `escpr_dump.bin` 继续排查。

## 测试

```bash
flutter test                                   # 全部测试
flutter test test/office_render_sample_test.dart  # 生成 Word / Excel 样例 PDF
```

真机测试默认跳过，防止普通测试意外打印；需明确启用（会消耗一张纸，需安装 `pdftoppm`）：

```bash
EPSON_TEST_HOST=192.168.1.7 EPSON_PRINT_ONE_PAGE=YES \
  flutter test test/epson_raw_hardware_test.dart --reporter expanded
```

此测试使用生产 PDF 生成、ESC/P-R 编码和 TCP 发送代码，仅将无原生插件的
测试进程中的 PDF 光栅化替换为 Poppler；不覆盖 Android 原生光栅化和手机 UI。
生成的 PDF 和位图位于 `build/hardware_print/`。

样例 PDF 输出到 `build/office_samples/`，可用 `pdftoppm` 转成图片人工检查排版。

## 中文字体

PDF 生成默认嵌入 `assets/fonts/NotoSansSC-Regular.ttf`（Noto Sans SC，SIL OFL 1.1），
确保中文正常输出；若资源缺失会回退到在线 Google Fonts，再回退到 PDF 默认字体。

## 常见问题

- **扫描不到打印机**：确认手机与打印机处于同一 Wi-Fi；部分路由器开启 AP 隔离或
  屏蔽组播会导致 mDNS 失败，可关闭后重试。
- **Android 没有打印选项**：安装 Mopria Print Service 或打印机厂商的打印插件。
  若是 Epson EcoTank 这类没有 IPP 的机型，应用会自动改用 RAW 直连，
  无需安装插件（见上文「RAW 直连打印」）。
- **iOS 直连打印失败**：直连依赖打印机暴露的 IPP 地址，部分设备路径不是
  `/ipp/print`，此时请改用「打印」按钮走 AirPrint 对话框。
- **Word/Excel 打印效果与原文不同**：本应用走轻量自研解析，仅覆盖常见排版
  （段落、标题、加粗、列表、表格）。复杂版式（分栏、文本框、图表、图片、
  合并单元格）不会完整还原，对版式要求高时请先导出 PDF 再打印。
- **Excel 数字格式与 Excel 中不同**：除日期/时间外，单元格按原始值输出，
  未套用货币、百分比、千分位等显示格式；需要保留完整格式请另存为 PDF。
- **Excel 出现 `####`**：表示列宽不足以显示内容，打印时会按内容自适应列宽，
  正常不会出现；若仍出现请检查单元格内是否含异常字符。

## 许可

应用代码可自由修改使用。第三方依赖许可见各自 pub 包；内置字体为 SIL OFL 1.1。
