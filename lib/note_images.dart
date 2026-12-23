import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

const imageByteLimit = 32 * 1024 * 1024;

String imageName(String input) {
  final name = input
      .trim()
      .replaceFirst(RegExp(r'\.png$', caseSensitive: false), '')
      .trim();
  if (!RegExp(
        r'^[\p{L}\p{N}_-][\p{L}\p{M}\p{N}_. -]*$',
        unicode: true,
      ).hasMatch(name) ||
      name.endsWith('.') ||
      utf8.encode(name).length > 240 ||
      RegExp(
        r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
        caseSensitive: false,
      ).hasMatch(name)) {
    throw const FormatException(
      'Choose a short name using letters, numbers, spaces, dots, - or _.',
    );
  }
  return name;
}

String _prefix(String note) => '../' * ('/'.allMatches(note).length);

String imageMarkdown(String note, String name) =>
    '![$name](${_prefix(note)}image/${Uri.encodeComponent(name)}.png)';

class NoteImages {
  const NoteImages(this.root);
  final Directory root;

  Future<Directory> _folder({bool create = false}) async {
    final folder = Directory('${root.path}/image');
    Future<FileSystemEntityType> type(String path) =>
        FileSystemEntity.type(path, followLinks: false);
    if (await type(root.path) != FileSystemEntityType.directory) {
      throw const FormatException('Notebook unavailable.');
    }
    if (create && await type(folder.path) == FileSystemEntityType.notFound) {
      await folder.create();
    }
    if (await type(folder.path) != FileSystemEntityType.directory) {
      throw const FormatException('The image folder is missing or unsafe.');
    }
    return folder;
  }

  Future<String> insert(String note, String input, Uint8List png) async {
    final name = imageName(input);
    final folder = await _folder(create: true);
    final file = File('${folder.path}/$name.png');
    try {
      await file.create(exclusive: true);
    } on PathExistsException {
      throw const FormatException(
        'An image with this name already exists. Choose another name.',
      );
    }
    try {
      await file.writeAsBytes(png, flush: true);
    } catch (_) {
      await file.delete();
      rethrow;
    }
    return imageMarkdown(note, name);
  }

  // Accept only links into this notebook's image directory. Never pass an
  // arbitrary Markdown path, absolute URI or symbolic link to the decoder.
  Future<Uint8List?> read(String note, Uri uri) async {
    if (uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.hasAbsolutePath) {
      return null;
    }
    final parts = uri.pathSegments;
    if (parts.length < 2 || parts.last.isEmpty) return null;
    final filename = parts.last;
    if (!filename.endsWith('.png') ||
        '${imageName(filename)}.png' != filename ||
        parts.take(parts.length - 1).join('/') != '${_prefix(note)}image') {
      return null;
    }
    final folder = await _folder();
    final file = File('${folder.path}/$filename');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.length() > imageByteLimit) {
      return null;
    }
    return file.readAsBytes();
  }
}

Future<Uint8List?> clipboardImage([Uint8List? inserted]) async {
  final channel = MethodChannel(
    Platform.isLinux ? 'angoon/linux' : 'angoon/storage',
  );
  Object? data = inserted;
  if (data == null) {
    try {
      data = await channel.invokeMethod<Object>('clipboardImage');
    } on MissingPluginException {
      return null;
    }
  }
  if (data == null) return null;
  // Windows may provide raw BGRA pixels instead of an encoded image.
  final raw = data is Map ? data : null;
  final bytes = raw == null ? data as Uint8List : raw['pixels'] as Uint8List;
  if (raw == null && bytes.length > imageByteLimit) {
    throw const FormatException('Image exceeds 32 MB.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = raw == null
        ? await ui.ImageDescriptor.encoded(buffer)
        : ui.ImageDescriptor.raw(
            buffer,
            width: raw['width'] as int,
            height: raw['height'] as int,
            pixelFormat: ui.PixelFormat.bgra8888,
          );
    if (descriptor.width * descriptor.height > 24000000) {
      throw const FormatException('Image exceeds 24 megapixels.');
    }
    codec = await descriptor.instantiateCodec();
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null || png.lengthInBytes > imageByteLimit) {
      throw const FormatException('PNG exceeds 32 MB.');
    }
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
