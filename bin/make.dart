import 'dart:io';

import 'package:args/args.dart';
import 'package:ffigen/ffigen.dart';

import 'package:path/path.dart' as p;

void main(List<String> args_) async {
  final parser = ArgParser()
    ..addMultiOption('header', help: 'Header file to use as entry point.')
    ..addMultiOption('cflag', help: 'Additional compiler arguments.')
    //
    // Может использоваться для исключения системных заголовочных файлов из обработки.
    ..addMultiOption(
      'include-dir',
      help: 'Directories whose headers are allowed to be processed.',
    )
    //
    ..addOption(
      'output',
      mandatory: true,
      help: 'Path to the generated Dart file.',
    )
    ..addOption(
      'asset-package',
      mandatory: true,
      help: 'Name of the Dart package containing the native asset.',
    )
    ..addOption(
      'asset-id',
      mandatory: true,
      help: 'Native asset identifier within the specified asset package.',
    )
    ..addFlag('help');

  final args = parser.parse(args_);
  if (args.flag('help')) {
    print(parser.usage);
    return;
  }

  final headers = args.multiOption('header');
  if (headers.isEmpty) {
    throw ArgumentError('Required at least one header');
  }
  for (final header in headers) {
    final file = File(header);
    if (!file.existsSync()) {
      throw ArgumentError('Header not found: ${file.absolute.path}');
    }
  }

  final cflags = args.multiOption('cflag');
  final includeDirs = <String>[];
  for (final dir in args.multiOption('include-dir')) {
    final normalized = p.normalize(p.absolute(dir));
    if (!Directory(normalized).existsSync()) {
      throw ArgumentError('Include directory not found: $normalized');
    }
    includeDirs.add(normalized);
  }

  final output = args.option('output') as String;
  if (output.isEmpty) {
    throw ArgumentError('Required output path');
  }

  final assetPackage = args.option('asset-package') as String;
  if (!_isValidPackageName(assetPackage)) {
    throw ArgumentError.value(
      assetPackage,
      'asset-package',
      'Expected a Dart package name: lower-case letters, digits and underscores.',
    );
  }

  final assetId = args.option('asset-id') as String;
  if (!_isValidLibraryName(assetId)) {
    throw ArgumentError.value(
      assetId,
      'asset-id',
      'Expected a library name without a path or a .so/.dll/.dylib extension.',
    );
  }

  bool includeHeader(Uri header) {
    if (includeDirs.isEmpty) {
      return true;
    }

    final headerPath = p.normalize(p.absolute(header.toFilePath()));

    return includeDirs.any(
      (dir) => p.isWithin(dir, headerPath) || p.equals(dir, headerPath),
    );
  }

  final generator = FfiGenerator(
    input: Input(
      entryPoints: headers.map((h) => Uri.file(h)).toList(),
      compilerOptions: cflags,
      include: includeHeader,
    ),

    output: Output(
      dart: DartOutput(path: Uri.file(output)),
      style: NativeExternalBindings(
        assetId: 'package:$assetPackage/$assetId.dart',
      ),
    ),

    visitors: [
      Visitor(
        func: (node) => node.isIncluded = true,
        struct: (node) => node.isIncluded = true,
        union: (node) => node.isIncluded = true,
        enumClass: (node) => node.isIncluded = true,
        global: (node) => node.isIncluded = true,
        macroConstant: (node) => node.isIncluded = true,
        typealias: (node) => node.isIncluded = TypealiasInclude.ifUsed,
      ),
    ],
  );

  await generator.generate();
}

bool _isValidPackageName(String value) {
  return RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(value);
}

bool _isValidLibraryName(String value) {
  if (value.isEmpty) {
    return false;
  }
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').hasMatch(value)) {
    return false;
  }

  const extensions = ['.so', '.dll', '.dylib', '.a', '.lib'];
  return extensions.where((e) => value.endsWith(e)).isEmpty;
}
