import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../domain/services/signature_image_store.dart';

/// Grava a assinatura em `<documentos do app>/signatures/<orderId>-<n>.png`.
/// Cada gravação vai para um arquivo novo: a anterior só é apagada depois que
/// o banco aponta para a nova (veja `SignatureRepositoryImpl.save`).
///
/// O caminho devolvido é relativo à pasta de documentos (`signatures/...`):
/// no iOS essa pasta muda de lugar quando o app é atualizado, e um caminho
/// absoluto guardado no banco deixaria de abrir. Quem lê o arquivo (o envio,
/// a limpeza) resolve o relativo na pasta do momento (`IoLocalFileStore`).
class DocumentsSignatureImageStore implements SignatureImageStore {
  DocumentsSignatureImageStore({
    Future<Directory> Function()? documents,
    DateTime Function()? clock,
  }) : _documents = documents ?? getApplicationDocumentsDirectory,
       _clock = clock ?? DateTime.now;

  final Future<Directory> Function() _documents;
  final DateTime Function() _clock;

  static const _folder = 'signatures';

  @override
  Future<String> save(String orderId, Uint8List png) async {
    final root = await _documents();
    final folder = Directory('${root.path}${Platform.pathSeparator}$_folder');
    await folder.create(recursive: true);
    var stamp = _clock().microsecondsSinceEpoch;
    String name;
    File file;
    do {
      name = '$orderId-$stamp.png';
      file = File('${folder.path}${Platform.pathSeparator}$name');
      stamp++;
    } while (await file.exists());
    await file.writeAsBytes(png, flush: true);
    return '$_folder/$name';
  }

  @override
  Future<void> delete(String path) async {
    final file = await _resolve(path);
    if (await file.exists()) await file.delete();
  }

  /// Aceita também o caminho absoluto, de assinaturas gravadas antes.
  Future<File> _resolve(String path) async {
    final file = File(path);
    if (file.isAbsolute) return file;
    final root = await _documents();
    return File('${root.path}${Platform.pathSeparator}$path');
  }
}
