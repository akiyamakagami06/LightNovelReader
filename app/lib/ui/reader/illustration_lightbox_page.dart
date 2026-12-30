import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../data/source/book_source_engine.dart';

class IllustrationEntry {
  const IllustrationEntry({
    required this.token,
    this.localFile,
    this.preloadedBytes,
  });

  final String token;
  final File? localFile;
  final Uint8List? preloadedBytes;
}

/// Full-screen Artbook-style illustration lightbox supporting pinch-to-zoom,
/// swiping across all illustrations in the chapter, thumbnail strip, and saving
/// original image bytes on both Android and iOS.
class IllustrationLightboxPage extends StatefulWidget {
  const IllustrationLightboxPage({
    super.key,
    required this.title,
    required this.entries,
    this.initialIndex = 0,
    this.sourceEngine,
    this.sourceId,
  });

  final String title;
  final List<IllustrationEntry> entries;
  final int initialIndex;
  final BookSourceEngine? sourceEngine;
  final String? sourceId;

  @override
  State<IllustrationLightboxPage> createState() =>
      _IllustrationLightboxPageState();
}

class _IllustrationLightboxPageState extends State<IllustrationLightboxPage> {
  late final PageController _pageController;
  final Map<int, Uint8List> _bytesCache = {};
  late int _currentIndex;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(
      0,
      widget.entries.isEmpty ? 0 : widget.entries.length - 1,
    );
    _pageController = PageController(initialPage: _currentIndex);
    for (var i = 0; i < widget.entries.length; i++) {
      final b = widget.entries[i].preloadedBytes;
      if (b != null) _bytesCache[i] = b;
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<Uint8List?> _loadBytes(int index) async {
    if (_bytesCache.containsKey(index)) return _bytesCache[index];
    final entry = widget.entries[index];
    if (entry.localFile != null && await entry.localFile!.exists()) {
      final bytes = await entry.localFile!.readAsBytes();
      _bytesCache[index] = bytes;
      return bytes;
    }
    if ((entry.token.startsWith('http://') ||
            entry.token.startsWith('https://')) &&
        widget.sourceEngine != null) {
      final bytes = await widget.sourceEngine!.fetchIllustrationBytes(
        entry.token,
        sourceId: widget.sourceId,
      );
      if (bytes != null) {
        _bytesCache[index] = bytes;
      }
      return bytes;
    }
    return null;
  }

  Future<void> _saveCurrentImage() async {
    if (_saving || widget.entries.isEmpty) return;
    setState(() => _saving = true);
    try {
      final bytes = await _loadBytes(_currentIndex);
      if (bytes == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('插图尚未加载完成，请稍后再保存')),
        );
        return;
      }
      final entry = widget.entries[_currentIndex];
      var ext = p.posix.extension(entry.token).toLowerCase();
      if (ext.isEmpty || ext.length > 5) ext = '.jpg';
      final fileName =
          'illustration_${DateTime.now().millisecondsSinceEpoch}_${_currentIndex + 1}$ext';

      final savedUri = await FilePicker.saveFile(
        dialogTitle: '保存插图原图',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted) return;
      if (savedUri != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存原图：$fileName')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.entries.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
            Text(
              '插图 ${_currentIndex + 1} / $total（双指可缩放）',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '保存原图',
            onPressed: _saving ? null : _saveCurrentImage,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: total,
              onPageChanged: (i) => setState(() => _currentIndex = i),
              itemBuilder: (context, index) {
                return FutureBuilder<Uint8List?>(
                  future: _loadBytes(index),
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    if (bytes == null) {
                      return Center(
                        child: snapshot.connectionState == ConnectionState.waiting
                            ? const CircularProgressIndicator(color: Colors.white)
                            : const Text(
                                '插图加载失败',
                                style: TextStyle(color: Colors.white70),
                              ),
                      );
                    }
                    return Center(
                      child: InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 5.0,
                        child: Image.memory(bytes, fit: BoxFit.contain),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (total > 1)
            SafeArea(
              top: false,
              child: Container(
                height: 68,
                padding: const EdgeInsets.symmetric(vertical: 8),
                color: Colors.black87,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: total,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final selected = idx == _currentIndex;
                    return GestureDetector(
                      onTap: () => _pageController.animateToPage(
                        idx,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      ),
                      child: Container(
                        width: 44,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: selected ? Colors.white : Colors.white24,
                            width: selected ? 2 : 1,
                          ),
                          color: Colors.white10,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            color: selected ? Colors.white : Colors.white60,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
