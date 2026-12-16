import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

/// Sends receipt data straight to a printer installed in Windows (USB, paired
/// Bluetooth or shared), bypassing the driver's page layout.
class PrinterException implements Exception {
  final String message;
  const PrinterException(this.message);
  @override
  String toString() => message;
}

final class _PrinterInfo4 extends Struct {
  external Pointer<Utf16> name;
  external Pointer<Utf16> server;
  @Uint32()
  external int attributes;
}

final class _DocInfo1 extends Struct {
  external Pointer<Utf16> docName;
  external Pointer<Utf16> outputFile;
  external Pointer<Utf16> dataType;
}

typedef _EnumC = Int32 Function(Uint32 flags, Pointer<Utf16> name, Uint32 level, Pointer<Uint8> buffer, Uint32 size, Pointer<Uint32> needed, Pointer<Uint32> returned);
typedef _EnumD = int Function(int flags, Pointer<Utf16> name, int level, Pointer<Uint8> buffer, int size, Pointer<Uint32> needed, Pointer<Uint32> returned);
typedef _OpenC = Int32 Function(Pointer<Utf16> name, Pointer<IntPtr> handle, Pointer<Void> defaults);
typedef _OpenD = int Function(Pointer<Utf16> name, Pointer<IntPtr> handle, Pointer<Void> defaults);
typedef _StartDocC = Uint32 Function(IntPtr handle, Uint32 level, Pointer<_DocInfo1> info);
typedef _StartDocD = int Function(int handle, int level, Pointer<_DocInfo1> info);
typedef _HandleC = Int32 Function(IntPtr handle);
typedef _HandleD = int Function(int handle);
typedef _WriteC = Int32 Function(IntPtr handle, Pointer<Uint8> data, Uint32 length, Pointer<Uint32> written);
typedef _WriteD = int Function(int handle, Pointer<Uint8> data, int length, Pointer<Uint32> written);

DynamicLibrary _spooler() => DynamicLibrary.open('winspool.drv');

/// The names of installed printers, local and connected.
List<String> windowsPrinters() {
  if (!Platform.isWindows) return const [];
  final enumerate = _spooler().lookupFunction<_EnumC, _EnumD>('EnumPrintersW');
  const which = 0x2 | 0x4; // local | connections
  return using((arena) {
    final needed = arena<Uint32>();
    final returned = arena<Uint32>();
    enumerate(which, nullptr, 4, nullptr, 0, needed, returned);
    if (needed.value == 0) return <String>[];
    final buffer = arena<Uint8>(needed.value);
    if (enumerate(which, nullptr, 4, buffer, needed.value, needed, returned) == 0) return <String>[];
    final info = buffer.cast<_PrinterInfo4>();
    return [for (var i = 0; i < returned.value; i++) (info + i).ref.name.toDartString()];
  });
}

void printRawOnWindows(String printer, List<int> bytes) {
  final spooler = _spooler();
  final open = spooler.lookupFunction<_OpenC, _OpenD>('OpenPrinterW');
  final startDoc = spooler.lookupFunction<_StartDocC, _StartDocD>('StartDocPrinterW');
  final startPage = spooler.lookupFunction<_HandleC, _HandleD>('StartPagePrinter');
  final write = spooler.lookupFunction<_WriteC, _WriteD>('WritePrinter');
  final endPage = spooler.lookupFunction<_HandleC, _HandleD>('EndPagePrinter');
  final endDoc = spooler.lookupFunction<_HandleC, _HandleD>('EndDocPrinter');
  final close = spooler.lookupFunction<_HandleC, _HandleD>('ClosePrinter');

  using((arena) {
    final handle = arena<IntPtr>();
    if (open(printer.toNativeUtf16(allocator: arena), handle, nullptr) == 0) {
      throw const PrinterException('Windows could not open that printer. Check that it is still installed.');
    }
    const failed = PrinterException('Windows did not accept the print job. Check the printer.');
    try {
      final doc = arena<_DocInfo1>();
      doc.ref.docName = 'Receipt'.toNativeUtf16(allocator: arena);
      doc.ref.outputFile = nullptr;
      doc.ref.dataType = 'RAW'.toNativeUtf16(allocator: arena);
      if (startDoc(handle.value, 1, doc) == 0) throw failed;
      try {
        startPage(handle.value);
        final data = arena<Uint8>(bytes.length);
        data.asTypedList(bytes.length).setAll(0, bytes);
        final written = arena<Uint32>();
        if (write(handle.value, data, bytes.length, written) == 0 || written.value != bytes.length) throw failed;
        endPage(handle.value);
      } finally {
        endDoc(handle.value);
      }
    } finally {
      close(handle.value);
    }
  });
}
