import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../app.dart';
import '../models/printer_device.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

class PrintersScreen extends StatelessWidget {
  const PrintersScreen({super.key});

  Future<void> _pickSystemPrinter(BuildContext context) async {
    final state = context.read<AppState>();
    if (!state.canListPrinters) {
      showAppSnackBar(context, '当前平台不支持列出打印机，请在打印时从系统对话框中直接选择。');
      return;
    }
    try {
      final printer = await Printing.pickPrinter(context: context);
      if (!context.mounted || printer == null) return;
      await state.setSystemPrinter(printer);
      if (!context.mounted) return;
      showAppSnackBar(context, '已选择打印机「${printer.name}」');
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, '选择打印机失败：$error', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return AppBackdrop(
      accent: const Color(0xFF2F5BFF),
      secondary: const Color(0xFF00B3C4),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('打印机'),
          actions: [
            IconButton(
              tooltip: '添加系统打印机',
              onPressed: () => _pickSystemPrinter(context),
              icon: const Icon(Icons.add_link, size: 22),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            _PrinterHero(
              state: state,
              onPick: () => _pickSystemPrinter(context),
            ),
            const SizedBox(height: 18),
            const _SectionLabel(label: '局域网发现'),
            const SizedBox(height: 8),
            _ScanCard(state: state),
            const SizedBox(height: 18),
            const _SectionLabel(label: '已保存'),
            const SizedBox(height: 8),
            _SavedCard(state: state),
            const SizedBox(height: 16),
            _PlatformNote(state: state),
          ],
        ),
      ),
    );
  }
}

/// 顶部渐变卡：显示当前生效的打印机。
class _PrinterHero extends StatelessWidget {
  const _PrinterHero({required this.state, required this.onPick});

  final AppState state;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final printer = state.systemPrinter;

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
                  colors: printer == null
                      ? const [Color(0xFF33405B), Color(0xFF1D2434)]
                      : const [WifiPrintApp.brand, WifiPrintApp.brandAlt],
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
                    Colors.white.withValues(alpha: 0.16),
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
                      printer == null ? '尚未连接打印机' : '当前打印机',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const Spacer(),
                    if (printer != null)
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
                const SizedBox(height: 12),
                Text(
                  printer?.name ?? '选择一台打印机',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  printer?.url ??
                      'iOS 使用 AirPrint，Android 使用系统打印服务；'
                          '不支持的机型可走 RAW 9100 直连。',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.78),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _HeroButton(
                        icon: Icons.add_link,
                        label: printer == null ? '选择打印机' : '更换打印机',
                        onTap: onPick,
                        filled: true,
                      ),
                    ),
                    if (printer != null) ...[
                      const SizedBox(width: 8),
                      _HeroButton(
                        icon: Icons.link_off,
                        label: '清除',
                        onTap: () => state.setSystemPrinter(null),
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

class _HeroButton extends StatelessWidget {
  const _HeroButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? WifiPrintApp.brand : Colors.white;
    return Material(
      color: filled ? Colors.white : Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanCard extends StatelessWidget {
  const _ScanCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF101828).withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.wifi_tethering_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '同一 Wi-Fi 下的打印机',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              if (state.scanning)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                TextButton.icon(
                  onPressed: state.startScan,
                  icon: const Icon(Icons.radar, size: 17),
                  label: const Text('扫描'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '通过 Bonjour / mDNS 搜索 AirPrint 与 IPP 设备，约需 8 秒。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (state.discoveredPrinters.isEmpty && !state.scanning)
            EmptyState(
              compact: true,
              icon: Icons.search_off,
              title: '还没有发现打印机',
              message: '确认手机和打印机在同一 Wi-Fi 后点击「扫描」。',
              action: FilledButton.tonalIcon(
                onPressed: state.startScan,
                icon: const Icon(Icons.radar, size: 18),
                label: const Text('开始扫描'),
              ),
            )
          else if (state.discoveredPrinters.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(child: Text('正在搜索附近的打印机…')),
            )
          else
            for (final printer in state.discoveredPrinters)
              _DiscoveredPrinterTile(printer: printer),
        ],
      ),
    );
  }
}

class _SavedCard extends StatelessWidget {
  const _SavedCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF101828).withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 12),
      child: state.savedPrinters.isEmpty
          ? const EmptyState(
              compact: true,
              icon: Icons.bookmark_border,
              title: '没有保存的打印机',
              message: '在扫描结果中点书签保存，下次可直接使用。',
            )
          : Column(
              children: [
                for (final printer in state.savedPrinters)
                  _SavedPrinterTile(printer: printer),
              ],
            ),
    );
  }
}

class _DiscoveredPrinterTile extends StatelessWidget {
  const _DiscoveredPrinterTile({required this.printer});

  final PrinterDevice printer;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final saved = state.savedPrinters.any((item) => item.id == printer.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.print_rounded,
              size: 17,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  printer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${printer.displayModel} · ${printer.addressLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: saved ? '已保存' : '保存',
            visualDensity: VisualDensity.compact,
            onPressed: saved ? null : () => state.savePrinter(printer),
            icon: Icon(
              saved ? Icons.bookmark : Icons.bookmark_border,
              size: 19,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz, size: 20),
            onSelected: (value) async {
              if (value == 'use') {
                try {
                  await state.useDeviceAsSystemPrinter(printer);
                  if (context.mounted) {
                    showAppSnackBar(context, '已将「${printer.name}」设为直连打印机');
                  }
                } catch (error) {
                  if (context.mounted) {
                    showAppSnackBar(context, '设置直连打印机失败：$error', error: true);
                  }
                }
              } else if (value == 'default') {
                await state.savePrinter(printer);
                await state.setDefaultPrinter(printer);
                if (context.mounted) {
                  showAppSnackBar(context, '已设为默认打印机');
                }
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'default', child: Text('设为默认')),
              PopupMenuItem(value: 'use', child: Text('用于直连打印')),
            ],
          ),
        ],
      ),
    );
  }
}

class _SavedPrinterTile extends StatelessWidget {
  const _SavedPrinterTile({required this.printer});

  final PrinterDevice printer;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final isDefault = state.defaultPrinterId == printer.id;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: isDefault
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.print_rounded,
              size: 17,
              color: isDefault
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        printer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (isDefault) ...[
                      const SizedBox(width: 6),
                      Tag(label: '默认', tone: theme.colorScheme.primary),
                    ],
                  ],
                ),
                Text(
                  '${printer.protocolLabel} · ${printer.addressLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isDefault ? '取消默认' : '设为默认',
            visualDensity: VisualDensity.compact,
            onPressed: () => state.setDefaultPrinter(isDefault ? null : printer),
            icon: Icon(
              isDefault ? Icons.star_rounded : Icons.star_border_rounded,
              size: 20,
              color: isDefault ? theme.colorScheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: '移除',
            visualDensity: VisualDensity.compact,
            onPressed: () => state.removePrinter(printer),
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _PlatformNote extends StatelessWidget {
  const _PlatformNote({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = state.capabilities;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Text(
                '当前平台能力',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            info == null
                ? '正在读取…'
                : '打印：${info.canPrint ? '支持' : '不支持'}  ·  '
                      '直连：${info.directPrint ? '支持' : '不支持'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
