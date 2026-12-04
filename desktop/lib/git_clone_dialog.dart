import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_console.dart';
import 'git_clone.dart';
import 'language.dart';

Future<String?> showGitCloneDialog(BuildContext context) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const _GitCloneDialog(),
);

class _GitCloneDialog extends StatefulWidget {
  const _GitCloneDialog();

  @override
  State<_GitCloneDialog> createState() => _GitCloneDialogState();
}

class _GitCloneDialogState extends State<_GitCloneDialog> {
  final _repository = TextEditingController();
  final _destination = TextEditingController();
  final _folder = TextEditingController();
  GitCloneOperation? _operation;
  bool _pickingFolder = false;
  bool _cloning = false;
  bool _canceling = false;
  bool _customName = false;
  String? _error;
  String _progress = 'Cloning repository…';

  bool get _busy => _pickingFolder || _cloning;
  bool get _canClone =>
      !_busy &&
      _repository.text.trim().isNotEmpty &&
      _destination.text.trim().isNotEmpty &&
      _folder.text.trim().isNotEmpty;

  @override
  void dispose() {
    _operation?.cancel();
    _repository.dispose();
    _destination.dispose();
    _folder.dispose();
    super.dispose();
  }

  void _repositoryChanged(String repository) {
    setState(() {
      if (!_customName) _folder.text = suggestCloneFolder(repository);
      _error = null;
    });
  }

  Future<void> _chooseDestination() async {
    setState(() => _pickingFolder = true);
    try {
      final path = await filePickerChannel.invokeMethod<String>(
        'choose',
        context.tr('Choose a folder for the cloned repository'),
      );
      if (mounted && path != null) {
        _destination.text = path;
        _error = null;
      }
    } catch (_) {
      _error = 'Could not choose the destination folder.';
    } finally {
      if (mounted) setState(() => _pickingFolder = false);
    }
  }

  Future<void> _clone() async {
    if (!_canClone) return;
    setState(() {
      _cloning = true;
      _error = null;
      _progress = 'Cloning repository…';
    });
    try {
      final operation = startGitClone(
        repository: _repository.text.trim(),
        parent: _destination.text.trim(),
        folder: _folder.text.trim(),
        onProgress: (progress) {
          if (mounted && !_canceling) setState(() => _progress = progress);
        },
      );
      _operation = operation;
      final path = await operation.result;
      _operation = null;
      if (mounted) Navigator.of(context).pop(path);
    } on GitCloneException catch (error) {
      if (!mounted) return;
      if (error.cancelled || _canceling) {
        Navigator.of(context).pop();
      } else {
        _error = error.message;
      }
    } catch (_) {
      _error = 'Could not clone the repository.';
    } finally {
      _operation = null;
      if (mounted) {
        setState(() {
          _cloning = false;
          _canceling = false;
        });
      }
    }
  }

  void _cancel() {
    if (!_cloning) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _canceling = true);
    _operation?.cancel();
  }

  Widget _fields(GlassPalette colors) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _repository,
        enabled: !_busy,
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: _repositoryChanged,
        decoration: InputDecoration(
          labelText: context.tr('Repository URL or path'),
        ),
      ),
      const SizedBox(height: 9),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _destination,
              enabled: !_busy,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: context.tr('Destination folder'),
              ),
            ),
          ),
          const SizedBox(width: 7),
          OutlinedButton(
            onPressed: _busy ? null : _chooseDestination,
            child: Text(context.tr('Browse…')),
          ),
        ],
      ),
      const SizedBox(height: 9),
      TextField(
        controller: _folder,
        enabled: !_busy,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _clone(),
        onChanged: (value) => setState(() {
          _customName = value.trim().isNotEmpty;
          _error = null;
        }),
        decoration: InputDecoration(labelText: context.tr('Folder name')),
      ),
      if (_cloning) ...[
        const SizedBox(height: 13),
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 6),
        Semantics(
          liveRegion: true,
          child: Text(
            context.tr(_canceling ? 'Canceling clone…' : _progress),
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ),
      ],
      if (_error case final error?) ...[
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            context.tr(error),
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 13,
            ),
          ),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    return PopScope<String>(
      canPop: !_busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: const BoxConstraints(maxWidth: 480),
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: GlassPanel(
          dialog: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
                child: Text(
                  context.tr('Clone Git Repository'),
                  style: sectionTitle,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _fields(colors),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 15),
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 7,
                  overflowSpacing: 6,
                  children: [
                    TextButton(
                      onPressed: _pickingFolder || _canceling ? null : _cancel,
                      child: Text(
                        context.tr(_cloning ? 'Cancel clone' : 'Cancel'),
                      ),
                    ),
                    FilledButton(
                      onPressed: _canClone ? _clone : null,
                      child: Text(context.tr('Clone')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
