import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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
  const PrintSettingsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final settings = state.settings;
    void update(PrintSettings value) => state.updateSettings(value);

    final preset = _matchPreset(settings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldGroup(
          label: '纸张',
          child: Column(
            children: [
              _DropdownField<PaperSize>(
                value: settings.paperSize,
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
                  update(settings.copyWith(paperSize: paper));
                },
              ),
              if (settings.paperSize.isCustom) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _NumberField(
                        key: const ValueKey('custom-width'),
                        label: '宽度 (mm)',
                        value: settings.customWidthMm,
                        onChanged: (value) => update(
                          settings.copyWith(customWidthMm: value),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _NumberField(
                        key: const ValueKey('custom-height'),
                        label: '高度 (mm)',
                        value: settings.customHeightMm,
                        onChanged: (value) => update(
                          settings.copyWith(customHeightMm: value),
                        ),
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
            value: settings.orientation,
            segments: const [
              ButtonSegment(
                value: PageOrientation.portrait,
                label: Text('纵向'),
              ),
              ButtonSegment(
                value: PageOrientation.landscape,
                label: Text('横向'),
              ),
            ],
            onChanged: (value) =>
                update(settings.copyWith(orientation: value)),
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
                settings.copyWith(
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
            value: settings.scaleMode,
            segments: const [
              ButtonSegment(value: ScaleMode.fit, label: Text('适应')),
              ButtonSegment(value: ScaleMode.fill, label: Text('填满')),
              ButtonSegment(value: ScaleMode.actual, label: Text('原始')),
            ],
            onChanged: (value) => update(settings.copyWith(scaleMode: value)),
          ),
        ),
        _FieldGroup(
          label: '颜色',
          child: _Segmented<ColorMode>(
            value: settings.colorMode,
            segments: const [
              ButtonSegment(
                value: ColorMode.color,
                label: Text('彩色'),
              ),
              ButtonSegment(
                value: ColorMode.grayscale,
                label: Text('灰度'),
              ),
            ],
            onChanged: (value) => update(settings.copyWith(colorMode: value)),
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
                    onPressed: settings.copies > 1
                        ? () => update(
                            settings.copyWith(copies: settings.copies - 1),
                          )
                        : null,
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${settings.copies}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  _StepButton(
                    icon: Icons.add_rounded,
                    onPressed: settings.copies < 99
                        ? () => update(
                            settings.copyWith(copies: settings.copies + 1),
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
            value: settings.duplex,
            items: const [
              DropdownMenuItem(value: DuplexMode.simplex, child: Text('单面')),
              DropdownMenuItem(
                value: DuplexMode.longEdge,
                child: Text('双面 · 长边翻页'),
              ),
              DropdownMenuItem(
                value: DuplexMode.shortEdge,
                child: Text('双面 · 短边翻页'),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              update(settings.copyWith(duplex: value));
            },
          ),
        ),
        _FieldGroup(
          label: '质量',
          last: true,
          child: _Segmented<PrintQuality>(
            value: settings.quality,
            segments: const [
              ButtonSegment(value: PrintQuality.draft, label: Text('草稿')),
              ButtonSegment(value: PrintQuality.normal, label: Text('标准')),
              ButtonSegment(value: PrintQuality.high, label: Text('高质量')),
            ],
            onChanged: (value) => update(settings.copyWith(quality: value)),
          ),
        ),
        Text(
          '份数、颜色、双面等选项最终以系统打印对话框中的设置为准。',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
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

class _FieldGroup extends StatelessWidget {
  const _FieldGroup({
    required this.label,
    required this.child,
    this.last = false,
  });

  final String label;
  final Widget child;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 7),
          child,
        ],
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
        showSelectedIcon: false,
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
