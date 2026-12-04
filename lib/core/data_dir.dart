import 'dart:io';

/// Copies the app's data from `oldDir` (the folder of an earlier app id) into
/// `newDir` once: only when `newDir` has no pairing (`bridges.json`) yet. The
/// old folder is kept as it was. Returns whether anything was copied.
Future<bool> adoptOldData(String newDir, String oldDir) async {
  final old = Directory(oldDir);
  if (!old.existsSync() || File('$newDir/bridges.json').existsSync()) {
    return false;
  }
  var copied = false;
  await for (final e in old.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final to = File('$newDir/${e.path.substring(old.path.length + 1)}');
    if (to.existsSync()) continue;
    await to.parent.create(recursive: true);
    await e.copy(to.path);
    copied = true;
  }
  return copied;
}
