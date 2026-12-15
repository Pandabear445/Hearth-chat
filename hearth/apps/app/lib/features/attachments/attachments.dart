// Attachments in a message (M4 spec M8, M13): pictures in a grid (thumbnail first, blurred when marked spoiler),
// other files as cards with Download, the full-screen viewer, and the composer's chips for files picked to send.
// Bytes come only from MessagesService.files, which fetches only addresses clean_payload kept, from this server.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/messages/files.dart';
import '../../core/messages/models.dart';
import '../../core/messages/service.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/toaster.dart';

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// The files of one message: pictures first (a grid), then the rest (cards).
class MessageFiles extends StatelessWidget {
  const MessageFiles({super.key, required this.files, this.pending = false});
  final List<FileRef> files;

  /// Not sent yet: names and sizes only (no address to fetch).
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final images = [
      for (final f in files)
        if (f.isImage && !pending) f,
    ];
    final others = [
      for (final f in files)
        if (!f.isImage || pending) f,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (images.isNotEmpty) _ImageGrid(images: images),
          for (final f in others) ...[const SizedBox(height: 6), FileCard(file: f, pending: pending)],
        ],
      ),
    );
  }
}

class _ImageGrid extends StatelessWidget {
  const _ImageGrid({required this.images});
  final List<FileRef> images;

  @override
  Widget build(BuildContext context) {
    final one = images.length == 1;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (var i = 0; i < images.length; i++)
            _ImageTile(
              file: images[i],
              size: one ? _fit(images[i]) : const Size(130, 130),
              onOpen: () => openViewer(context, images, i),
            ),
        ],
      ),
    );
  }

  static Size _fit(FileRef f) {
    final w = (f.w ?? 320).toDouble(), h = (f.h ?? 240).toDouble();
    final k = [400 / w, 300 / h, 1.0].reduce((a, b) => a < b ? a : b);
    return Size((w * k).clamp(60, 400), (h * k).clamp(60, 300));
  }
}

class _ImageTile extends StatefulWidget {
  const _ImageTile({required this.file, required this.size, required this.onOpen});
  final FileRef file;
  final Size size;
  final VoidCallback onOpen;

  @override
  State<_ImageTile> createState() => _ImageTileState();
}

class _ImageTileState extends State<_ImageTile> {
  Future<Uint8List>? _bytes;
  bool _revealed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bytes ??= SessionScope.of(context).service<MessagesService>().files.openThumb(widget.file);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final f = widget.file;
    final veiled = f.spoiler && !_revealed;
    return Semantics(
      button: true,
      image: true,
      label: veiled ? 'Spoiler picture, tap to show' : (f.alt?.isNotEmpty == true ? f.alt : f.name),
      child: GestureDetector(
        onTap: veiled ? () => setState(() => _revealed = true) : widget.onOpen,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Sizes.rMd),
          child: Container(
            width: widget.size.width,
            height: widget.size.height,
            color: t.s3,
            child: FutureBuilder<Uint8List>(
              future: _bytes,
              builder: (context, snap) {
                final Widget pic = snap.hasData
                    ? Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true)
                    : snap.hasError
                    ? Center(
                        child: Icon(CindrlyIcons.error, color: t.muted, semanticLabel: 'Couldn’t load'),
                      )
                    : const SizedBox.shrink();
                if (!veiled) return pic;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: pic),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: t.scrim, borderRadius: BorderRadius.circular(99)),
                        child: Text('SPOILER', style: CindrlyText(t).badge),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class FileCard extends StatefulWidget {
  const FileCard({super.key, required this.file, this.pending = false});
  final FileRef file;
  final bool pending;

  @override
  State<FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<FileCard> {
  double? _progress;

  Future<void> _download() async {
    final s = SessionScope.of(context);
    final toaster = Toaster.maybeOf(context);
    setState(() => _progress = 0);
    try {
      final bytes = await s.service<MessagesService>().files.openFile(
        widget.file,
        onProgress: (p) => mounted ? setState(() => _progress = p) : null,
      );
      final loc = await getSaveLocation(suggestedName: widget.file.name);
      if (loc != null) {
        await File(loc.path).writeAsBytes(bytes);
        toaster?.show('Saved.', kind: ToastKind.success);
      }
    } catch (e) {
      toaster?.error(describe(e));
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    final f = widget.file;
    return Container(
      constraints: const BoxConstraints(maxWidth: 400),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: t.s1,
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(Sizes.rMd),
      ),
      child: Row(
        children: [
          Icon(f.isAudio ? Icons.audio_file_outlined : Icons.insert_drive_file_outlined, color: t.accentInk, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.name.isEmpty ? 'File' : f.name,
                  style: text.label.copyWith(color: t.text),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(fileSize(f.size), style: text.meta),
                if (_progress != null) ...[
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: _progress == 0 ? null : _progress, minHeight: 3),
                ],
              ],
            ),
          ),
          if (!widget.pending)
            IconBtn(
              icon: Icons.download_outlined,
              label: 'Download ${f.name}',
              onPressed: _progress == null ? _download : null,
            ),
        ],
      ),
    );
  }
}

/// M13: full screen, zoom, swipe or arrow keys between the message's pictures, Save, alt text, Escape to close.
Future<void> openViewer(BuildContext context, List<FileRef> images, int index) {
  final s = SessionScope.of(context);
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (_, _, _) => SessionScope(
        session: s,
        child: ImageViewer(images: images, index: index),
      ),
    ),
  );
}

