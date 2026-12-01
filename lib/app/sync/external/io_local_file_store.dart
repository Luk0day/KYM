import 'dart:io';
import 'dart:typed_data';

import '../infra/file_stores.dart';

class IoLocalFileStore implements LocalFileStore {
  const IoLocalFileStore();

  @override
  Future<Uint8List?> read(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}
