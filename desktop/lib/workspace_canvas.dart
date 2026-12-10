import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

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
  });
  final String root;
  final String? device;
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

  @override
  Widget build(BuildContext context) {
    final swift = _source != null;
    return Column(
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              const SizedBox(width: 7),
              const Icon(Icons.push_pin_outlined, size: 13),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  swift ? _path!.split('/').last : context.tr('Simulator'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              if (swift)
                IconButton(
                  tooltip: context.tr(
                    _live ? 'Pause previews' : 'Resume previews',
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () {
                    setState(() => _live = !_live);
                    _schedule();
                  },
                  icon: Icon(_live ? Icons.pause : Icons.play_arrow, size: 16),
                ),
            ],
          ),
        ),
        if (_building) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _error != null
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(10),
                  child: SelectableText(
                    _error!,
                    style: const TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 11,
                    ),
                  ),
                )
              : !swift || (_live && _streamDevice != null)
              ? SimulatorViewer(
                  key: ValueKey(_streamDevice ?? widget.device),
                  device: _streamDevice ?? widget.device ?? '',
                  embedded: true,
                )
              : Center(
                  child: Text(
                    context.tr(
                      _building ? 'Building preview…' : 'Preview paused',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
        ),
      ],
    );
  }
}
