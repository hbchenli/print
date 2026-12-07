import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/print_settings.dart';
import '../models/printer_device.dart';

class SettingsStore {
  static const _settingsKey = 'print_settings';
  static const _printersKey = 'saved_printers';
  static const _defaultPrinterKey = 'default_printer';
  static const _systemPrinterUrlKey = 'system_printer_url';
  static const _systemPrinterNameKey = 'system_printer_name';

  Future<PrintSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null) return PrintSettings();
    try {
      return PrintSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PrintSettings();
    }
  }

  Future<void> saveSettings(PrintSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<List<PrinterDevice>> loadPrinters() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_printersKey);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (item) => PrinterDevice.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePrinters(List<PrinterDevice> printers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _printersKey,
      jsonEncode(printers.map((printer) => printer.toJson()).toList()),
    );
  }

  Future<String?> loadDefaultPrinterId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_defaultPrinterKey);
  }

  Future<void> saveDefaultPrinterId(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null || id.isEmpty) {
      await prefs.remove(_defaultPrinterKey);
    } else {
      await prefs.setString(_defaultPrinterKey, id);
    }
  }

  Future<(String?, String?)> loadSystemPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      prefs.getString(_systemPrinterUrlKey),
      prefs.getString(_systemPrinterNameKey),
    );
  }

  Future<void> saveSystemPrinter(String? url, String? name) async {
    final prefs = await SharedPreferences.getInstance();
    if (url == null || url.isEmpty) {
      await prefs.remove(_systemPrinterUrlKey);
      await prefs.remove(_systemPrinterNameKey);
      return;
    }
    await prefs.setString(_systemPrinterUrlKey, url);
    if (name == null || name.isEmpty) {
      await prefs.remove(_systemPrinterNameKey);
    } else {
      await prefs.setString(_systemPrinterNameKey, name);
    }
  }
}
