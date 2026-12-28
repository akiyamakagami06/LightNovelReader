import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'txt_parser.dart';

class EpubParser {
  static ParsedLocalBook parse({
    required String fileName,
    required Uint8List bytes,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final entries = <String, ArchiveFile>{
      for (final file in archive)
        if (file.isFile) _normalizeZipPath(file.name): file,
    };

    final opfPath = _findOpfPath(entries);
    if (opfPath == null) {
      throw const FormatException('无法在 EPUB 中找到内容清单（OPF）');
    }
    final opfFile = entries[opfPath];
    if (opfFile == null) {
      throw const FormatException('EPUB 内容清单文件缺失');
    }

    final opfDir = p.posix.dirname(opfPath);
    final opfXml = XmlDocument.parse(
      utf8.decode(_fileBytes(opfFile), allowMalformed: true),
    );

    final fallbackTitle = fileName
        .replaceFirst(RegExp(r'\.epub$', caseSensitive: false), '')
        .trim();
    final title = _firstText(opfXml, 'title') ??
        (fallbackTitle.isEmpty ? '未命名 EPUB' : fallbackTitle);
    final author = _firstText(opfXml, 'creator') ?? '';
    final intro = _firstText(opfXml, 'description') ?? '';

    final manifest = <String, ({String href, String mediaType, String properties})>{};
    for (final item in opfXml.findAllElements('item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = (
        href: _resolveRelative(opfDir, Uri.decodeFull(href)),
        mediaType: item.getAttribute('media-type') ?? '',
        properties: item.getAttribute('properties') ?? '',
      );
    }

    final tocTitles = _extractTocTitles(entries, opfXml, manifest);
    final (coverBytes, coverExt) = _extractCover(entries, opfXml, manifest);

    final chapters = <ParsedLocalChapter>[];
    final illustrations = <String, Uint8List>{};
    var chapterOrder = 0;

    for (final itemref in opfXml.findAllElements('itemref')) {
      final idref = itemref.getAttribute('idref');
      if (idref == null) continue;
      final item = manifest[idref];
      if (item == null) continue;
      final htmlFile = entries[item.href];
      if (htmlFile == null) continue;

      final rawHtml = utf8.decode(_fileBytes(htmlFile), allowMalformed: true);
      final doc = html_parser.parse(rawHtml);
      final htmlDir = p.posix.dirname(item.href);
      final body = _extractReadableContent(
        doc,
        htmlDir: htmlDir,
        entries: entries,
        illustrations: illustrations,
      );
      if (body.isEmpty) continue;

      chapterOrder++;
      final heading = _extractHeading(doc);
      final chapterTitle = tocTitles[item.href] ??
          heading ??
          '第 $chapterOrder 章';
      chapters.add(
        ParsedLocalChapter(
          volumeName: title,
          title: chapterTitle,
          content: body,
        ),
      );
    }

    return ParsedLocalBook(
      title: title,
      author: author,
      intro: intro,
      coverBytes: coverBytes,
      coverExtension: coverExt,
      chapters: chapters,
      illustrations: illustrations,
    );
  }

  static String _normalizeZipPath(String raw) =>
      p.posix.normalize(raw.replaceAll('\\', '/')).replaceFirst(RegExp(r'^/+'), '');

  static String _resolveRelative(String baseDir, String href) {
    final cleanHref = href.split('#').first;
    if (baseDir == '.' || baseDir.isEmpty) {
      return _normalizeZipPath(cleanHref);
    }
    return _normalizeZipPath(p.posix.join(baseDir, cleanHref));
  }

  static Uint8List _fileBytes(ArchiveFile file) => file.content;

  static String? _findOpfPath(Map<String, ArchiveFile> entries) {
    final container = entries['META-INF/container.xml'];
    if (container != null) {
      final doc = XmlDocument.parse(
        utf8.decode(_fileBytes(container), allowMalformed: true),
      );
      for (final rootfile in doc.findAllElements('rootfile')) {
        final fullPath = rootfile.getAttribute('full-path');
        if (fullPath != null && fullPath.isNotEmpty) {
          return _normalizeZipPath(fullPath);
        }
      }
    }
    for (final key in entries.keys) {
      if (key.toLowerCase().endsWith('.opf')) return key;
    }
    return null;
  }

  static String? _firstText(XmlDocument doc, String localName) {
    for (final el in doc.descendants.whereType<XmlElement>()) {
      if (el.name.local == localName) {
        final text = el.innerText.trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
  }

  static Map<String, String> _extractTocTitles(
    Map<String, ArchiveFile> entries,
    XmlDocument opfXml,
    Map<String, ({String href, String mediaType, String properties})> manifest,
  ) {
    final result = <String, String>{};
    // Try EPUB 2 NCX first
    final ncxItem = manifest.values.where(
      (m) => m.mediaType == 'application/x-dtbncx+xml' || m.href.endsWith('.ncx'),
    );
    if (ncxItem.isNotEmpty) {
      final ncxPath = ncxItem.first.href;
      final ncxFile = entries[ncxPath];
      if (ncxFile != null) {
        final ncxDir = p.posix.dirname(ncxPath);
        final ncxDoc = XmlDocument.parse(
          utf8.decode(_fileBytes(ncxFile), allowMalformed: true),
        );
        for (final navPoint in ncxDoc.findAllElements('navPoint')) {
          final label = navPoint.findAllElements('text').firstOrNull?.innerText.trim();
          final src = navPoint.findAllElements('content').firstOrNull?.getAttribute('src');
          if (label != null && label.isNotEmpty && src != null && src.isNotEmpty) {
            final resolved = _resolveRelative(ncxDir, Uri.decodeFull(src));
            result.putIfAbsent(resolved, () => label);
          }
        }
      }
    }
    return result;
  }

  static (Uint8List?, String) _extractCover(
    Map<String, ArchiveFile> entries,
    XmlDocument opfXml,
    Map<String, ({String href, String mediaType, String properties})> manifest,
  ) {
    String? coverId;
    for (final meta in opfXml.findAllElements('meta')) {
      if (meta.getAttribute('name') == 'cover') {
        coverId = meta.getAttribute('content');
        break;
      }
    }
    var item = coverId != null ? manifest[coverId] : null;
    item ??= manifest.values
        .where((m) => m.properties.split(' ').contains('cover-image'))
        .firstOrNull;
    if (item == null) return (null, '.jpg');
    final file = entries[item.href];
    if (file == null) return (null, '.jpg');
    final ext = p.posix.extension(item.href).toLowerCase();
    return (_fileBytes(file), ext.isEmpty ? '.jpg' : ext);
  }

  static String? _extractHeading(dom.Document doc) {
    for (final tag in ['h1', 'h2', 'h3', 'title']) {
      final text = doc.querySelector(tag)?.text.trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  static String _extractReadableContent(
    dom.Document doc, {
    required String htmlDir,
    required Map<String, ArchiveFile> entries,
    required Map<String, Uint8List> illustrations,
  }) {
    final body = doc.body;
    if (body == null) return '';

    final lines = <String>[];

    void walk(dom.Node node) {
      if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'script' || tag == 'style') return;
        if (tag == 'img' || tag == 'image') {
          final src = node.attributes['src'] ??
              node.attributes['xlink:href'] ??
              node.attributes['href'];
          if (src != null && src.trim().isNotEmpty) {
            final resolved = _resolveRelative(htmlDir, Uri.decodeFull(src.trim()));
            final file = entries[resolved];
            if (file != null) {
              illustrations.putIfAbsent(resolved, () => _fileBytes(file));
              lines.add('[IMG:$resolved]');
            }
          }
          return;
        }
        if (const {'p', 'div', 'h1', 'h2', 'h3', 'h4', 'li', 'blockquote'}.contains(tag)) {
          final hasImages = node.querySelector('img, image') != null;
          if (hasImages) {
            for (final child in node.nodes) {
              walk(child);
            }
          } else {
            final text = node.text.trim();
            if (text.isNotEmpty) lines.add(text);
          }
          return;
        }
        for (final child in node.nodes) {
          walk(child);
        }
      } else if (node is dom.Text) {
        final text = node.text.trim();
        if (text.isNotEmpty) lines.add(text);
      }
    }

    for (final child in body.nodes) {
      walk(child);
    }
    return lines.join('\n\n').trim();
  }
}
