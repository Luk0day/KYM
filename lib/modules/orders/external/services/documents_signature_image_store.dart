import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../domain/services/signature_image_store.dart';

/// Grava a assinatura em `<documentos do app>/signatures/<orderId>-<n>.png`.
/// Cada gravação vai para um arquivo novo: a anterior só é apagada depois que
/// o banco aponta para a nova (veja `SignatureRepositoryImpl.save`).
class DocumentsSignatureImageStore implements SignatureImageStore {
  DocumentsSignatureImageStore({
    Future<Directory> Function()? documents,
    DateTime Function()? clock,
  }) : _documents = documents ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  final Future<Directory> Function() _documents;
  final DateTime Function() _clock;

  @override
  Future<String> save(String orderId, Uint8List png) async {
    final root = await _documents();
    final folder = Directory('${root.path}${Platform.pathSeparator}signatures');
    await folder.create(recursive: true);
    var stamp = _clock().microsecondsSinceEpoch;
    File file;
    do {
      file = File('${folder.path}${Platform.pathSeparator}$orderId-$stamp.png');
      stamp++;
    } while (await file.exists());
    await file.writeAsBytes(png, flush: true);
    return file.path;
  }

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}
