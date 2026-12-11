import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/page_range.dart';
import '../models/print_settings.dart';
import '../state/app_state.dart';

enum _MarginPreset {
  none('无边距', 0),
  normal('标准', 10),
  wide('宽边距', 20);

  const _MarginPreset(this.label, this.mm);

  final String label;
  final double mm;
}

/// 可复用的打印参数编辑面板。
///
/// 纸张、方向、边距、缩放会直接参与 PDF 生成；
/// 份数、颜色、双面、质量会作为提示传给系统打印对话框。
class PrintSettingsPanel extends StatelessWidget {
  const PrintSettingsPanel({
    super.key,
    this.totalPages,
    this.showPageRange = true,
    this.settings,
    this.onChanged,
  });

  /// 当前文件的总页数，用于校验页码；未知时传 null。
  final int? totalPages;

  /// 「打印范围」跟具体文件有关，设置页的默认值里不出现。
  final bool showPageRange;

  /// 外部注入的设置与回调。传了就走局部编辑（例如预览页的本次打印设置），
  /// 不传则读写全局 AppState（首页 / 设置页的默认打印设置）。
  final PrintSettings? settings;
  final ValueChanged<PrintSettings>? onChanged;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final effective = settings ?? state.settings;
    void update(PrintSettings value) {
      final handler = onChanged;
      if (handler != null) {
        handler(value);
      } else {
        state.updateSettings(value);
      }
    }

