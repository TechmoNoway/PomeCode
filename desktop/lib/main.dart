import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'simulator_viewer.dart';

const accent = Color(0xffdef680);
const muted = Color(0xffaab3a9);
const border = Color(0xff303632);

void main(List<String> args) {
  runApp(
    args.length == 3 &&
            args.first == '--simulator-window' &&
            args[1].startsWith('--device=')
        ? PomeCode(
            simulatorDevice: args[1].substring('--device='.length),
            simulatorTitle: args[2],
          )
        : const PomeCode(),
  );
}

class PomeCode extends StatelessWidget {
  const PomeCode({super.key, this.simulatorDevice, this.simulatorTitle});

  final String? simulatorDevice;
  final String? simulatorTitle;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PomeCode',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        surface: const Color(0xff171c19),
      ).copyWith(primary: accent, onPrimary: const Color(0xff18200a)),
      scaffoldBackgroundColor: const Color(0xff101411),
      fontFamily: 'Segoe UI',
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(),
      ),
    ),
    home: simulatorDevice == null
        ? const Workspace()
        : SimulatorViewer(
            device: simulatorDevice!,
            title: simulatorTitle ?? 'iPhone Simulator',
          ),
  );
}

typedef Device = ({String id, String name, String runtime, String state});

class Workspace extends StatefulWidget {
  const Workspace({super.key});

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  static const _picker = MethodChannel('pomecode/folder');
  final _source = TextEditingController();
  final _target = TextEditingController();
  final _scheme = TextEditingController();
  final _scroll = ScrollController();
  final _logs = <String>[];
  List<Device> _devices = [];
  String? _device;
  String? _lastRunDevice;
  String? _lastRunDeviceName;
  String _vm = 'macOS VM';
  String _vmState = 'Unknown';
  String _status = 'Ready';
  bool _busy = false;
  bool _failed = false;
  bool _flutter = true;
  bool _scrollPending = false;

  @override
  void initState() {
    super.initState();
    _refreshVM();
  }

  @override
  void dispose() {
    _source.dispose();
    _target.dispose();
    _scheme.dispose();
    _scroll.dispose();
    super.dispose();
  }

  File _cli() => locatePomeCLI();

  Future<void> _refreshVM() async {
    try {
      final cli = _cli();
      final result = await Process.run(cli.path, [
        'vm',
        'status',
      ], workingDirectory: cli.parent.path);
      if (result.exitCode != 0 || !mounted) return;
      final vm = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      setState(() {
        _vm = vm['name'] as String;
        _vmState = vm['state'] as String;
      });
    } catch (_) {
      // An action that needs the CLI surfaces the startup error.
    }
  }

  Future<void> _chooseProject() async {
    try {
      final path = await _picker.invokeMethod<String>('choose');
      if (path == null || !mounted) return;
      final flutter = File('$path\\pubspec.yaml').existsSync();
      final targets = flutter
          ? <String>[]
          : Directory(path)
                .listSync(followLinks: false)
                .whereType<Directory>()
                .map((entry) => entry.path.split('\\').last)
                .where(
                  (name) =>
                      name.endsWith('.xcworkspace') ||
                      name.endsWith('.xcodeproj'),
                )
                .toList();
      final workspaces = targets.where((name) => name.endsWith('.xcworkspace'));
      final target = workspaces.length == 1
          ? workspaces.single
          : targets.length == 1
          ? targets.single
          : '';
      setState(() {
        _source.text = path;
        _flutter = flutter;
        _target.text = target;
        _scheme.text = target.isEmpty
            ? ''
            : target.substring(0, target.lastIndexOf('.'));
        _failed = false;
        _status = 'Project selected.';
      });
    } catch (error) {
      _error('$error');
    }
  }

  void _error(String message) {
    if (!mounted) return;
    setState(() {
      _failed = true;
      _status = message;
    });
  }

