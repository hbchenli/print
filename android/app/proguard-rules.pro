# Flutter 引擎与插件由 Flutter Gradle 插件自行处理，这里只做基础保留规则。
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# LibreOfficeKit JNI 绑定不能被混淆（方法名要与 native 符号一致）。
-keep class org.libreoffice.** { *; }
-keep class com.sun.star.** { *; }
-keep class com.printgo.wifi_print.OfficeConverter { *; }
-dontwarn org.libreoffice.**
-dontwarn com.sun.star.**

# 忽略 R8 缺少的可选依赖警告（Flutter 常见）。
-dontwarn io.flutter.embedding.**
-dontwarn org.jetbrains.annotations.**
