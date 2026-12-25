import 'dart:io';

Map<String, String> loadLocalDotEnv() {
  try {
    final file = File('.env');
    if (!file.existsSync()) return const {};
    return parseDotEnv(file.readAsStringSync());
  } on Object {
    return const {};
  }
}

Map<String, String> parseDotEnv(String raw) {
  final result = <String, String>{};
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    var trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    if (trimmed.startsWith('export ')) {
      trimmed = trimmed.substring('export '.length).trim();
    }
    final eq = trimmed.indexOf('=');
    if (eq <= 0) continue;
    final key = trimmed.substring(0, eq).trim();
    var value = trimmed.substring(eq + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    if (key.isNotEmpty) {
      result[key] = value;
    }
  }
  return result;
}
