// todo: зачем применять timeout
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

String get _packageRoot => Directory.current.path;

Future<ProcessResult> _runMake(List<String> args) {
  return Process.run(
    Platform.resolvedExecutable,
    ['bin/make.dart', ...args],
    workingDirectory: _packageRoot,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
}

String _output(ProcessResult result) => '${result.stdout}\n${result.stderr}';

void _writeHeader(Directory dir, String name, String contents) {
  final file = File('${dir.path}/$name');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(contents);
}

void main() {
  group('validation', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('libffigen_test_');
    });

    tearDown(() {
      temp.deleteSync(recursive: true);
    });

    test('--help не требует обязательных опций', () async {
      final result = await _runMake(['--help']);

      expect(result.exitCode, 0, reason: _output(result));
      expect(result.stdout, contains('--header'));
    });

    test('отклоняет невалидные аргументы', () async {
      final header = File('${temp.path}/probe.h')
        ..writeAsStringSync('int probe_add(int a, int b);');

      // Каждый запуск проверяет одну строку аргументов:
      // ожидаемый текст ошибки должен быть виден до запуска ffigen.
      final cases = <({List<String> args, String message})>[
        (
          args: ['--asset-package', 'probe', '--asset-id', 'probe'],
          message: 'header',
        ),
        (
          args: [
            '--header',
            '${temp.path}/missing.h',
            '--asset-package',
            'probe',
            '--asset-id',
            'probe',
            '--output',
            '${temp.path}/api.g.dart',
          ],
          message: 'Header not found',
        ),
        (
          args: [
            '--header',
            header.path,
            '--include-dir',
            '${temp.path}/missing',
            '--asset-package',
            'probe',
            '--asset-id',
            'probe',
            '--output',
            '${temp.path}/api.g.dart',
          ],
          message: 'Include directory not found',
        ),
        (
          args: [
            '--header',
            header.path,
            '--asset-package',
            'OpenSSL',
            '--asset-id',
            'probe',
            '--output',
            '${temp.path}/api.g.dart',
          ],
          message: 'asset-package',
        ),
        (
          args: [
            '--header',
            header.path,
            '--asset-package',
            'probe',
            '--asset-id',
            '../evil',
            '--output',
            '${temp.path}/api.g.dart',
          ],
          message: 'asset-id',
        ),
        (
          args: [
            '--header',
            header.path,
            '--asset-package',
            'probe',
            '--asset-id',
            'probe',
            '--output',
            '',
          ],
          message: 'Required output path',
        ),
      ];

      for (final testCase in cases) {
        final result = await _runMake(testCase.args);

        expect(result.exitCode, isNot(0), reason: testCase.args.join(' '));
        expect(
          _output(result),
          contains(testCase.message),
          reason: testCase.args.join(' '),
        );
      }
    });
  });

  test(
    'генерация пишет DefaultAsset и исключает системные заголовки',
    () async {
      final temp = Directory.systemTemp.createTempSync('libffigen_gen_');
      addTearDown(() => temp.deleteSync(recursive: true));

      final includeDir = Directory('${temp.path}/include')
        ..createSync(recursive: true);
      _writeHeader(includeDir, 'extra.h', 'int extra_value(void);');
      _writeHeader(
        includeDir,
        'probe.h',
        '#include <stdio.h>\n'
            '#include "extra.h"\n'
            'int probe_add(int a, int b);\n',
      );

      final output = '${temp.path}/api.g.dart';
      final result = await _runMake([
        '--header',
        '${includeDir.path}/probe.h',
        '--cflag',
        '-I${includeDir.path}',
        '--include-dir',
        includeDir.path,
        '--asset-package',
        'probe',
        '--asset-id',
        'probe',
        '--output',
        output,
      ]);

      expect(result.exitCode, 0, reason: _output(result));

      final bindings = File(output).readAsStringSync();
      expect(
        bindings,
        contains("@ffi.DefaultAsset('package:probe/probe.dart')"),
      );
      expect(bindings, contains('probe_add'));
      expect(bindings, contains('extra_value'));
      expect(bindings, isNot(contains('printf')));
      expect(bindings, isNot(contains('fopen')));
    },
  );
}
