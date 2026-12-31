import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';

class ParsedLocalChapter {
  const ParsedLocalChapter({
    required this.volumeName,
    required this.title,
    required this.content,
  });

  final String volumeName;
  final String title;
  final String content;
}

class ParsedLocalBook {
  const ParsedLocalBook({
    required this.title,
    this.author = '',
    this.intro = '',
    this.coverBytes,
    this.coverExtension = '.jpg',
    required this.chapters,
    this.illustrations = const {},
  });

  final String title;
  final String author;
  final String intro;
  final Uint8List? coverBytes;
  final String coverExtension;
  final List<ParsedLocalChapter> chapters;
  final Map<String, Uint8List> illustrations;
}

class TxtParser {
  static final RegExp _volumePattern = RegExp(
    r'^\s*(第[零一二三四五六七八九十百千万0-9]+[卷部篇集](?:\s+.*|[：:·\-—].*)?|Volume\s+\d+.*|Vol\.?\s*\d+.*)$',
    caseSensitive: false,
  );

  static final RegExp _chapterPattern = RegExp(
    r'^\s*(第[零一二三四五六七八九十百千万0-9]+[章节话回](?:\s+.*|[：:·\-—].*)?|序章(?:\s+.*|[：:].*)?|终章(?:\s+.*|[：:].*)?|尾声(?:\s+.*|[：:].*)?|后记(?:\s+.*|[：:].*)?|番外(?:\s+.*|[：:].*)?|插话(?:\s+.*|[：:].*)?|Chapter\s+\d+.*)$',
    caseSensitive: false,
  );

  static String decodeBytes(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16Le(bytes.sublist(2));
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16Be(bytes.sublist(2));
    }
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } catch (_) {
      try {
        return gbk.decode(bytes, allowMalformed: true);
      } catch (_) {
        return utf8.decode(bytes, allowMalformed: true);
      }
    }
  }

  static String _decodeUtf16Le(Uint8List bytes) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      codeUnits.add(bytes[i] | (bytes[i + 1] << 8));
    }
    return String.fromCharCodes(codeUnits);
  }

  static String _decodeUtf16Be(Uint8List bytes) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      codeUnits.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(codeUnits);
  }

  static ParsedLocalBook parse({
    required String fileName,
    required Uint8List bytes,
  }) {
    final bookTitle = fileName.replaceFirst(RegExp(r'\.txt$', caseSensitive: false), '').trim();
    final text = decodeBytes(bytes)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final lines = text.split('\n');

    final chapters = <ParsedLocalChapter>[];
    var currentVolume = '正文';
    var currentTitle = '序幕';
    final buffer = StringBuffer();

    void flushChapter() {
      final body = buffer.toString().trim();
      if (body.isEmpty) return;
      chapters.add(
        ParsedLocalChapter(
          volumeName: currentVolume,
          title: currentTitle,
          content: body,
        ),
      );
      buffer.clear();
    }

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isNotEmpty && trimmed.length <= 50) {
        if (_volumePattern.hasMatch(trimmed)) {
          flushChapter();
          currentVolume = trimmed;
          currentTitle = trimmed;
          continue;
        }
        if (_chapterPattern.hasMatch(trimmed)) {
          flushChapter();
          currentTitle = trimmed;
          continue;
        }
      }
      buffer.writeln(rawLine);
    }
    flushChapter();

    if (chapters.isEmpty) {
      final trimmedAll = text.trim();
      if (trimmedAll.isNotEmpty) {
        chapters.addAll(_splitFallbackChunks(trimmedAll));
      }
    }

    return ParsedLocalBook(
      title: bookTitle.isEmpty ? '未命名本地小说' : bookTitle,
      chapters: chapters,
    );
  }

  static List<ParsedLocalChapter> _splitFallbackChunks(String text) {
    const chunkSize = 8000;
    if (text.length <= chunkSize) {
      return [ParsedLocalChapter(volumeName: '正文', title: '全文', content: text)];
    }
    final result = <ParsedLocalChapter>[];
    var start = 0;
    var index = 1;
    while (start < text.length) {
      var end = (start + chunkSize).clamp(0, text.length);
      if (end < text.length) {
        final nl = text.indexOf('\n', end);
        if (nl != -1 && nl - end < 600) {
          end = nl + 1;
        }
      }
      result.add(
        ParsedLocalChapter(
          volumeName: '正文',
          title: '第 $index 节',
          content: text.substring(start, end).trim(),
        ),
      );
      start = end;
      index++;
    }
    return result;
  }
}
