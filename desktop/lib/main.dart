import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_console.dart';
import 'build_log.dart';
import 'desktop_window.dart';
import 'language.dart';
import 'pome_cli.dart';
import 'simulator_viewer.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final simulator =
      args.length == 3 &&
      args.first == '--simulator-window' &&
      args[1].startsWith('--device=');
  final (appearance, language, material, transparency, panelOpacity) = await (
    windowChannel.invokeMethod<String>('getAppearance'),
    windowChannel.invokeMethod<String>('getLanguage'),
    windowChannel.invokeMethod<String>('getMaterial'),
    windowChannel.invokeMethod<int>('getTransparency'),
    windowChannel.invokeMethod<int>('getPanelOpacity'),
  ).wait;
  runApp(
    PomeCode(
      simulatorDevice: simulator ? args[1].substring('--device='.length) : null,
      simulatorTitle: simulator ? args[2] : null,
      initialAppearance: appearanceMode(appearance),
      initialLanguage: appLocale(language),
      initialAcrylic: material != 'solid',
      initialTransparency: transparency,
      initialPanelOpacity: panelOpacity,
    ),
  );
}

class PomeCode extends StatefulWidget {
  const PomeCode({
    super.key,
    this.simulatorDevice,
    this.simulatorTitle,
    this.initialAppearance = ThemeMode.light,
    this.initialLanguage = const Locale('en'),
    this.initialAcrylic = true,
    this.initialTransparency,
    this.initialPanelOpacity,
  });

  final String? simulatorDevice;
  final String? simulatorTitle;
  final ThemeMode initialAppearance;
  final Locale initialLanguage;
  final bool initialAcrylic;
  final int? initialTransparency, initialPanelOpacity;

  @override
  State<PomeCode> createState() => _PomeCodeState();
}

class _PomeCodeState extends State<PomeCode> {
  static final _lightTheme = workspaceTheme(Brightness.light);
  static final _darkTheme = workspaceTheme(Brightness.dark);

  late ThemeMode _appearance;
  late Locale _language;
  late bool _acrylic;
  final _savedLevels = <GlassLevel, int>{};
  final _previewLevels = <GlassLevel, int>{};
  final _navigator = GlobalKey<NavigatorState>();
  bool _maximized = false;
  bool _maximizeHovered = false;

  @override
  void initState() {
    super.initState();
    _appearance = widget.initialAppearance;
    _language = widget.initialLanguage;
    _acrylic = widget.initialAcrylic;
    _savedLevels[GlassLevel.transparency] = GlassLevel.transparency.read(
      widget.initialTransparency,
    );
    _savedLevels[GlassLevel.panelOpacity] = GlassLevel.panelOpacity.read(
      widget.initialPanelOpacity,
    );
    windowChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'appearanceChanged':
          setState(() => _appearance = appearanceMode(call.arguments));
        case 'languageChanged':
          setState(() => _language = appLocale(call.arguments));
        case 'materialChanged':
          setState(() => _acrylic = call.arguments != 'solid');
        case 'transparencyChanged':
          setState(
            () => _savedLevels[GlassLevel.transparency] = GlassLevel
                .transparency
                .read(call.arguments),
          );
        case 'panelOpacityChanged':
          setState(
            () => _savedLevels[GlassLevel.panelOpacity] = GlassLevel
                .panelOpacity
                .read(call.arguments),
          );
        case 'maximizedChanged':
          setState(() => _maximized = call.arguments == true);
        case 'maximizeHovered':
          setState(() => _maximizeHovered = call.arguments == true);
      }
    });
  }

  int _level(GlassLevel level) => _previewLevels[level] ?? _savedLevels[level]!;

  void _previewLevel(GlassLevel level, int value) {
    if (_level(level) != value) setState(() => _previewLevels[level] = value);
  }

  Future<void> _saveLevel(GlassLevel level, int value) async {
    try {
      await windowChannel.invokeMethod<void>(level.method, value);
      if (mounted) setState(() => _savedLevels[level] = value);
    } finally {
      if (mounted && _previewLevels[level] == value) {
        setState(() => _previewLevels.remove(level));
      }
    }
  }

  void _clearPreview() {
    if (_previewLevels.isNotEmpty) setState(_previewLevels.clear);
  }

  @override
  void dispose() {
    windowChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.simulatorDevice;
    return AppearancePreferences(
      mode: _appearance,
      acrylic: _acrylic,
      transparency: _level(GlassLevel.transparency),
      panelOpacity: _level(GlassLevel.panelOpacity),
      previewLevel: _previewLevel,
      saveLevel: _saveLevel,
      clearPreview: _clearPreview,
      child: MaterialApp(
        navigatorKey: _navigator,
        title: 'PomeCode',
        debugShowCheckedModeBanner: false,
        theme: _lightTheme,
        darkTheme: _darkTheme,
        themeMode: _appearance,
        locale: _language,
        supportedLocales: supportedLanguages,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, navigator) => Overlay.wrap(
          child: DesktopWindow(
            navigator: _navigator,
            maximized: _maximized,
            maximizeHovered: _maximizeHovered,
            child: navigator!,
          ),
        ),
        home: device == null
            ? const Workspace()
            : SimulatorViewer(device: device, title: widget.simulatorTitle),
      ),
    );
  }
}

