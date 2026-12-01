import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../domain/services/signature_image_store.dart';

/// Grava a assinatura em `<documentos do app>/signatures/<orderId>.png`.
class DocumentsSignatureImageStore implements SignatureImageStore {
  DocumentsSignatureImageStore({Future<Directory> Function()? documents})
    : _documents = documents ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documents;

  @override
  Future<String> save(String orderId, Uint8List png) async {
    final root = await _documents();
    final folder = Directory('${root.path}${Platform.pathSeparator}signatures');
    await folder.create(recursive: true);
    final file = File('${folder.path}${Platform.pathSeparator}$orderId.png');
    await file.writeAsBytes(png, flush: true);
    return file.path;
  }
}