  Future<void> _action(
    List<String> args,
    String pending,
    String Function(String) onSuccess,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
      _status = pending;
      _logs.clear();
    });
    try {
      final cli = _cli();
      final process = await Process.start(cli.path, [
        '--events',
        ...args,
      ], workingDirectory: cli.parent.path);
      final output = process.stdout.transform(utf8.decoder).join();
      final logs = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach(_readLine);
      final code = await process.exitCode;
      final result = await output;
      await logs;
      if (!mounted) return;
      if (code != 0) {
        final errors = _logs.where((line) => line.startsWith('pome:'));
        _error(errors.isNotEmpty ? errors.last : 'Command exited with $code.');
      } else {
        setState(() => _status = onSuccess(result));
      }
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refreshVM();
      }
    }
  }

  void _readLine(String line) {
    if (!mounted) return;
    if (line.startsWith('@pome ')) {
      try {
        final event = jsonDecode(line.substring(6));
        if (event is Map<String, dynamic> && event['message'] is String) {
          setState(() => _status = event['message'] as String);
          return;
        }
      } on FormatException {
        // Keep malformed progress records in the build log.
      }
    }
    setState(() {
      if (_logs.length == 500) _logs.removeAt(0);
      _logs.add(line);
    });
    if (_scrollPending) return;
    _scrollPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollPending = false;
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _findDevices() {
    _action(['devices'], 'Finding iPhone simulators…', (output) {
      _devices = (jsonDecode(output) as List<dynamic>).map((item) {
        final device = item as Map<String, dynamic>;
        return (
          id: device['udid'] as String,
          name: device['name'] as String,
          runtime: (device['runtime'] as String)
              .split('.')
              .last
              .replaceFirst('iOS-', 'iOS ')
              .replaceAll('-', '.'),
          state: device['state'] as String,
        );
      }).toList();
      if (!_devices.any((device) => device.id == _device)) {
        final booted = _devices.where((device) => device.state == 'Booted');
        _device = booted.length == 1
            ? booted.single.id
            : _devices.length == 1
            ? _devices.single.id
            : null;
      }
      return _devices.isEmpty
          ? 'Add an iPhone simulator in Xcode.'
          : 'Choose an iPhone simulator.';
    });
  }

  void _run() {
    final source = _source.text.trim();
    final target = _target.text.trim();
    final scheme = _scheme.text.trim();
    if (source.isEmpty || !Directory(source).existsSync()) {
      _error('Choose an existing project folder.');
      return;
    }
    if (!_flutter &&
        (!(target.endsWith('.xcodeproj') || target.endsWith('.xcworkspace')) ||
            scheme.isEmpty)) {
      _error('Enter an Xcode project or workspace and its shared scheme.');
      return;
    }
    _action(
      [
        'run',
        '--source',
        source,
        if (_flutter) '--flutter',
        if (!_flutter) ...[
          target.endsWith('.xcworkspace') ? '--workspace' : '--project',
          target,
          '--scheme',
          scheme,
        ],
        if (_device != null) ...['--device', _device!],
      ],
      'Preparing project…',
      (output) {
        final result = jsonDecode(output) as Map<String, dynamic>;
        final device = result['device'] as Map<String, dynamic>;
        _lastRunDevice = device['udid'] as String?;
        _lastRunDeviceName = device['name'] as String?;
        return 'Opened ${result['bundleId']} on ${device['name']}.';
      },
    );
  }

  Future<void> _openSimulatorWindow() async {
    final device = _device ?? _lastRunDevice ?? '';
    final name = _devices
        .where((candidate) => candidate.id == device)
        .firstOrNull
        ?.name;
    final title = name ?? (_device == null ? _lastRunDeviceName : null);
    try {
      final executable = File(Platform.resolvedExecutable);
      await Process.start(
        executable.path,
        ['--simulator-window', '--device=$device', title ?? 'iPhone Simulator'],
        workingDirectory: executable.parent.path,
        mode: ProcessStartMode.detached,
      );
    } on ProcessException catch (error) {
      if (mounted) _error('Could not open Simulator window: ${error.message}');
    }
  }

  Widget _panel(Widget child) => Container(
    decoration: BoxDecoration(
      color: const Color(0xff171c19),
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );

  Widget _project() => _panel(
    ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Project', style: _heading),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _source,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Project folder'),
              ),
            ),
            IconButton(
              tooltip: 'Browse project folders',
              onPressed: _busy ? null : _chooseProject,
              icon: const Icon(Icons.folder_open_outlined),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Flutter')),
            ButtonSegment(value: false, label: Text('Xcode')),
          ],
          selected: {_flutter},
          onSelectionChanged: _busy
              ? null
              : (value) => setState(() => _flutter = value.single),
        ),
        if (!_flutter) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _target,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Project or workspace path',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _scheme,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Shared scheme'),
          ),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Divider(height: 1, color: border),
        ),
        const Text('iPhone Simulator', style: _heading),
        const SizedBox(height: 10),
        DropdownButton<String>(
          value: _device,
          isExpanded: true,
          hint: const Text('Automatic device selection'),
          items: _devices
              .map(
                (device) => DropdownMenuItem(
                  value: device.id,
                  child: Text(
                    '${device.name} · ${device.runtime} · ${device.id.substring(0, 4)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _busy ? null : (value) => setState(() => _device = value),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : _findDevices,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh devices'),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _run,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Run on iPhone'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _openSimulatorWindow,
          icon: const Icon(Icons.phone_iphone, size: 18),
          label: const Text('Open Simulator Window'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _action(
                  ['xcode'],
                  'Opening Xcode…',
                  (_) => 'Xcode opened.',
                ),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Open Xcode'),
        ),
      ],
    ),
  );

  Widget _output() => _panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
          child: Row(
            children: [
              const Icon(Icons.terminal, color: muted, size: 20),
              const SizedBox(width: 10),
              const Text('Build output', style: _heading),
              const Spacer(),
              IconButton(
                tooltip: 'Copy build output',
                onPressed: _logs.isEmpty
                    ? null
                    : () => Clipboard.setData(
                        ClipboardData(text: _logs.join('\n')),
                      ),
                icon: const Icon(Icons.content_copy_outlined, size: 18),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: border),
        Expanded(
          child: ColoredBox(
            color: const Color(0xff111612),
            child: _logs.isEmpty
                ? const Center(
                    child: Text(
                      'Build logs will appear here.',
                      style: TextStyle(color: muted),
                    ),
                  )
                : Scrollbar(
                    controller: _scroll,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.all(20),
                      child: SelectableText(
                        _logs.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        const Divider(height: 1, color: border),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                _failed ? Icons.error_outline : Icons.circle,
                size: _failed ? 18 : 8,
                color: _failed ? Theme.of(context).colorScheme.error : accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_status, style: const TextStyle(color: muted)),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.code_rounded, color: Color(0xff18200a)),
              ),
              const SizedBox(width: 12),
              const Text(
                'PomeCode',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Icon(
                Icons.circle,
                size: 8,
                color: _vmState == 'running' ? accent : muted,
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: Text(
                  '$_vm · $_vmState',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 640) {
                  return Column(
                    children: [
                      Expanded(child: _project()),
                      const SizedBox(height: 12),
                      Expanded(child: _output()),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 336, child: _project()),
                    const SizedBox(width: 16),
                    Expanded(child: _output()),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

const _heading = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
