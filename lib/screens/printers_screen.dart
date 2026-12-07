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
            icon: const Icon(Icons.add_link, size: 22),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          _SystemPrinterCard(onPick: () => _pickSystemPrinter(context)),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '局域网打印机',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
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
                const SizedBox(height: 2),
                Text(
                  '扫描同一 Wi-Fi 下的 AirPrint / IPP 打印机，约需 8 秒。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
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
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '已保存',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${state.savedPrinters.length}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (state.savedPrinters.isEmpty)
                  const EmptyState(
                    compact: true,
                    icon: Icons.bookmark_border,
                    title: '没有保存的打印机',
                    message: '在扫描结果中点书签保存，下次可直接使用。',
                  )
                else
                  for (final printer in state.savedPrinters)
                    _SavedPrinterTile(printer: printer),
              ],
            ),
          ),
          const SizedBox(height: 12),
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
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '系统打印机',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              const Spacer(),
              if (printer != null)
                StatusDot(
                  label: state.canDirectPrint ? '可直连' : '系统托管',
                  color: theme.colorScheme.primary,
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (printer == null)
            Text(
              'iOS 使用 AirPrint 选择器，Android 打印时会打开系统打印对话框。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.print_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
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
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          printer.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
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
                  icon: const Icon(Icons.add_link, size: 18),
                  label: Text(printer == null ? '选择打印机' : '更换打印机'),
                ),
              ),
              if (printer != null) ...[
                const SizedBox(width: 10),
                TextButton(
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
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.print_outlined,
            size: 19,
            color: theme.colorScheme.onSurfaceVariant,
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
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            Icons.print_outlined,
            size: 19,
            color: theme.colorScheme.onSurfaceVariant,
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
                          fontWeight: FontWeight.w500,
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

class _PlatformNote extends StatelessWidget {
  const _PlatformNote({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = state.capabilities;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '当前平台能力',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            info == null
                ? '正在读取…'
                : '打印：${info.canPrint ? '支持' : '不支持'} · '
                      '直连：${info.directPrint ? '支持' : '不支持'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'iOS 通过 AirPrint 打印；Android 通过系统打印服务（IPP / Mopria）。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