class ImageViewer extends StatefulWidget {
  const ImageViewer({super.key, required this.images, this.index = 0});
  final List<FileRef> images;
  final int index;

  @override
  State<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<ImageViewer> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _i = widget.index;
  final _focus = FocusNode();

  @override
  void dispose() {
    _pages.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int d) {
    final n = (_i + d).clamp(0, widget.images.length - 1);
    if (n != _i) _pages.animateToPage(n, duration: Motion.dur2, curve: Motion.ease);
  }

  Future<void> _save() async {
    final f = widget.images[_i];
    final toaster = Toaster.maybeOf(context);
    try {
      final bytes = await SessionScope.of(context).service<MessagesService>().files.openFile(f);
      final loc = await getSaveLocation(suggestedName: f.name);
      if (loc == null) return;
      await File(loc.path).writeAsBytes(bytes);
      toaster?.show('Saved.', kind: ToastKind.success);
    } catch (e) {
      toaster?.error(describe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.images[_i];
    const white = Color(0xFFFFFFFF);
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).maybePop();
        } else if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _go(-1);
        } else if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          _go(1);
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Material(
        color: const Color(0xF0000000),
        child: SafeArea(
          child: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: widget.images.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (context, i) => _ViewerPage(file: widget.images[i]),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  children: [
                    IconBtn(icon: Icons.download_outlined, label: 'Save', color: white, onPressed: _save),
                    IconBtn(
                      icon: CindrlyIcons.close,
                      label: 'Close',
                      color: white,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              if (f.alt?.isNotEmpty == true)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Text(
                    f.alt!,
                    textAlign: TextAlign.center,
                    style: CindrlyText(context.tokens).small.copyWith(color: white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewerPage extends StatefulWidget {
  const _ViewerPage({required this.file});
  final FileRef file;
  @override
  State<_ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<_ViewerPage> {
  Future<Uint8List>? _bytes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bytes ??= SessionScope.of(context).service<MessagesService>().files.openFile(widget.file);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(
          child: Text(describe(snap.error!), style: const TextStyle(color: Color(0xFFFFFFFF))),
        );
      }
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      return InteractiveViewer(
        maxScale: 6,
        child: Center(
          child: Semantics(
            image: true,
            label: widget.file.alt?.isNotEmpty == true ? widget.file.alt : widget.file.name,
            child: Image.memory(snap.data!),
          ),
        ),
      );
    },
  );
}

// -------------------------------------------------------------------------------------------- composer chips

/// Opens the system file picker (several files).
Future<List<PickedFile>> pickFiles() async {
  final files = await openFiles();
  return [for (final f in files) await pickedFrom(f)];
}

Future<PickedFile> pickedFrom(XFile f) async =>
    PickedFile(name: f.name, type: f.mimeType ?? mimeOf(f.name), bytes: await f.readAsBytes());

/// A type from the extension when the platform gives none (the web sends what the browser says).
String mimeOf(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'svg' => 'image/svg+xml',
    'pdf' => 'application/pdf',
    'txt' => 'text/plain',
    'mp3' => 'audio/mpeg',
    'ogg' => 'audio/ogg',
    'm4a' => 'audio/mp4',
    'mp4' => 'video/mp4',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}

/// The files waiting in the composer, each with alt text and a spoiler switch.
class PickedChips extends StatelessWidget {
  const PickedChips({super.key, required this.files, required this.onChanged});
  final List<PickedFile> files;
  final ValueChanged<List<PickedFile>> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final text = CindrlyText(t);
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        itemCount: files.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final f = files[i];
          return Container(
            key: Key('picked-$i'),
            width: 220,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: t.s1,
              border: Border.all(color: t.line),
              borderRadius: BorderRadius.circular(Sizes.rMd),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(Sizes.rXs),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: f.isImage
                        ? Image.memory(f.bytes, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
                        : Icon(Icons.insert_drive_file_outlined, color: t.accentInk),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.name,
                        style: text.label.copyWith(color: t.text),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${fileSize(f.bytes.length)}${f.spoiler ? ' · spoiler' : ''}${f.alt.isNotEmpty ? ' · alt' : ''}',
                        style: text.meta,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (f.keepsMetadata)
                        Tooltip(
                          message:
                              'This photo format can’t be cleaned here, so it is sent as a file with its location '
                              'and camera details. Save it as JPEG first to remove them.',
                          child: Text(
                            'Keeps location and camera details',
                            key: Key('picked-$i-metadata'),
                            style: text.meta.copyWith(color: t.danger),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'File options',
                  icon: Icon(CindrlyIcons.more, color: t.text2, size: 18),
                  onSelected: (v) async {
                    if (v == 'remove') {
                      onChanged([...files]..removeAt(i));
                    } else if (v == 'spoiler') {
                      f.spoiler = !f.spoiler;
                      onChanged([...files]);
                    } else if (v == 'alt') {
                      final alt = await _askAlt(context, f.alt);
                      if (alt != null) {
                        f.alt = alt;
                        onChanged([...files]);
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    if (f.isImage) const PopupMenuItem(value: 'alt', child: Text('Alt text')),
                    PopupMenuItem(value: 'spoiler', child: Text(f.spoiler ? 'Not a spoiler' : 'Mark as spoiler')),
                    const PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static Future<String?> _askAlt(BuildContext context, String now) async {
    final c = TextEditingController(text: now);
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Alt text'),
        content: TextField(controller: c, maxLength: 1000, autofocus: true, maxLines: 3),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    return r;
  }
}
