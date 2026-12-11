import 'package:pdf/pdf.dart';

import 'page_range.dart';
import 'paper_size.dart';

export 'paper_size.dart';

enum PageOrientation { portrait, landscape }

enum ColorMode { color, grayscale }

enum DuplexMode { simplex, longEdge, shortEdge, manual }

enum ScaleMode { fit, fill, actual }

enum PrintQuality { draft, normal, high }

/// 应用内的打印参数。
///
/// 纸张、方向、边距、缩放会直接影响生成的 PDF；
/// 份数、双面、彩色等最终由系统打印对话框确认。
class PrintSettings {
  PrintSettings({
    this.paperSize = PaperSize.a4,
    this.customWidthMm = 210,
    this.customHeightMm = 297,
    this.orientation = PageOrientation.portrait,
    this.marginTopMm = 10,
    this.marginRightMm = 10,
    this.marginBottomMm = 10,
    this.marginLeftMm = 10,
    this.scaleMode = ScaleMode.fit,
    this.copies = 1,
    this.colorMode = ColorMode.color,
    this.duplex = DuplexMode.simplex,
    this.quality = PrintQuality.normal,
    this.pageRange = '',
  });

  PaperSize paperSize;
  double customWidthMm;
  double customHeightMm;
  PageOrientation orientation;
  double marginTopMm;
  double marginRightMm;
  double marginBottomMm;
  double marginLeftMm;
  ScaleMode scaleMode;
  int copies;
  ColorMode colorMode;
  DuplexMode duplex;
  PrintQuality quality;

  /// 打印范围输入，例如 `1-5`、`1,3,7`、`奇数页`；空表示全部页面。
  String pageRange;

  bool get isLandscape => orientation == PageOrientation.landscape;

  bool get hasPageRange => pageRange.trim().isNotEmpty;

  String get pageRangeLabel {
    if (!hasPageRange) return '全部页面';
    return PageRange.parse(pageRange).label;
  }

  PdfPageFormat get pageFormat => paperSize.format(
        landscape: isLandscape,
        customWidthMm: customWidthMm,
        customHeightMm: customHeightMm,
      );

  String get paperLabel {
    if (paperSize.isCustom) {
      return '${customWidthMm.toStringAsFixed(0)}×'
          '${customHeightMm.toStringAsFixed(0)} mm';
    }
    return paperSize.label;
  }

  String get orientationLabel => isLandscape ? '横向' : '纵向';

  String get colorLabel => colorMode == ColorMode.color ? '彩色' : '灰度';

  String get duplexLabel => switch (duplex) {
        DuplexMode.simplex => '单面',
        DuplexMode.longEdge => '双面（长边）',
        DuplexMode.shortEdge => '双面（短边）',
        DuplexMode.manual => '手动双面',
      };

  /// 是否需要在打印第一面后提示用户翻纸、再打第二面。
  ///
  /// 打印机的自动双面由系统对话框处理，这里只在「手动双面」模式下
  /// 由应用分两步引导打印。
  bool get isManualDuplex => duplex == DuplexMode.manual;

  /// 手动双面某一步该打印的 1 基页码。
  ///
  /// [step] 为 0 表示第一面（奇数页），1 表示第二面（偶数页）。
  /// 返回空列表表示该面没有可打印的页面。
  List<int> manualDuplexPages(int totalPages, int step) {
    if (totalPages < 1) return const [];
    final pages = <int>[];
    final start = step == 1 ? 2 : 1;
    for (var page = start; page <= totalPages; page += 2) {
      pages.add(page);
    }
    return pages;
  }

  String get scaleLabel => switch (scaleMode) {
        ScaleMode.fit => '适应页面',
        ScaleMode.fill => '填满页面',
        ScaleMode.actual => '原始尺寸',
      };

  String get qualityLabel => switch (quality) {
        PrintQuality.draft => '草稿',
        PrintQuality.normal => '标准',
        PrintQuality.high => '高质量',
      };

  PrintSettings copyWith({
    PaperSize? paperSize,
    double? customWidthMm,
    double? customHeightMm,
    PageOrientation? orientation,
    double? marginTopMm,
    double? marginRightMm,
    double? marginBottomMm,
    double? marginLeftMm,
    ScaleMode? scaleMode,
    int? copies,
    ColorMode? colorMode,
    DuplexMode? duplex,
    PrintQuality? quality,
    String? pageRange,
  }) {
    return PrintSettings(
      paperSize: paperSize ?? this.paperSize,
      customWidthMm: customWidthMm ?? this.customWidthMm,
      customHeightMm: customHeightMm ?? this.customHeightMm,
      orientation: orientation ?? this.orientation,
      marginTopMm: marginTopMm ?? this.marginTopMm,
      marginRightMm: marginRightMm ?? this.marginRightMm,
      marginBottomMm: marginBottomMm ?? this.marginBottomMm,
      marginLeftMm: marginLeftMm ?? this.marginLeftMm,
      scaleMode: scaleMode ?? this.scaleMode,
      copies: copies ?? this.copies,
      colorMode: colorMode ?? this.colorMode,
      duplex: duplex ?? this.duplex,
      quality: quality ?? this.quality,
      pageRange: pageRange ?? this.pageRange,
    );
  }

  Map<String, dynamic> toJson() => {
        'paperSize': paperSize.name,
        'customWidthMm': customWidthMm,
        'customHeightMm': customHeightMm,
        'orientation': orientation.name,
        'marginTopMm': marginTopMm,
        'marginRightMm': marginRightMm,
        'marginBottomMm': marginBottomMm,
        'marginLeftMm': marginLeftMm,
        'scaleMode': scaleMode.name,
        'copies': copies,
        'colorMode': colorMode.name,
        'duplex': duplex.name,
        'quality': quality.name,
        'pageRange': pageRange,
      };

  factory PrintSettings.fromJson(Map<String, dynamic> json) {
    T enumValue<T extends Enum>(List<T> values, Object? name, T fallback) {
      if (name is! String) return fallback;
      for (final value in values) {
        if (value.name == name) return value;
      }
      return fallback;
    }

    return PrintSettings(
      paperSize: enumValue(PaperSize.values, json['paperSize'], PaperSize.a4),
      customWidthMm: (json['customWidthMm'] as num?)?.toDouble() ?? 210,
      customHeightMm: (json['customHeightMm'] as num?)?.toDouble() ?? 297,
      orientation: enumValue(
        PageOrientation.values,
        json['orientation'],
        PageOrientation.portrait,
      ),
      marginTopMm: (json['marginTopMm'] as num?)?.toDouble() ?? 10,
      marginRightMm: (json['marginRightMm'] as num?)?.toDouble() ?? 10,
      marginBottomMm: (json['marginBottomMm'] as num?)?.toDouble() ?? 10,
      marginLeftMm: (json['marginLeftMm'] as num?)?.toDouble() ?? 10,
      scaleMode: enumValue(ScaleMode.values, json['scaleMode'], ScaleMode.fit),
      copies: (json['copies'] as num?)?.toInt() ?? 1,
      colorMode:
          enumValue(ColorMode.values, json['colorMode'], ColorMode.color),
      duplex: enumValue(DuplexMode.values, json['duplex'], DuplexMode.simplex),
      quality:
          enumValue(PrintQuality.values, json['quality'], PrintQuality.normal),
      pageRange: json['pageRange'] as String? ?? '',
    );
  }
}
