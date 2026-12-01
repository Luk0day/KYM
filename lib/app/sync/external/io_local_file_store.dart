import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../infra/file_stores.dart';

/// Arquivos do aparelho. Caminho absoluto vale como está (fotos da B38);
/// caminho relativo é resolvido na pasta de documentos do app no momento do
/// uso (assinaturas da B39). No iOS essa pasta muda de lugar quando o app é
/// atualizado, então um caminho absoluto guardado antes deixaria de abrir.
class IoLocalFileStore implements LocalFileStore {
  const IoLocalFileStore({this.documents});

  /// Pasta de documentos; nulo usa a do app (`path_provider`).
  final Future<Directory> Function()? documents;

  Future<File> _file(String path) async {
    final file = File(path);
    if (file.isAbsolute) return file;
    final root = await (documents ?? getApplicationDocumentsDirectory)();
    return File('${root.path}${Platform.pathSeparator}$path');
  }

  @override
  Future<Uint8List?> read(String path) async {
    final file = await _file(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> delete(String path) async {
    final file = await _file(path);
    if (await file.exists()) await file.delete();
  }
}
