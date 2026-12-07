import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../services/print_service.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/print_settings_panel.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _printingTest = false;

  Future<void> _printTestPage() async {
    final state = context.read<AppState>();
    setState(() => _printingTest = true);
    try {
      // 没有 IPP/AirPrint 的打印机走厂商私有协议直连。
      if (state.canPrintRaw) {
        final printer = await state.printTestRaw();
        if (!mounted) return;
        showAppSnackBar(context, '测试页数据已发送到 ${printer.name}，请确认实际出纸');
        return;
      }

      final ok = await PrintService().printTest(
        settings: state.settings,
        printer: state.systemPrinter,
        direct: state.canDirectPrint && state.systemPrinter != null,
      );
      if (!mounted) return;
      if (ok) showAppSnackBar(context, '测试页已发送');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '测试打印失败：$error', error: true);
    } finally {
      if (mounted) setState(() => _printingTest = false);
    }
  }

  Future<void> _reset() async {
    final state = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复默认设置'),
        content: const Text('将把纸张、方向、边距等打印参数恢复为默认值。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.resetSettings();
      if (mounted) showAppSnackBar(context, '已恢复默认打印设置');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final wifi = state.wifi;
    final info = state.capabilities;

    return AppBackdrop(
      accent: const Color(0xFF19B36B),
      secondary: const Color(0xFF2F5BFF),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('设置')),
        body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      wifi.connected ? Icons.wifi : Icons.wifi_off,
                      size: 17,
                      color: wifi.connected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      wifi.connected ? '网络已连接' : '网络未连接',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: '刷新',
                      visualDensity: VisualDensity.compact,
                      onPressed: state.refreshNetwork,
                      icon: const Icon(Icons.refresh, size: 19),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                InfoRow(label: '网络', value: wifi.displayName),
                if (wifi.connected) ...[
                  InfoRow(label: 'IP 地址', value: wifi.ip ?? '无', monospace: true),
                  InfoRow(label: '网关', value: wifi.gateway ?? '无', monospace: true),
                ],
                const SizedBox(height: 6),
                Text(
                  '打印机与手机需处于同一局域网。若扫描不到设备，请检查路由器是否开启 AP 隔离或组播限制。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '默认打印设置',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _reset,
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
                const PrintSettingsPanel(),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '打印服务',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                InfoRow(
                  label: '可打印',
                  value: info == null ? '读取中…' : (info.canPrint ? '是' : '否'),
                ),
                InfoRow(
                  label: '直连打印',
                  value: info == null
                      ? '读取中…'
                      : (info.directPrint ? '支持' : '不支持'),
                ),
                InfoRow(
                  label: '打印机列表',
                  value: info == null
                      ? '读取中…'
                      : (info.canListPrinters ? '支持' : '不支持'),
                ),
                InfoRow(
                  label: '当前打印机',
                  value: state.systemPrinter?.name ?? '未设置',
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          if (!state.canListPrinters) {
                            showAppSnackBar(
                              context,
                              '当前平台不支持列出打印机，请在打印时从系统对话框中直接选择。',
                            );
                            return;
                          }
                          final printer = await Printing.pickPrinter(
                            context: context,
                          );
                          if (printer != null) {
                            await state.setSystemPrinter(printer);
                          }
                        },
                        icon: const Icon(Icons.add_link, size: 18),
                        label: const Text('选择'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _printingTest ? null : _printTestPage,
                        icon: _printingTest
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.receipt_long, size: 18),
                        label: const Text('打印测试页'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '关于',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                InfoRow(label: '应用', value: '随身打印'),
                InfoRow(label: '版本', value: '1.0.0'),
                InfoRow(label: '协议', value: 'AirPrint / IPP / ESC/P-R'),
                const SizedBox(height: 6),
                Text(
                  'iOS 使用 AirPrint，Android 使用系统打印框架；'
                  '不支持的打印机可通过 RAW 9100 直连。',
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
    );
  }
}