    final preset = _matchPreset(effective);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldGroup(
          label: '纸张',
          child: Column(
            children: [
              _DropdownField<PaperSize>(
                value: effective.paperSize,
                items: [
                  for (final paper in PaperSize.values)
                    DropdownMenuItem(
                      value: paper,
                      child: Text(
                        paper.isCustom
                            ? '自定义尺寸'
                            : '${paper.label}  '
                                  '${paper.widthMm.toStringAsFixed(0)}×'
                                  '${paper.heightMm.toStringAsFixed(0)} mm',
                      ),
                    ),
                ],
                onChanged: (paper) {
                  if (paper == null) return;
                  update(effective.copyWith(paperSize: paper));
                },
              ),
              if (effective.paperSize.isCustom) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _NumberField(
                        key: const ValueKey('custom-width'),
                        label: '宽度 (mm)',
                        value: effective.customWidthMm,
                        onChanged: (value) =>
                            update(effective.copyWith(customWidthMm: value)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _NumberField(
                        key: const ValueKey('custom-height'),
                        label: '高度 (mm)',
                        value: effective.customHeightMm,
                        onChanged: (value) =>
                            update(effective.copyWith(customHeightMm: value)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _FieldGroup(
          label: '方向',
          child: _Segmented<PageOrientation>(
            value: effective.orientation,
            segments: const [
              ButtonSegment(value: PageOrientation.portrait, label: Text('纵向')),
              ButtonSegment(
                value: PageOrientation.landscape,
                label: Text('横向'),
              ),
            ],
            onChanged: (value) => update(effective.copyWith(orientation: value)),
          ),
        ),
        _FieldGroup(
          label: '边距',
          child: _Segmented<_MarginPreset>(
            value: preset,
            segments: [
              for (final item in _MarginPreset.values)
                ButtonSegment(value: item, label: Text(item.label)),
            ],
            onChanged: (value) {
              final mm = value.mm;
              update(
                effective.copyWith(
                  marginTopMm: mm,
                  marginRightMm: mm,
                  marginBottomMm: mm,
                  marginLeftMm: mm,
                ),
              );
            },
          ),
        ),
        _FieldGroup(
          label: '缩放',
          child: _Segmented<ScaleMode>(
            value: effective.scaleMode,
            segments: const [
              ButtonSegment(value: ScaleMode.fit, label: Text('适应')),
              ButtonSegment(value: ScaleMode.fill, label: Text('填满')),
              ButtonSegment(value: ScaleMode.actual, label: Text('原始')),
            ],
            onChanged: (value) => update(effective.copyWith(scaleMode: value)),
          ),
        ),
        _FieldGroup(
          label: '颜色',
          child: _Segmented<ColorMode>(
            value: effective.colorMode,
            segments: const [
              ButtonSegment(value: ColorMode.color, label: Text('彩色')),
              ButtonSegment(value: ColorMode.grayscale, label: Text('灰度')),
            ],
            onChanged: (value) => update(effective.copyWith(colorMode: value)),
          ),
        ),
        if (showPageRange)
          _FieldGroup(
            label: '打印范围',
            help:
                '可以这样填（不分大小写，中英文标点都行）：\n'
                '· 3　只打第 3 页\n'
                '· 1-5　第 1 到第 5 页\n'
                '· 3-　第 3 页到最后一页\n'
                '· -4　第 1 到第 4 页\n'
                '· 1,3,7　几个单页一起打\n'
                '· 奇数页 / 偶数页　按单双页打',
            child: _PageRangeField(
              value: effective.pageRange,
              totalPages: totalPages,
              onChanged: (value) => update(effective.copyWith(pageRange: value)),
            ),
          ),
        _FieldGroup(
          label: '份数',
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StepButton(
                    icon: Icons.remove_rounded,
                    onPressed: effective.copies > 1
                        ? () => update(
                            effective.copyWith(copies: effective.copies - 1),
                          )
                        : null,
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${effective.copies}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  _StepButton(
                    icon: Icons.add_rounded,
                    onPressed: effective.copies < 99
                        ? () => update(
                            effective.copyWith(copies: effective.copies + 1),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
        _FieldGroup(
          label: '双面',
          child: _DropdownField<DuplexMode>(
            value: effective.duplex,
            items: const [
              DropdownMenuItem(value: DuplexMode.simplex, child: Text('单面')),
              DropdownMenuItem(
                value: DuplexMode.manual,
                child: Text('手动双面（翻纸再打）'),
              ),
              DropdownMenuItem(
                value: DuplexMode.longEdge,
                child: Text('双面 · 长边翻页（打印机自动）'),
              ),
              DropdownMenuItem(
                value: DuplexMode.shortEdge,
                child: Text('双面 · 短边翻页（打印机自动）'),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              update(effective.copyWith(duplex: value));
            },
          ),
        ),
        _FieldGroup(
          label: '质量',
          last: true,
          child: _Segmented<PrintQuality>(
            value: effective.quality,
            segments: const [
              ButtonSegment(value: PrintQuality.draft, label: Text('草稿')),
              ButtonSegment(value: PrintQuality.normal, label: Text('标准')),
              ButtonSegment(value: PrintQuality.high, label: Text('高质量')),
            ],
            onChanged: (value) => update(effective.copyWith(quality: value)),
          ),
        ),
      ],
    );
  }

  _MarginPreset _matchPreset(PrintSettings settings) {
    final margins = {
      settings.marginTopMm,
      settings.marginRightMm,
      settings.marginBottomMm,
      settings.marginLeftMm,
    };
    if (margins.length != 1) return _MarginPreset.normal;
    final value = margins.first;
    if (value <= 0) return _MarginPreset.none;
    if (value >= 20) return _MarginPreset.wide;
    return _MarginPreset.normal;
  }
}

/// 打印范围：默认全部页面；选「指定页码」后可以写 `1-5`、`1,3,7`、
/// `3-`（到最后一页）或直接点「奇数页 / 偶数页」。
class _PageRangeField extends StatefulWidget {
  const _PageRangeField({
    required this.value,
    required this.totalPages,
    required this.onChanged,
  });

  final String value;
  final int? totalPages;
  final ValueChanged<String> onChanged;

  @override
  State<_PageRangeField> createState() => _PageRangeFieldState();
}

class _PageRangeFieldState extends State<_PageRangeField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
  final FocusNode _focus = FocusNode();

  /// 是否处于「指定页码」模式。不能只看 value 是否为空：
  /// 用户把输入框删空时，value 会变空，但此时仍应停留在指定页码界面，
  /// 否则输入框会突然消失、跳回「全部页面」，没法继续输入。
  late bool _custom = widget.value.trim().isNotEmpty;

  @override
  void didUpdateWidget(covariant _PageRangeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部改了值（例如恢复默认、点奇偶页）时同步输入框，但不打断输入。
    if (widget.value != oldWidget.value &&
        !_focus.hasFocus &&
        _controller.text != widget.value) {
      _controller.text = widget.value;
      // 外部主动设成空（恢复默认）时才回到「全部页面」。
      if (widget.value.trim().isEmpty) _custom = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final range = PageRange.parse(widget.value, total: widget.totalPages);
    final pages = range.pages;
    final error = range.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Segmented<bool>(
          value: _custom,
          segments: const [
            ButtonSegment(value: false, label: Text('全部页面')),
            ButtonSegment(value: true, label: Text('指定页码')),
          ],
          onChanged: (custom) {
            setState(() => _custom = custom);
            if (!custom) {
              _controller.text = '';
              widget.onChanged('');
              return;
            }
            if (_controller.text.trim().isNotEmpty) return;
            // 预先填好完整范围，用户改数字就行，不用记格式。
            final total = widget.totalPages;
            final preset = total == null || total <= 1 ? '1' : '1-$total';
            _controller.text = preset;
            widget.onChanged(preset);
          },
        ),
        if (_custom) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _controller,
            focusNode: _focus,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            style: theme.textTheme.bodyLarge,
            decoration: InputDecoration(
              hintText: '例如 1-5、1,3,7 或 奇数页',
              errorText: error,
              helperText: widget.totalPages == null
                  ? '3- 表示第 3 页到最后一页'
                  : '这份文件共 ${widget.totalPages} 页',
              isDense: true,
              filled: true,
              fillColor: theme.colorScheme.surfaceContainer,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 1.5,
                ),
              ),
            ),
            onChanged: widget.onChanged,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _QuickChip(
                label: '奇数页',
                active: widget.value.trim() == '奇数页',
                onTap: () {
                  _controller.text = '奇数页';
                  widget.onChanged('奇数页');
                },
              ),
              _QuickChip(
                label: '偶数页',
                active: widget.value.trim() == '偶数页',
                onTap: () {
                  _controller.text = '偶数页';
                  widget.onChanged('偶数页');
                },
              ),
              if (pages != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '将打印 ${pages.length} 页',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 小的快捷选项胶囊。
class _QuickChip extends StatelessWidget {
  const _QuickChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? theme.colorScheme.primary
                : theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (active) ...[
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: theme.colorScheme.onPrimary,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: active
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldGroup extends StatelessWidget {
  const _FieldGroup({
    required this.label,
    required this.child,
    this.last = false,
    this.help,
  });

  final String label;
  final Widget child;
  final bool last;

  /// 点一下标签旁的「?」弹出的说明气泡。
  final String? help;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: last ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(label, style: labelStyle),
              if (help != null) ...[
                const SizedBox(width: 4),
                _HelpBubble(message: help!),
              ],
            ],
          ),
          const SizedBox(height: 7),
          child,
        ],
      ),
    );
  }
}

/// 标签旁的小问号：点一下弹出气泡说明，不占版面。
class _HelpBubble extends StatelessWidget {
  const _HelpBubble({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 8),
      preferBelow: true,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.inverseSurface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      textStyle: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onInverseSurface,
        height: 1.6,
      ),
      // 不能套 InkWell：它会吃掉点按，气泡就弹不出来了。
      child: Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: theme.colorScheme.outline, width: 1.2),
        ),
        child: Text(
          '?',
          style: TextStyle(
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// 单选分段控件：统一交互和默认样式。
class _Segmented<T extends Object> extends StatelessWidget {
  const _Segmented({
    required this.value,
    required this.segments,
    required this.onChanged,
  });

  final T value;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: true,
        selectedIcon: const Icon(Icons.check_rounded, size: 18),
        segments: segments,
        selected: {value},
        onSelectionChanged: (selection) => onChanged(selection.first),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onPressed,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(
          icon,
          size: 20,
          color: onPressed == null
              ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.35)
              : theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _DropdownField<T> extends StatelessWidget {
  const _DropdownField({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          isDense: true,
          borderRadius: BorderRadius.circular(16),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value.toStringAsFixed(0),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: widget.label),
      onChanged: (raw) {
        final parsed = double.tryParse(raw);
        if (parsed != null && parsed >= 10 && parsed <= 1000) {
          widget.onChanged(parsed);
        }
      },
    );
  }
}

/// 弹出打印设置面板。
///
/// 传 [initialSettings] + [onApply] 时为「本次打印」的局部编辑：面板内改动
/// 不写全局设置，只有点「应用」才回调 [onApply]；不传时首页 / 设置页直接
/// 读写全局默认设置。
Future<void> showPrintSettingsSheet(
  BuildContext context, {
  int? totalPages,
  PrintSettings? initialSettings,
  ValueChanged<PrintSettings>? onApply,
}) {
  final local = initialSettings != null && onApply != null;
  final draft = ValueNotifier<PrintSettings>(initialSettings ?? PrintSettings());

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        builder: (context, controller) {
          return ValueListenableBuilder<PrintSettings>(
            valueListenable: draft,
            builder: (context, current, _) {
              return Column(
                children: [
                  Expanded(
                    child: ListView(
                      controller: controller,
                      padding: EdgeInsets.fromLTRB(
                        20,
                        0,
                        20,
                        20 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      children: [
                        Text(
                          local ? '本次打印设置' : '打印设置',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 20),
                        PrintSettingsPanel(
                          totalPages: totalPages,
                          settings: local ? current : null,
                          onChanged: local ? (v) => draft.value = v : null,
                        ),
                        if (local) ...[
                          const SizedBox(height: 8),
                          Text(
                            '这里的修改只对本次打印生效，不会改变默认设置。',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (local)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: FilledButton.icon(
                          onPressed: () {
                            onApply(draft.value);
                            Navigator.pop(context);
                          },
                          icon: const Icon(Icons.check_rounded, size: 20),
                          label: const Text('应用到本次打印'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      );
    },
  );
}
