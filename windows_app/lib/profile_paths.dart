import 'dart:io';

final _idPattern =
    RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// UUID-based directories are never derived from names, positions, or a
/// browser profile owned by another app.
Directory webViewDataDirectory(Directory root, String id) {
  if (!_idPattern.hasMatch(id)) {
    throw const FormatException('Invalid workspace identity');
  }
  return Directory(
      '${root.path}${Platform.pathSeparator}WebView2Workspaces${Platform.pathSeparator}$id');
}

/// Reject duplicate IDs or removal of a previously configured workspace.
List<String> validateWindowsCatalog(
    Iterable<String> previous, List<String> next) {
  if (next.isEmpty ||
      next.any((id) => !_idPattern.hasMatch(id)) ||
      next.toSet().length != next.length ||
      !next.toSet().containsAll(previous)) {
    throw const FormatException('Invalid workspace catalog');
  }
  return List.unmodifiable(next);
}

/// Address displayed by the shell never contains credentials, query, or fragment.
String visibleAddress(Uri? uri) {
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty) return '';
  return Uri(
          scheme: uri.scheme,
          host: uri.host,
          port: uri.hasPort ? uri.port : null,
          path: uri.path)
      .toString();
}

Uri? parseBrowserAddress(String value) {
  final input = value.trim();
  if (input.isEmpty) return null;
  final uri = Uri.tryParse(input.contains('://') ? input : 'https://$input');
  if (uri == null ||
      !['https', 'http'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) return null;
  return uri;
}
