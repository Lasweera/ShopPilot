import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'windows_printer.dart' if (dart.library.js_interop) 'windows_printer_web.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// How this device reaches its printer. Which ones work depends on the device.
enum PrinterKind {
  network('Wi-Fi or cable'),
  bluetooth('Bluetooth'),
  usb('USB'),
  system('Installed printer');

  final String label;
  const PrinterKind(this.label);

  static List<PrinterKind> get available => [
        network,
        if (!kIsWeb && Platform.isAndroid) ...[bluetooth, usb],
        if (!kIsWeb && Platform.isWindows) system,
      ];
}

/// An ESC/POS receipt printer (most are). The cash drawer plugs into the printer
/// and opens on its command.
class PrinterSettings {
  final PrinterKind kind;
  /// Network: "192.168.1.50" or "192.168.1.50:9100". Otherwise the chosen printer's id.
  final String address;
  final String name; // what the person picked, for showing
  final int columns; // 32 for 58mm paper, 48 for 80mm
  final bool openDrawer;
  const PrinterSettings({this.kind = PrinterKind.network, this.address = '', this.name = '', this.columns = 32, this.openDrawer = false});

  static const _storage = FlutterSecureStorage();

  /// Kept on the device: each till has its own printer.
  static Future<PrinterSettings> load() async => PrinterSettings(
        kind: PrinterKind.values.asNameMap()[await _storage.read(key: 'printer_kind')] ?? PrinterKind.network,
        address: await _storage.read(key: 'printer_address') ?? '',
        name: await _storage.read(key: 'printer_name') ?? '',
        columns: int.tryParse(await _storage.read(key: 'printer_columns') ?? '') ?? 32,
        openDrawer: await _storage.read(key: 'printer_drawer') == '1',
      );

  Future<void> save() async {
    await _storage.write(key: 'printer_kind', value: kind.name);
    await _storage.write(key: 'printer_address', value: address.trim());
    await _storage.write(key: 'printer_name', value: name);
    await _storage.write(key: 'printer_columns', value: '$columns');
    await _storage.write(key: 'printer_drawer', value: openDrawer ? '1' : '0');
  }
}

const _start = [0x1B, 0x40];
const _cut = [0x1D, 0x56, 0x42, 0x00];
const drawerKick = [0x1B, 0x70, 0x00, 0x19, 0xFA];

/// A picture as printer dots (GS v 0): dark pixels print, the rest stays white.
List<int> rasterDots(Uint8List rgba, int width, int height) {
  final rowBytes = (width + 7) ~/ 8;
  final dots = Uint8List(rowBytes * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final light = 0.3 * rgba[i] + 0.59 * rgba[i + 1] + 0.11 * rgba[i + 2];
      if (rgba[i + 3] > 127 && light < 160) dots[y * rowBytes + x ~/ 8] |= 0x80 >> (x % 8);
    }
  }
  return [0x1D, 0x76, 0x30, 0x00, rowBytes % 256, rowBytes ~/ 256, height % 256, height ~/ 256, ...dots];
}

/// The logo, centred, ready to print. Empty if it can't be read.
Future<List<int>> logoRaster(Uint8List image, {int columns = 32}) async {
  try {
    // 58mm paper is 384 dots across, 80mm is 576.
    final codec = await ui.instantiateImageCodec(image, targetWidth: columns > 32 ? 256 : 192);
    final picture = (await codec.getNextFrame()).image;
    final pixels = await picture.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (pixels == null) return const [];
    return [0x1B, 0x61, 0x01, ...rasterDots(pixels.buffer.asUint8List(), picture.width, picture.height), 0x1B, 0x61, 0x00];
  } catch (_) {
    return const [];
  }
}

/// Plain lines, wrapped to the paper. The printer's own font is Latin only.
Uint8List escpos(String text, {int columns = 32, bool drawer = false, List<int> logo = const []}) {
  final lines = <String>[];
  for (var line in text.split('\n')) {
    while (line.length > columns) {
      lines.add(line.substring(0, columns));
      line = line.substring(columns);
    }
    lines.add(line);
  }
  return Uint8List.fromList([
    ..._start,
    if (drawer) ...drawerKick,
    ...logo,
    for (final l in lines) ...[for (final c in l.codeUnits) c < 256 ? c : 63, 10],
    10, 10, 10,
    ..._cut,
  ]);
}

const _channel = MethodChannel('shoppilot/printer');

typedef FoundPrinter = ({String id, String name});

/// The printers this device can see: paired Bluetooth ones, plugged-in USB
/// ones, or those installed in Windows.
Future<List<FoundPrinter>> findPrinters(PrinterKind kind) async {
  if (kind == PrinterKind.system) return [for (final n in windowsPrinters()) (id: n, name: n)];
  final found = await _channel.invokeListMethod<Map>('list', {'kind': kind.name}) ?? [];
  return [for (final p in found) (id: p['id'] as String, name: p['name'] as String)];
}

/// Why printing failed, in words for the person at the till.
String printerError(Object e) => switch (e) {
      PlatformException(:final message?) => message,
      PrinterException(:final message) => message,
      _ => "Couldn't reach the printer. Check that it is on and connected.",
    };

/// Throws when the printer can't be reached; see [printerError].
Future<void> sendToPrinter(PrinterSettings printer, List<int> bytes) async {
  if (kIsWeb) throw const PrinterException('A browser cannot reach a receipt printer. Print from the Windows or Android app.');
  switch (printer.kind) {
    case PrinterKind.network:
      final parts = printer.address.trim().split(':');
      final socket = await Socket.connect(parts.first, parts.length > 1 ? int.tryParse(parts[1]) ?? 9100 : 9100, timeout: const Duration(seconds: 5));
      try {
        socket.add(bytes);
        await socket.flush();
      } finally {
        await socket.close();
        socket.destroy();
      }
    case PrinterKind.system:
      printRawOnWindows(printer.address, bytes);
    case PrinterKind.bluetooth || PrinterKind.usb:
      await _channel.invokeMethod<void>('print', {'kind': printer.kind.name, 'id': printer.address, 'bytes': Uint8List.fromList(bytes)});
  }
}
