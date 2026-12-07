import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('打印机'),
        actions: [
          IconButton(
            tooltip: '添加系统打印机',
            onPressed: () => _pickSystemPrinter(context),
            icon: const Icon(Icons.add_link),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _SystemPrinterCard(onPick: () => _pickSystemPrinter(context)),
          const SizedBox(height: 12),
          SectionCard(
            title: '局域网打印机',
            icon: Icons.wifi_tethering,
            action: state.scanning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton.icon(
                    onPressed: state.startScan,
                    icon: const Icon(Icons.radar, size: 18),
                    label: const Text('扫描'),
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '通过 Bonjour / mDNS 搜索同一 Wi-Fi 下的 AirPrint 和 IPP 打印机，'
                  '扫描大约需要 8 秒。',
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
                    message: '确认手机和打印机连接到同一个 Wi-Fi 后点击「扫描」。',
                    action: FilledButton.tonalIcon(
                      onPressed: state.startScan,
                      icon: const Icon(Icons.radar),
                      label: const Text('开始扫描'),
                    ),
                  )
                else if (state.discoveredPrinters.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('正在搜索附近的打印机…')),
                  )
                else
                  for (final printer in state.discoveredPrinters)
                    _DiscoveredPrinterTile(printer: printer),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: '已保存',
            icon: Icons.bookmark_outline,
            action: Text(
              '${state.savedPrinters.length} 台',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            child: state.savedPrinters.isEmpty
                ? const EmptyState(
                    compact: true,
                    icon: Icons.bookmark_add_outlined,
                    title: '没有保存的打印机',
                    message: '在扫描结果中点击保存，方便下次快速找到。',
                  )
                : Column(
                    children: [
                      for (final printer in state.savedPrinters)
                        _SavedPrinterTile(printer: printer),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _PlatformNote(state: state),
        ],
      ),
    );
  }
}

class _SystemPrinterCard extends StatelessWidget {
  const _SystemPrinterCard({required this.onPick});

  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final printer = state.systemPrinter;

    return SectionCard(
      title: '系统打印机',
      icon: Icons.devices_other,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (printer == null)
            const EmptyState(
              compact: true,
              icon: Icons.print_disabled_outlined,
              title: '未设置',
              message: 'iOS 可直接调用 AirPrint 选择器；Android 打印时会打开系统打印对话框。',
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.print,
                        color: theme.colorScheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          printer.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      StatusDot(
                        label: state.canDirectPrint ? '可直连' : '系统托管',
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    printer.url,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: onPick,
                  icon: const Icon(Icons.add_link),
                  label: const Text('选择打印机'),
                ),
              ),
              if (printer != null) ...[
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () => state.setSystemPrinter(null),
                  child: const Text('清除'),
                ),
              ],
            ],
          ),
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
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: theme.colorScheme.secondaryContainer,
            child: Icon(
              Icons.print_outlined,
              size: 18,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  printer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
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
            onPressed: saved ? null : () => state.savePrinter(printer),
            icon: Icon(
              saved ? Icons.bookmark : Icons.bookmark_border,
              size: 20,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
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

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.print_outlined,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(printer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${printer.protocolLabel} · ${printer.addressLabel}'
        '${isDefault ? ' · 默认' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: isDefault ? '取消默认' : '设为默认',
            onPressed: () =>
                state.setDefaultPrinter(isDefault ? null : printer),
            icon: Icon(isDefault ? Icons.star : Icons.star_border, size: 20),
          ),
          IconButton(
            tooltip: '移除',
            onPressed: () => state.removePrinter(printer),
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
        ],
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text('当前平台能力', style: theme.textTheme.labelLarge),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            info == null
                ? '正在读取…'
                : '打印：${info.canPrint ? '支持' : '不支持'}'
                      '　直连打印：${info.directPrint ? '支持' : '不支持'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'iOS 通过 AirPrint 打印；Android 通过系统打印服务（IPP / Mopria）。'
            '直连打印仅在 iOS 上可用，Android 会使用系统打印对话框。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
