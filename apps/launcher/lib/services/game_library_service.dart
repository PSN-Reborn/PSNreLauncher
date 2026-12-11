import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class GameEntry {
  const GameEntry(this.title, this.titleId, this.path);

  final String title;
  final String titleId;
  final Directory path;
}

class GameLibraryService {
  Future<List<GameEntry>> scan(Iterable<Directory> roots) async {
    final games = <String, GameEntry>{};
    for (final root in roots) {
      if (!await root.exists()) continue;
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        if (entity is! File ||
            entity.uri.pathSegments.last.toUpperCase() != 'PARAM.SFO') {
          continue;
        }
        final directory = entity.parent;
        if (!await File('${directory.path}/USRDIR/EBOOT.BIN').exists()) {
          continue;
        }
        final metadata = readSfo(await entity.readAsBytes());
        final title = metadata['TITLE'];
        final id = metadata['TITLE_ID'];
        if (title == null || id == null) continue;
        games[directory.path] = GameEntry(title, id, directory);
      }
    }
    return games.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  static Map<String, String> readSfo(Uint8List bytes) {
    if (bytes.length < 20) throw const FormatException('Truncated SFO header');
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(0, Endian.little) != 0x46535000) {
      throw const FormatException('Invalid SFO magic');
    }
    final keys = header.getUint32(8, Endian.little);
    final values = header.getUint32(12, Endian.little);
    final count = header.getUint32(16, Endian.little);
    if (20 + count * 16 > keys || keys > values || values > bytes.length) {
      throw const FormatException('Invalid SFO tables');
    }
    final result = <String, String>{};
    for (var index = 0; index < count; index++) {
      final entry = 20 + index * 16;
      final keyStart = keys + header.getUint16(entry, Endian.little);
      final format = header.getUint16(entry + 2, Endian.little);
      final length = header.getUint32(entry + 4, Endian.little);
      final start = values + header.getUint32(entry + 12, Endian.little);
      if (keyStart >= values || start + length > bytes.length) {
        throw const FormatException('SFO entry out of bounds');
      }
      final keyEnd = bytes.indexOf(0, keyStart);
      if (keyEnd < keyStart || keyEnd >= values) {
        throw const FormatException('Unterminated SFO key');
      }
      if (format != 0x0204) continue;
      final key = utf8.decode(bytes.sublist(keyStart, keyEnd));
      final value = bytes.sublist(start, start + length);
      final terminator = value.indexOf(0);
      result[key] = utf8.decode(
        terminator < 0 ? value : value.sublist(0, terminator),
      );
    }
    return result;
  }
}
