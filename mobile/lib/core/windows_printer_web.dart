import 'printer_exception.dart';
export 'printer_exception.dart';

List<String> windowsPrinters() => const [];
void printRawOnWindows(String printer, List<int> bytes) => throw const PrinterException('A browser cannot reach a receipt printer.');
