# ESC/P-R 历史样本

`escpr_reference.bin` 保留自修复前的编码器，仅用于确认回归测试能拒绝
历史错误数据流；其来源不能证明真实打印成功，不是官方驱动输出的黄金样本。
已确认的问题包括 JS/JH 长度与实际数据不符、缺少 endj 和结束时的模式切换。

正确命令以 Epson 驱动 `lib/epson-escpr-api.c` 的 `RemoteJS`、`RemoteJH`
和 `SendEndJob()` 为依据：
https://github.com/deepin-community/epson-inkjet-printer-escpr/blob/master/lib/epson-escpr-api.c

测试中的 `escpr_protocol_reader.dart` 按长度及模式逐条解析完整作业，
避免将“与错误样本一致”误当作协议正确或实机验证成功。
