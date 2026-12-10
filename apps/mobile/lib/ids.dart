import 'dart:math';

/// Un identificativo casuale di 32 cifre esadecimali (128 bit da Random.secure): per i capi è anche il
/// nome del file della foto; la usano anche i look.
String newId() {
  final random = Random.secure();
  return [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}