typedef Device = ({String id, String name, String runtime, String state});

class Workspace extends StatefulWidget {
  const Workspace({super.key});

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  final _source = TextEditingController();
  final _target = TextEditingController();
  final _scheme = TextEditingController();
  final _buildLog = BuildLog();
  List<Device> _devices = [];
  String? _device;
  String? _lastRunDevice;
  String? _lastRunDeviceName;
  String _vm = 'macOS VM';
  String _vmState = 'Unknown';
  int? _vmPID;
  Timer? _vmStatusTimer;
  int _vmStatusRequest = 0;
  String _status = 'Ready';
  bool _busy = false;
  bool _stoppingVM = false;
  bool _failed = false;
  bool _flutter = true;

  @override
  void initState() {
    super.initState();
    macOSProfileChanges.addListener(_profileChanged);
    _refreshVM();
  }

  @override
  void dispose() {
    macOSProfileChanges.removeListener(_profileChanged);
    _vmStatusTimer?.cancel();
    _source.dispose();
    _target.dispose();
    _scheme.dispose();
    _buildLog.dispose();
    super.dispose();
  }

  void _profileChanged() {
    setState(() => _vmState = 'Unknown');
    _refreshVM();
  }

  Future<void> _refreshVM() async {
    final request = ++_vmStatusRequest;
    _vmStatusTimer?.cancel();
    File? cli;
    try {
      cli = locatePomeCLI();
      final result = await Process.run(
        cli.path,
        pomeArguments(['vm', 'status']),
        workingDirectory: cli.parent.path,
      );
      if (!mounted || request != _vmStatusRequest) return;
      if (result.exitCode != 0) {
        setState(() => _vmState = 'Unknown');
        return;
      }
      final vm = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      setState(() {
        _vm = vm['name'] as String;
        _vmState = vm['state'] as String;
        _vmPID = vm['pid'] as int?;
      });
    } catch (_) {
      if (mounted && request == _vmStatusRequest) {
        setState(() => _vmState = 'Unknown');
      }
    } finally {
      if (mounted && cli != null && request == _vmStatusRequest) {
        _vmStatusTimer = Timer(const Duration(seconds: 5), () {
          if (!_busy) _refreshVM();
        });
      }
    }
  }

