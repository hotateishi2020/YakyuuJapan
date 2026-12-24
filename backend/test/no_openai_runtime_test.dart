import 'dart:io';
import 'package:test/test.dart';

void main() {
  test('runtime and manual tools cannot call OpenAI even with old environment settings', () {
    final root = Directory('app').existsSync() ? Directory('.') : Directory('backend');
    final runtime = [
      ...Directory('${root.path}/app').listSync(recursive: true),
      ...Directory('${root.path}/tools').listSync(recursive: true),
      ...root.listSync(),
      ...Directory('${root.path}/../lib').listSync(recursive: true),
    ].whereType<File>().where((file) => file.path.endsWith('.dart'));
    final forbidden = RegExp(r'api\.openai\.com|OPENAI_API_KEY|OPENAI_[A-Z_]*MODEL');
    expect([
      for (final file in runtime)
        if (forbidden.hasMatch(file.readAsStringSync())) file.path,
    ], isEmpty, reason: 'API endpoints and credentials must be absent from executable code');
  });
}
