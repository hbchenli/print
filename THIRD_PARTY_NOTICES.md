# 第三方组件声明

## LibreOfficeKit（MPL-2.0）

本应用内置 LibreOfficeKit 用于 Office 文档（`.doc` / `.xls` / `.ppt` / `.pptx`）的离线转换。

- 许可：Mozilla Public License 2.0，完整文本见 [THIRD_PARTY_LICENSE_MPL-2.0.txt](THIRD_PARTY_LICENSE_MPL-2.0.txt)
- 源码：<https://git.libreoffice.org/core>
- 原生库：`android/app/src/main/jniLibs/arm64-v8a/`
- 运行资源：`android/app/src/main/assets/{program,share,unpack}/`
- JNI 绑定源码：`android/app/src/main/java/org/libreoffice/kit/`

上述 MPL 覆盖的源码与二进制均随本项目的源码一并分发。
