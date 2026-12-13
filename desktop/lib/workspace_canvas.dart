import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'pome_cli.dart';
import 'project_editor.dart';
import 'simulator_viewer.dart';

class WorkspaceCanvas extends StatefulWidget {
  const WorkspaceCanvas({
    super.key,
    required this.root,
    required this.editor,
    required this.device,
    required this.deviceLabel,
  });
  final String root;
  final String? device;
  final String deviceLabel;
  final ProjectEditorController editor;
  @override
  State<WorkspaceCanvas> createState() => _WorkspaceCanvasState();
}

class _WorkspaceCanvasState extends State<WorkspaceCanvas> {
  Timer? _timer;
  bool _live = false;
  bool _building = false;
  String? _path, _source, _streamDevice, _error;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    widget.editor.addListener(_selection);
    _selection();
  }

  @override
  void didUpdateWidget(WorkspaceCanvas old) {
    super.didUpdateWidget(old);
    if (old.device != widget.device) {
      _streamDevice = null;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.editor.removeListener(_selection);
    super.dispose();
  }

  void _selection() {
    final path = widget.editor.selectedPath;
    final text = path != null && path.endsWith('.swift')
        ? widget.editor.openText(path)
        : null;
    if (_path == path && _source == text) return;
    if (_path != path) {
      _live = false;
      _streamDevice = null;
      _error = null;
    }
    _path = path;
    _source = text;
    _schedule();
  }

  void _schedule() {
    _revision++;
    _timer?.cancel();
    if (_live && !_building && _source != null) {
      _timer = Timer(const Duration(milliseconds: 850), _compile);
    }
    setState(() {});
  }

  Future<void> _compile() async {
    final text = _source, path = _path;
    if (_building || text == null || path == null) return;
    final revision = _revision;
    setState(() {
      _building = true;
      _error = null;
    });
    try {
      final cli = locatePomeCLI();
      final process = await Process.start(
        cli.path,
        pomeArguments([
          'preview',
          '--stdin',
          '--file',
          File.fromUri(Directory(widget.root).uri.resolveUri(Uri(path: path)))
              .path,
          if (widget.device case final device?) ...['--device', device],
        ]),
        workingDirectory: cli.parent.path,
      );
      final output = process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final diagnostics = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      process.stdin.add(utf8.encode(text));
      await process.stdin.close();
      final (code, result, log) = await (
        process.exitCode,
        output,
        diagnostics,
      ).wait;
      if (!mounted || revision != _revision) return;
      if (code != 0) {
        _error = log.trim().isEmpty ? 'Preview build failed.' : log.trim();
      } else {
        final value = jsonDecode(result) as Map<String, dynamic>;
        _streamDevice = value['device']['udid'] as String;
      }
    } catch (e) {
      if (mounted && revision == _revision) _error = '$e';
    } finally {
      if (mounted) {
        setState(() => _building = false);
        if (revision != _revision && _live) _schedule();
      }
    }
  }

  void _toggleLive() {
    _live = !_live;
    _error = null;
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    final swift = _source != null;
    final colors = GlassPalette.of(context);
    final playing = _live && (!swift || _streamDevice != null);
    return Column(
      children: [
        SizedBox(
          height: 36,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(Icons.phone_iphone_outlined, size: 15, color: colors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.deviceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ),
              if (_live)
                IconButton(
                  tooltip: context.tr('Pause previews'),
                  onPressed: _toggleLive,
                  icon: const Icon(Icons.pause, size: 16),
                ),
            ],
          ),
        ),
        if (_building) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _error != null
              ? ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        _live = false;
                        _toggleLive();
                      },
                      icon: const Icon(Icons.refresh, size: 16),
                      label: Text(context.tr('Resume previews')),
                    ),
                    SelectableText(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'Consolas',
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                )
              : playing
              ? SimulatorViewer(
                  key: ValueKey(_streamDevice ?? widget.device),
                  device: _streamDevice ?? widget.device ?? '',
                  embedded: true,
                )
              : CustomPaint(
                  painter: _PreviewGrid(colors.muted.withValues(alpha: .13)),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: AspectRatio(
                        aspectRatio: .49,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: colors.hairline,
                              width: 2,
                            ),
                            color: colors.surface,
                          ),
                          child: Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    swift
                                        ? Icons.code_rounded
                                        : Icons.phone_iphone_outlined,
                                    size: 26,
                                    color: colors.muted,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    context.tr(
                                      _live
                                          ? 'Building preview…'
                                          : swift
                                          ? 'Preview paused'
                                          : 'Open a Swift file to preview it.',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                  if (!_live)
                                    TextButton(
                                      onPressed: _toggleLive,
                                      child: Text(
                                        context.tr(
                                          swift
                                              ? 'Resume previews'
                                              : 'Show simulator',
                                        ),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        if (swift)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Text(
              _path!.split('/').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.muted),
            ),
          ),
      ],
    );
  }
}

class _PreviewGrid extends CustomPainter {
  const _PreviewGrid(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (double y = 9; y < size.height; y += 18) {
      for (double x = 9; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), .8, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PreviewGrid old) => old.color != color;
}