  Future<void> _chooseProject() async {
    try {
      final path = await filePickerChannel.invokeMethod<String>(
        'choose',
        context.tr('Choose a project folder'),
      );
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

  Future<int?> _action(
    List<String> args,
    String pending,
    String Function(String) onSuccess, {
    bool captureBuildOutput = false,
  }) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _failed = false;
      _status = pending;
    });
    if (captureBuildOutput) _buildLog.start();
    try {
      final cli = locatePomeCLI();
      final process = await Process.start(
        cli.path,
        pomeArguments(['--events', ...args]),
        workingDirectory: cli.parent.path,
      );
      final output = process.stdout.transform(utf8.decoder).join();
      String? errorMessage;
      final logs = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
            if (!mounted) return;
            final event = parsePomeOutput(line);
            if (event.progress case final message?) {
              setState(() => _status = message);
            }
            if (event.entry case final entry?) {
              if (entry.message.startsWith('pome:')) {
                errorMessage = entry.message;
              }
              if (captureBuildOutput) _buildLog.append(entry);
            }
          });
      final code = await process.exitCode;
      final result = await output;
      await logs;
      if (!mounted) return null;
      if (code != 0) {
        _error(errorMessage ?? 'Command exited with $code.');
      } else {
        setState(() => _status = onSuccess(result));
      }
      return code;
    } catch (error) {
      _error('$error');
      return null;
    } finally {
      if (mounted) {
        await _refreshVM();
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _stopVM() async {
    if (_busy || _vmState != 'running') return;
    final vm = _vm;
    final pid = _vmPID;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${dialogContext.tr('Shut down macOS?')}\n$vm'),
        content: Text(
          dialogContext.tr(
            'Save your work in Xcode. Shutting down macOS closes Xcode and disconnects the Simulator.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('Shut down macOS')),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        _busy ||
        _vm != vm ||
        _vmPID != pid ||
        _vmState != 'running') {
      return;
    }
    setState(() => _stoppingVM = true);
    final int? result;
    try {
      result = await _action(
        ['--vm', vm, 'vm', 'stop'],
        'Shutting down macOS…',
        (_) => 'macOS shut down.',
      );
    } finally {
      if (mounted) setState(() => _stoppingVM = false);
    }
    if (!mounted || result != 2 || _vm != vm) return;
    if (_vmState == 'stopped') {
      setState(() {
        _failed = false;
        _status = 'macOS shut down.';
      });
      return;
    }
    if (pid != null && _vmPID == pid && _vmState == 'running') {
      await _showShutdownRecovery(vm, pid);
    }
  }

  Future<void> _showShutdownRecovery(String vm, int pid) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('macOS is still running')),
        content: Text(
          dialogContext.tr(
            'Open the macOS console to check for unsaved work or a confirmation. Force Stop powers off the VM immediately and can lose unsaved work.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.tr('Cancel')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(dialogContext).pop('console'),
            child: Text(dialogContext.tr('Open macOS Console')),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop('force'),
            child: Text(dialogContext.tr('Force Stop')),
          ),
        ],
      ),
    );
    if (!mounted ||
        _busy ||
        _vm != vm ||
        _vmPID != pid ||
        _vmState != 'running') {
      return;
    }
    switch (choice) {
      case 'console':
        await _action(
          ['--vm', vm, 'vm', 'console'],
          'Opening macOS console…',
          (_) => 'macOS console opened.',
        );
      case 'force':
        setState(() => _stoppingVM = true);
        try {
          await _action(
            ['--vm', vm, 'vm', 'stop', '--force', '--pid', '$pid'],
            'Powering off the macOS VM…',
            (_) => 'macOS VM powered off.',
          );
        } finally {
          if (mounted) setState(() => _stoppingVM = false);
        }
    }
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

  void _runProject({required bool launch}) {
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
        launch ? 'run' : 'build',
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
        if (!launch) return 'iOS build succeeded.';
        final result = jsonDecode(output) as Map<String, dynamic>;
        final device = result['device'] as Map<String, dynamic>;
        _lastRunDevice = device['udid'] as String?;
        _lastRunDeviceName = device['name'] as String?;
        return 'Opened ${result['bundleId']} on ${device['name']}.';
      },
      captureBuildOutput: true,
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

  Widget _sectionHeading(IconData icon, String title) => Row(
    children: [
      IconTile(icon),
      const SizedBox(width: 10),
      Expanded(child: Text(context.tr(title), style: sectionTitle)),
    ],
  );

  Widget _project({required bool scrollable}) {
    final colors = GlassPalette.of(context);
    final form = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeading(Icons.folder_outlined, 'Project'),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _source,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: context.tr('Project folder'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _busy ? null : _chooseProject,
                child: Text(context.tr('Browse…')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                icon: FlutterLogo(size: 16),
                label: Text('Flutter'),
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.code_rounded, size: 17),
                label: Text('Xcode'),
              ),
            ],
            selected: {_flutter},
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: ButtonStyle(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
              side: WidgetStatePropertyAll(BorderSide(color: colors.hairline)),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
              ),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? Color.alphaBlend(
                        colors.accent.withValues(alpha: 0.10),
                        colors.surface,
                      )
                    : colors.well,
              ),
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) return colors.muted;
                return states.contains(WidgetState.selected)
                    ? colors.accent
                    : colors.muted;
              }),
            ),
            onSelectionChanged: _busy
                ? null
                : (value) => setState(() => _flutter = value.single),
          ),
          AnimatedSize(
            duration: motionDuration(context, 180),
            alignment: Alignment.topCenter,
            curve: Curves.easeOutCubic,
            child: _flutter
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      const SizedBox(height: 12),
                      TextField(
                        controller: _target,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: context.tr('Project or workspace path'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _scheme,
                        enabled: !_busy,
                        decoration: InputDecoration(
                          labelText: context.tr('Shared scheme'),
                        ),
                      ),
                    ],
                  ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1),
          ),
          _sectionHeading(Icons.phone_iphone_rounded, 'iPhone Simulator'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _deviceField()),
              const SizedBox(width: 8),
              Tooltip(
                message: context.tr('Refresh devices'),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(40, 40),
                  ),
                  onPressed: _busy ? null : _findDevices,
                  child: const Icon(Icons.refresh_rounded, size: 18),
                ),
              ),
            ],
          ),
          if (scrollable) const Spacer(),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(height: 1),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : () => _runProject(launch: true),
            icon: const Icon(Icons.play_arrow_rounded, size: 21),
            label: Text(context.tr('Run on iPhone')),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _runProject(launch: false),
            icon: const Icon(Icons.build_outlined, size: 16),
            label: Text(context.tr('Build iOS')),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _stoppingVM ? null : _openSimulatorWindow,
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: Text(context.tr('Open Simulator Window')),
          ),
          const SizedBox(height: 2),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => _action(
                    ['xcode'],
                    'Opening Xcode…',
                    (_) => 'Xcode opened.',
                  ),
            icon: const Icon(Icons.code_rounded, size: 17),
            label: Text(context.tr('Open Xcode')),
          ),
        ],
      ),
    );
    return GlassPanel(
      child: scrollable
          ? CustomScrollView(
              slivers: [SliverFillRemaining(hasScrollBody: false, child: form)],
            )
          : form,
    );
  }

  Widget _deviceField() {
    final colors = GlassPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.field,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _device,
          borderRadius: BorderRadius.circular(10),
          isExpanded: true,
          isDense: true,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.ink, fontSize: 13),
          hint: Text(
            context.tr('Automatic device selection'),
            style: TextStyle(color: colors.muted),
            overflow: TextOverflow.ellipsis,
          ),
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
      ),
    );
  }

  Widget _output() {
    final colors = GlassPalette.of(context);
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: BuildConsole(
              log: _buildLog,
              heading: _sectionHeading(Icons.terminal_rounded, 'Build output'),
            ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Icon(
                  _failed ? Icons.error_outline_rounded : Icons.circle,
                  size: _failed ? 16 : 7,
                  color: _failed
                      ? Theme.of(context).colorScheme.error
                      : _busy
                      ? colors.accent
                      : colors.success,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Tooltip(
                    message: context.message(_status),
                    excludeFromSemantics: true,
                    child: Text(
                      context.message(_status),
                      style: TextStyle(color: colors.muted, fontSize: 13),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _vmStatus() {
    final colors = GlassPalette.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: colors.field,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.dns_outlined, size: 16, color: colors.muted),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              _vm,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(width: 1, height: 13, color: colors.hairline),
          const SizedBox(width: 8),
          Icon(
            Icons.circle,
            size: 6,
            color: !_stoppingVM && _vmState == 'running'
                ? colors.success
                : colors.muted,
          ),
          const SizedBox(width: 5),
          Text(
            context.tr(_stoppingVM ? 'Shutting down' : _vmState),
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _header({required bool narrow}) {
    final heading = Text(
      context.tr('Workspace'),
      style: TextStyle(
        fontSize: narrow ? 30 : 38,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.45,
      ),
    );
    final status = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _vmStatus(),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => _action(
                  ['vm', 'console'],
                  'Opening macOS console…',
                  (_) => 'macOS console opened.',
                ),
          icon: const Icon(Icons.desktop_windows_outlined, size: 16),
          label: Text(context.tr('Open macOS Console')),
        ),
        OutlinedButton.icon(
          onPressed: _busy || _stoppingVM || _vmState != 'running'
              ? null
              : _stopVM,
          icon: const Icon(Icons.power_settings_new_rounded, size: 16),
          label: Text(context.tr('Shut down macOS')),
        ),
      ],
    );
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [heading, const SizedBox(height: 10), status],
      );
    }
    return Row(
      children: [
        Expanded(child: heading),
        const SizedBox(width: 12),
        Flexible(fit: FlexFit.loose, flex: 3, child: status),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 740 || constraints.maxHeight < 410;
        final heading = _header(narrow: constraints.maxWidth < 580);
        if (compact) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              heading,
              const SizedBox(height: 14),
              _project(scrollable: false),
              const SizedBox(height: 14),
              SizedBox(height: 340, child: _output()),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(30, 24, 30, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              const SizedBox(height: 20),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: constraints.maxWidth >= 1000 ? 368 : 320,
                      child: _project(scrollable: true),
                    ),
                    const SizedBox(width: 17),
                    Expanded(child: _output()),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
