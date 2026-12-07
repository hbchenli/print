import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/printer_device.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// 同一台打印机会同时公布多种服务（例如 Epson 的 RAW 9100 与 LPD 515），
/// 按设备名合并成一条，优先保留真正能打印的协议，避免列表出现重复设备。
List<PrinterDevice> mergeByDevice(Iterable<PrinterDevice> input) {
  const rank = {
    PrinterProtocol.raw: 0,
    PrinterProtocol.ipps: 1,
    PrinterProtocol.ipp: 2,
    PrinterProtocol.lpd: 3,
  };
  final map = <String, PrinterDevice>{};
  for (final printer in input) {
    final key = printer.name.toLowerCase();
    final existing = map[key];
    if (existing == null || rank[printer.protocol]! < rank[existing.protocol]!) {
      map[key] = printer;
    }
  }
  return map.values.toList();
}

/// 同一设备的所有记录（合并显示时删除需要一起清掉）。
List<PrinterDevice> _sameDevice(AppState state, PrinterDevice printer) {
  final name = printer.name.toLowerCase();
  return state.savedPrinters
      .where((item) => item.name.toLowerCase() == name)
      .toList();
}

/// 选中一台打印机，让它成为实际打印目标。
Future<void> _selectPrinter(AppState state, PrinterDevice printer) async {
  if (printer.protocol == PrinterProtocol.ipp ||
      printer.protocol == PrinterProtocol.ipps) {
    await state.useDeviceAsSystemPrinter(printer);
    return;
  }
  // RAW / LPD 走 ESC/P-R 直连，由默认打印机决定实际端口。
  await state.savePrinter(printer);
  await state.setDefaultPrinter(printer);
}

/// 清除当前打印目标（系统打印机与默认打印机一并清掉）。
Future<void> _clearPrinter(AppState state) async {
  await state.setSystemPrinter(null);
  await state.setDefaultPrinter(null);
}

class PrintersScreen extends StatelessWidget {
  const PrintersScreen({super.key});

  Future<void> _pickSystemPrinter(BuildContext context) async {
    final state = context.read<AppState>();
    try {
      final printer = await Printing.pickPrinter(context: context);
      if (!context.mounted || printer == null) return;
      await state.setSystemPrinter(printer);
      if (!context.mounted) return;
      showAppSnackBar(context, '已选择「${printer.name}」');
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, '选择打印机失败：$error', error: true);
      }
    }
  }

  Future<void> _select(BuildContext context, PrinterDevice printer) async {
    final state = context.read<AppState>();
    try {
      await _selectPrinter(state, printer);
      if (context.mounted) {
        showAppSnackBar(context, '已选择「${printer.name}」');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, '选择失败：$error', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);

    final devices = mergeByDevice([
      ...state.savedPrinters,
      ...state.discoveredPrinters,
    ]);
    final system = state.systemPrinter;
    final currentName =
        system?.name ?? state.defaultPrinter?.name ?? state.rawPrinter?.name;
    final hasCurrent = currentName != null;

    return AppBackdrop(
      accent: WifiPrintApp.brand,
      secondary: const Color(0xFFD9A15C),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('打印机'),
          actions: [
            if (state.canListPrinters) ...[
              IconButton(
                tooltip: '系统打印机',
                onPressed: () => _pickSystemPrinter(context),
                icon: const Icon(Icons.add_link, size: 22),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            _CurrentCard(
              name: currentName,
              onClear: hasCurrent ? () => _clearPrinter(state) : null,
            ),
            const SizedBox(height: 20),
            if (devices.isEmpty)
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2F2C22).withValues(alpha: 0.05),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: EmptyState(
                  icon: Icons.print_outlined,
                  title: '还没有找到打印机',
                  message: '确认打印机已开机，且和手机连着同一个 Wi-Fi。',
                  action: FilledButton.icon(
                    onPressed: state.scanning ? null : state.startScan,
                    icon: const Icon(Icons.search, size: 18),
                    label: Text(state.scanning ? '正在搜索…' : '搜索打印机'),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  hasCurrent ? '换一台' : '选择打印机',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF2F2C22).withValues(alpha: 0.05),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final printer in devices)
                      _PrinterRow(
                        printer: printer,
                        selected: printer.name == currentName,
                        saved: _sameDevice(state, printer).isNotEmpty,
                        onTap: () => _select(context, printer),
                        onRemove: () async {
                          for (final item in _sameDevice(state, printer)) {
                            await state.removePrinter(item);
                          }
                          if (state.defaultPrinter == null &&
                              state.systemPrinter == null) {
                            await _clearPrinter(state);
                          }
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: state.scanning ? null : state.startScan,
                icon: state.scanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 18),
                label: Text(state.scanning ? '正在搜索…' : '重新搜索'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 顶部：现在用的是哪一台。
class _CurrentCard extends StatelessWidget {
  const _CurrentCard({required this.name, required this.onClear});

  final String? name;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = name != null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  // 没选打印机时用浅纸色，别拿一整块深灰压着用户。
                  colors: active
                      ? const [Color(0xFF09352A), Color(0xFF12503D)]
                      : const [Color(0xFFF3EEE3), Color(0xFFE8E0CF)],
                ),
              ),
            ),
          ),
          Positioned(
            right: -40,
            top: -50,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    (active ? Colors.white : const Color(0xFFD9A15C))
                        .withValues(alpha: active ? 0.16 : 0.22),
                    Colors.white.withValues(alpha: 0),
                  ],
                  stops: const [0.2, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      active ? '正在使用' : '还没有选打印机',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: active
                            ? Colors.white.withValues(alpha: 0.8)
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (active)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          '已就绪',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name ?? '在下面选一台打印机',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active
                              ? Colors.white
                              : theme.colorScheme.onSurface,
                          fontSize: active ? 22 : 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (onClear != null) ...[
                      const SizedBox(width: 8),
                      Material(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: onClear,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Text(
                              '取消',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一台打印机：点整行即可选中。
class _PrinterRow extends StatelessWidget {
  const _PrinterRow({
    required this.printer,
    required this.selected,
    required this.saved,
    required this.onTap,
    required this.onRemove,
  });

  final PrinterDevice printer;
  final bool selected;
  final bool saved;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: selected
                    ? theme.colorScheme.primaryContainer
                    : theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.print_rounded,
                size: 20,
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                printer.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: selected ? theme.colorScheme.primary : null,
                ),
              ),
            ),
            if (selected)
              Icon(
                Icons.check_circle_rounded,
                size: 21,
                color: theme.colorScheme.primary,
              )
            else if (saved)
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: Icon(
                  Icons.more_horiz,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onSelected: (_) => onRemove(),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'remove', child: Text('删除')),
                ],
              )
            else
              const SizedBox(width: 12),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}
