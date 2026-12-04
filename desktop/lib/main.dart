import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_console.dart';
import 'build_log.dart';
import 'dependencies_panel.dart';
import 'desktop_window.dart';
import 'git_clone_dialog.dart';
import 'language.dart';
import 'pome_cli.dart';
import 'project_editor.dart';
import 'project_launcher.dart';
import 'project_schemes.dart';
import 'project_tree.dart';
import 'recent_projects.dart';
import 'scheme_picker.dart';
import 'simulator_viewer.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final simulator =
      args.length == 3 &&
      args.first == '--simulator-window' &&
      args[1].startsWith('--device=');
  final (
    appearance,
    language,
    material,
    transparency,
    panelOpacity,
    version,
  ) = await (
    windowChannel.invokeMethod<String>('getAppearance'),
    windowChannel.invokeMethod<String>('getLanguage'),
    windowChannel.invokeMethod<String>('getMaterial'),
    windowChannel.invokeMethod<int>('getTransparency'),
    windowChannel.invokeMethod<int>('getPanelOpacity'),
    windowChannel.invokeMethod<String>('getAppVersion'),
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
      version: version?.split('+').first,
    ),
  );
}

class PomeCode extends StatefulWidget {
  const PomeCode({
    super.key,
    this.version,
    this.simulatorDevice,
    this.simulatorTitle,
    this.initialAppearance = ThemeMode.light,
    this.initialLanguage = const Locale('en'),
    this.initialAcrylic = true,
    this.initialTransparency,
    this.initialPanelOpacity,
    this.recentProjects,
  });

  final String? version;
  final String? simulatorDevice;
  final String? simulatorTitle;
  final ThemeMode initialAppearance;
  final Locale initialLanguage;
  final bool initialAcrylic;
  final int? initialTransparency, initialPanelOpacity;
  final RecentProjectsStore? recentProjects;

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
  bool _launcherMode = true;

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
            launcher: device == null && _launcherMode,
            child: navigator!,
          ),
        ),
        home: device == null
            ? Workspace(
                version: widget.version,
                recentProjects: widget.recentProjects,
                onLauncherChanged: (launcher) => setState(() {
                  _launcherMode = launcher;
                  _maximizeHovered = false;
                }),
              )
            : SimulatorViewer(device: device, title: widget.simulatorTitle),
      ),
    );
  }
}

typedef Device = ({String id, String name, String runtime, String state});

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    this.version,
    this.recentProjects,
    this.onLauncherChanged,
  });

  final String? version;

  final RecentProjectsStore? recentProjects;
  final ValueChanged<bool>? onLauncherChanged;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace>
    with SingleTickerProviderStateMixin {
  final _target = TextEditingController();
  final _scheme = TextEditingController();
  final _buildLog = BuildLog();
  final _editor = ProjectEditorController();
  late final TabController _sidebarTabs;
  late final RecentProjectsStore _recentProjects;
  final _consoleKey = GlobalKey();
  List<RecentProject> _recent = [];
  int _recentRequest = 0;
  bool _loadingRecent = true;
  String? _projectRoot;
  DateTime? _buildStartedAt;
  bool _openingProject = false;
  bool _choosingProject = false;
  bool _closingProject = false;
  bool _openingConsole = false;
  bool _waitingForLogin = false;
  bool _startingBuild = false;
  bool _packingSource = false;
  bool _showFiles = true;
  bool _loadingSchemes = false;
  bool _manualScheme = false;
  int _schemeRequest = 0;
  List<String> _schemes = [];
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
    _sidebarTabs = TabController(length: 2, vsync: this);
    _recentProjects = widget.recentProjects ?? RecentProjectsStore.local();
    macOSProfileChanges.addListener(_profileChanged);
    unawaited(
      _updateRecent(_recentProjects.load, 'Could not load recent projects.'),
    );
  }

  @override
  void dispose() {
    macOSProfileChanges.removeListener(_profileChanged);
    _vmStatusTimer?.cancel();
    _target.dispose();
    _scheme.dispose();
    _sidebarTabs.dispose();
    _buildLog.dispose();
    _editor.dispose();
    super.dispose();
  }

  void _profileChanged() {
    setState(() => _vmState = 'Unknown');
    _refreshVM();
  }

  Future<void> _refreshVM() async {
    if (_projectRoot == null) return;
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
    if (_choosingProject || _openingProject) return;
    setState(() => _choosingProject = true);
    try {
      final path = await filePickerChannel.invokeMethod<String>(
        'choose',
        context.tr('Choose a project folder'),
      );
      if (path == null || !mounted) return;
      await _openProject(path);
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) setState(() => _choosingProject = false);
    }
  }

  Future<void> _createProject() async {
    if (_choosingProject || _openingProject) return;
    setState(() {
      _choosingProject = true;
      _failed = false;
    });
    try {
      final path = await filePickerChannel.invokeMethod<String>(
        'choose',
        context.tr('Choose an empty folder for the new Flutter project'),
      );
      if (path == null || !mounted) return;
      final directory = Directory(path);
      if (!await directory.list().isEmpty) {
        _error('Choose an empty folder to create a project.');
        return;
      }
      final result = await Process.run(
        Platform.isWindows ? 'flutter.bat' : 'flutter',
        ['create', '--platforms=ios', '--no-pub', '.'],
        workingDirectory: directory.path,
      );
      if (!mounted) return;
      if (result.exitCode == 0) {
        await _openProject(path);
      } else {
        _error(
          result.stderr.toString().trim().isEmpty
              ? 'Could not create the Flutter project.'
              : result.stderr.toString().trim(),
        );
      }
    } on ProcessException {
      if (mounted) _error('Flutter SDK is required to create a project.');
    } catch (error) {
      if (mounted) _error('$error');
    } finally {
      if (mounted) setState(() => _choosingProject = false);
    }
  }

  Future<void> _cloneProject() async {
    if (_choosingProject || _openingProject) return;
    setState(() {
      _choosingProject = true;
      _failed = false;
    });
    try {
      final path = await showGitCloneDialog(context);
      if (path != null && mounted) await _openProject(path);
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) setState(() => _choosingProject = false);
    }
  }

  Future<void> _openProject(String path, {bool fromRecent = false}) async {
    if (_busy || _startingBuild || _openingProject || _editor.isSaving) return;
    if (path.trim().isEmpty) {
      _error('Choose an existing project folder.');
      return;
    }
    setState(() {
      _openingProject = true;
      _failed = false;
    });
    try {
      final directory = Directory(path.trim());
      if (!await directory.exists()) {
        _error(
          fromRecent
              ? 'This project folder is no longer available.'
              : 'Choose an existing project folder.',
        );
        return;
      }
      final selection = await directory.resolveSymbolicLinks();
      final name = _baseName(selection);
      final selectedContainer = _isXcodeContainer(name);
      final root = selectedContainer
          ? Directory(selection).parent.path
          : selection;
      if (!mounted || root == _projectRoot) return;
      final flutter =
          !selectedContainer &&
          await File('$root${Platform.pathSeparator}pubspec.yaml').exists();
      final targets = flutter || selectedContainer
          ? <String>[]
          : await Directory(root)
                .list(followLinks: false)
                .where((entry) => entry is Directory)
                .map((entry) => _baseName(entry.path))
                .where(_isXcodeContainer)
                .toList();
      if (!mounted) return;
      final workspaces = targets.where((name) => name.endsWith('.xcworkspace'));
      final target = selectedContainer
          ? name
          : workspaces.length == 1
          ? workspaces.single
          : targets.length == 1
          ? targets.single
          : '';
      _editor.clear();
      _buildLog.start();
      _sidebarTabs.index = 0;
      setState(() {
        _projectRoot = root;
        _buildStartedAt = null;
        _showFiles = true;
        _flutter = flutter;
        _target.text = target;
        _scheme.clear();
        _manualScheme = false;
        _schemes = [];
        _failed = false;
        _status = 'Project selected.';
      });
      widget.onLauncherChanged?.call(false);
      unawaited(_refreshVM());
      await Future.wait([
        _refreshSchemes(),
        _updateRecent(
          () => _recentProjects.remember(
            RecentProject(path: selection, flutter: flutter),
          ),
          'Could not save recent projects.',
        ),
      ]);
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) setState(() => _openingProject = false);
    }
  }

  Future<void> _updateRecent(
    Future<List<RecentProject>> Function() update,
    String failure,
  ) async {
    final request = ++_recentRequest;
    try {
      final recent = await update();
      if (mounted && request == _recentRequest) {
        setState(() => _recent = recent);
      }
    } catch (_) {
      if (mounted && request == _recentRequest) {
        if (_projectRoot == null) {
          _error(failure);
        } else {
          _notice(failure);
        }
      }
    } finally {
      if (mounted && request == _recentRequest && _loadingRecent) {
        setState(() => _loadingRecent = false);
      }
    }
  }

  Future<void> _returnToLauncher() async {
    if (_busy ||
        _startingBuild ||
        _openingProject ||
        _closingProject ||
        _editor.isSaving) {
      return;
    }
    setState(() => _closingProject = true);
    try {
      if (!await _canCloseProject() || !mounted) return;
      _editor.clear();
      _buildLog.start();
      _sidebarTabs.index = 0;
      _vmStatusRequest++;
      _schemeRequest++;
      _vmStatusTimer?.cancel();
      setState(() {
        _projectRoot = null;
        _loadingSchemes = false;
        _vmState = 'Unknown';
        _failed = false;
        _status = 'Ready';
      });
      widget.onLauncherChanged?.call(true);
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) setState(() => _closingProject = false);
    }
  }

  String _baseName(String path) =>
      path
          .split(Platform.pathSeparator)
          .where((part) => part.isNotEmpty)
          .lastOrNull ??
      path;

  bool _isXcodeContainer(String target) =>
      target.endsWith('.xcodeproj') || target.endsWith('.xcworkspace');

  String _xcodeTargetFlag(String target) =>
      target.endsWith('.xcworkspace') ? '--workspace' : '--project';

  void _setSchemeChoices(Iterable<String> names) {
    _schemes = names.toSet().toList()..sort();
    if (_manualScheme || _schemes.contains(_scheme.text)) return;
    _scheme.text = !_flutter && _schemes.length == 1 ? _schemes.single : '';
  }

  Future<void> _refreshSchemes({bool refresh = false}) async {
    final root = _projectRoot;
    if (root == null) return;
    final flutter = _flutter;
    final target = _target.text.trim();
    final askXcode = refresh && !flutter;
    if (askXcode && !_isXcodeContainer(target)) {
      _error('Choose an Xcode project or workspace in Project settings.');
      return;
    }
    final request = ++_schemeRequest;
    setState(() => _loadingSchemes = true);
    try {
      final shared = await readSharedSchemes(
        root,
        flutter: flutter,
        xcodeTarget: flutter ? null : target,
      );
      if (!mounted || request != _schemeRequest) return;
      if (!askXcode) {
        setState(() {
          _setSchemeChoices(shared);
          if (refresh) {
            _failed = false;
            _status = 'Build schemes refreshed.';
          }
        });
        return;
      }

      final code = await _action(
        ['schemes', '--source', root, _xcodeTargetFlag(target), target],
        'Finding Xcode schemes…',
        (output) {
          final listed = (jsonDecode(output) as List<dynamic>).cast<String>();
          _setSchemeChoices([...shared, ...listed]);
          return _schemes.isEmpty
              ? 'No build schemes found.'
              : 'Build schemes refreshed.';
        },
      );
      if (code != 0 && mounted && request == _schemeRequest) {
        setState(() => _setSchemeChoices([..._schemes, ...shared]));
      }
    } catch (_) {
      if (mounted && request == _schemeRequest) {
        _error('Could not read the project schemes.');
      }
    } finally {
      if (mounted && request == _schemeRequest) {
        setState(() => _loadingSchemes = false);
      }
    }
  }

  Future<bool> _canCloseProject() async {
    if (!_editor.hasUnsavedChanges) return true;
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Save changes before closing the project?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Discard changes')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Save and close')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return false;
    if (choice) await _editor.saveAll();
    return true;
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
      _waitingForLogin = false;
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
              setState(() {
                _status = message;
                _waitingForLogin =
                    message == 'Waiting for the macOS desktop sign-in';
                if (captureBuildOutput && message != 'Packing project source') {
                  _packingSource = false;
                }
              });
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
        if (mounted) {
          setState(() {
            _busy = false;
            _waitingForLogin = false;
          });
        }
      }
    }
  }

  Future<void> _openMacOSConsole() async {
    if (_openingConsole || _stoppingVM) return;
    setState(() => _openingConsole = true);
    try {
      final result = await runPome(['vm', 'console']);
      if (!mounted) return;
      if (result.exitCode != 0) {
        final message = (result.stderr as String).trim();
        _notice(message.isEmpty ? 'macOS command failed.' : message);
      } else if (!_busy) {
        setState(() {
          _failed = false;
          _status = 'macOS console opened.';
        });
      }
    } catch (error) {
      if (mounted) _notice('$error');
    } finally {
      if (mounted) {
        setState(() => _openingConsole = false);
        if (!_busy) await _refreshVM();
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

  Future<void> _runProject({required bool launch}) async {
    if (_busy ||
        _startingBuild ||
        _openingProject ||
        _loadingSchemes ||
        _editor.isSaving) {
      return;
    }
    final source = _projectRoot;
    final target = _target.text.trim();
    final flutter = _flutter;
    if (source == null || !Directory(source).existsSync()) {
      _error('Choose an existing project folder.');
      return;
    }
    if (!flutter && !_isXcodeContainer(target)) {
      _error('Choose an Xcode project or workspace in Project settings.');
      return;
    }
    if (!flutter && _scheme.text.trim().isEmpty && _schemes.isEmpty) {
      await _refreshSchemes(refresh: true);
      if (!mounted ||
          _projectRoot != source ||
          _target.text.trim() != target ||
          _flutter != flutter ||
          _failed ||
          _schemes.isEmpty) {
        return;
      }
    }
    final scheme = _scheme.text.trim();
    if (!flutter && scheme.isEmpty) {
      _error('Choose a scheme on the toolbar.');
      return;
    }
    setState(() {
      _startingBuild = true;
      _packingSource = true;
    });
    try {
      await _editor.saveAll();
      if (!mounted) return;
      _buildStartedAt = DateTime.now();
      await _action(
        [
          launch ? 'run' : 'build',
          '--source',
          source,
          if (flutter) ...[
            '--flutter',
            if (scheme.isNotEmpty) ...['--flavor', scheme],
          ],
          if (!flutter) ...[
            _xcodeTargetFlag(target),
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
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) {
        setState(() {
          _startingBuild = false;
          _packingSource = false;
        });
      }
    }
  }

  void _notice(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(context.message(message))));
  }

  Future<void> _openFile(String path, {int? line, int? column}) async {
    final root = _projectRoot;
    if (root == null || _openingProject) return;
    try {
      final result = await _editor.open(
        root,
        path,
        line: line,
        column: column,
        snapshotStartedAt: line == null ? null : _buildStartedAt,
      );
      if (mounted &&
          root == _projectRoot &&
          result == ProjectOpenResult.stale) {
        _notice(
          'This file changed after the build. Build again for current locations.',
        );
      }
    } catch (error) {
      if (mounted && root == _projectRoot) _notice('$error');
    }
  }

  void _openLocation(BuildLogEntry entry) {
    final path = entry.relativeFile;
    final line = entry.line;
    if (path != null && line != null && line > 0) {
      _openFile(path, line: line, column: entry.column);
    }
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

  Widget _kindField(bool flutter, void Function(bool)? onChanged) {
    final colors = GlassPalette.of(context);
    return SegmentedButton<bool>(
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
      selected: {flutter},
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: colors.hairline)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Color.alphaBlend(
                  colors.accent.withValues(alpha: 0.10),
                  colors.surface,
                )
              : colors.well,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.accent
              : colors.muted,
        ),
      ),
      onSelectionChanged: onChanged == null
          ? null
          : (value) => onChanged(value.single),
    );
  }

  Widget _launcher() => ProjectLauncher(
    recent: _recent,
    acrylic:
        DesktopWindow.acrylicOf(context) &&
        AppearancePreferences.of(context).acrylic,
    loadingRecents: _loadingRecent,
    busy: _choosingProject || _openingProject || _closingProject,
    error: _failed ? _status : null,
    version: widget.version,
    onCreate: _createProject,
    onBrowse: _chooseProject,
    onClone: _cloneProject,
    onOpenPath: _openProject,
    onOpenRecent: (project) => _openProject(project.path, fromRecent: true),
    onRemoveRecent: (project) => _updateRecent(
      () => _recentProjects.remove(project.path),
      'Could not update recent projects.',
    ),
  );
  Future<void> _configureProject() async {
    var flutter = _flutter;
    var target = _target.text;
    var scheme = _flutter ? '' : _scheme.text;
    var schemeEdited = false;
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.tr('Project settings')),
          scrollable: true,
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _kindField(
                  flutter,
                  (value) => setDialogState(() => flutter = value),
                ),
                if (!flutter) ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    initialValue: target,
                    onChanged: (value) => target = value,
                    decoration: InputDecoration(
                      labelText: context.tr('Project or workspace path'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: scheme,
                    onChanged: (value) {
                      scheme = value;
                      schemeEdited = true;
                    },
                    decoration: InputDecoration(
                      labelText: context.tr('Shared scheme'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Apply')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || apply != true) return;
    final scopeChanged =
        _flutter != flutter ||
        (!flutter && _target.text.trim() != target.trim());
    setState(() {
      _flutter = flutter;
      _target.text = target;
      if (scopeChanged) {
        _schemes = [];
        _scheme.clear();
        _manualScheme = false;
      }
      if (!flutter && schemeEdited) {
        _scheme.text = scheme.trim();
        _manualScheme = _scheme.text.isNotEmpty;
      }
    });
    await _refreshSchemes();
  }

  Widget _toolbar(String root) {
    final available =
        !_busy &&
        !_openingProject &&
        !_closingProject &&
        !_startingBuild &&
        !_openingConsole;
    final canChooseScheme = available && !_loadingSchemes;
    return GlassPanel(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Wrap(
          spacing: 7,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Tooltip(
              message: context.tr('Open project launcher'),
              child: OutlinedButton.icon(
                onPressed: available ? _returnToLauncher : null,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(_baseName(root), overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
            IconButton(
              tooltip: context.tr('Project settings'),
              onPressed: available ? _configureProject : null,
              icon: const Icon(Icons.tune_rounded, size: 19),
            ),
            IconButton(
              tooltip: context.tr(
                _showFiles ? 'Hide project sidebar' : 'Show project sidebar',
              ),
              onPressed: () => setState(() => _showFiles = !_showFiles),
              icon: const Icon(Icons.view_sidebar_outlined, size: 19),
            ),
            SizedBox(width: 200, child: _deviceField()),
            IconButton(
              tooltip: context.tr('Refresh devices'),
              onPressed: available ? _findDevices : null,
              icon: const Icon(Icons.refresh_rounded, size: 19),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 174,
                  child: SchemePicker(
                    schemes: _schemes,
                    selected: _flutter || _scheme.text.isNotEmpty
                        ? _scheme.text
                        : null,
                    flutter: _flutter,
                    loading: _loadingSchemes,
                    onChanged: canChooseScheme
                        ? (value) => setState(() {
                            _scheme.text = value;
                            _manualScheme =
                                !_flutter && !_schemes.contains(value);
                          })
                        : null,
                  ),
                ),
                IconButton(
                  tooltip: context.tr('Refresh schemes'),
                  onPressed: canChooseScheme
                      ? () => _refreshSchemes(refresh: true)
                      : null,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: canChooseScheme
                  ? () => _runProject(launch: false)
                  : null,
              icon: const Icon(Icons.build_outlined, size: 16),
              label: Text(context.tr('Build iOS')),
            ),
            FilledButton.icon(
              onPressed: canChooseScheme
                  ? () => _runProject(launch: true)
                  : null,
              icon: const Icon(Icons.play_arrow_rounded, size: 19),
              label: Text(context.tr('Run on iPhone')),
            ),
            IconButton(
              tooltip: context.tr('Open Simulator Window'),
              onPressed: _stoppingVM ? null : _openSimulatorWindow,
              icon: const Icon(Icons.phone_iphone_rounded, size: 19),
            ),
            IconButton(
              tooltip: context.tr('Open Xcode'),
              onPressed: !available
                  ? null
                  : () => _action(
                      ['xcode'],
                      'Opening Xcode…',
                      (_) => 'Xcode opened.',
                    ),
              icon: const Icon(Icons.code_rounded, size: 19),
            ),
          ],
        ),
      ),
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
              key: _consoleKey,
              log: _buildLog,
              heading: _sectionHeading(Icons.terminal_rounded, 'Build output'),
              onOpenLocation: _openLocation,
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
        fontSize: narrow ? 23 : 25,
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
          onPressed:
              _openingConsole ||
                  _stoppingVM ||
                  (_busy && !_waitingForLogin && _vmState != 'running')
              ? null
              : _openMacOSConsole,
          icon: const Icon(Icons.desktop_windows_outlined, size: 16),
          label: Text(context.tr('Open macOS Console')),
        ),
        OutlinedButton.icon(
          onPressed:
              _busy || _openingConsole || _stoppingVM || _vmState != 'running'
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

  Widget _projectSidebar(String root) {
    final colors = GlassPalette.of(context);
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TabBar(
            controller: _sidebarTabs,
            labelPadding: const EdgeInsets.symmetric(horizontal: 3),
            labelStyle: const TextStyle(fontSize: 12),
            labelColor: colors.accent,
            unselectedLabelColor: colors.muted,
            dividerColor: colors.hairline,
            indicatorColor: colors.accent,
            tabs: [
              Tab(text: context.tr('Files')),
              Tab(text: context.tr('Dependencies')),
            ],
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _sidebarTabs,
              builder: (context, child) => IndexedStack(
                index: _sidebarTabs.index,
                children: [
                  child!,
                  if (_sidebarTabs.index == 1)
                    DependenciesPanel(
                      root: root,
                      flutter: _flutter,
                      xcodeTarget: _flutter ? null : _target.text.trim(),
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
              child: ListenableBuilder(
                listenable: _editor,
                builder: (context, child) => ProjectTree(
                  root: root,
                  selected: _editor.selectedPath,
                  onOpen: _openFile,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorPanel() => GlassPanel(
    child: ProjectEditor(controller: _editor, saveEnabled: !_packingSource),
  );

  Widget _workspaceArea(String root) => LayoutBuilder(
    builder: (context, constraints) {
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _editorPanel()),
          const SizedBox(height: 9),
          SizedBox(
            height: (constraints.maxHeight * .37)
                .clamp(220.0, 360.0)
                .toDouble(),
            child: _output(),
          ),
        ],
      );
      if (!_showFiles) return content;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: (constraints.maxWidth * .22).clamp(175.0, 290.0).toDouble(),
            child: _projectSidebar(root),
          ),
          const SizedBox(width: 9),
          Expanded(child: content),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final root = _projectRoot;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: root == null ? _launcher() : _workspace(root),
    );
  }

  Widget _workspace(String root) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 700 || constraints.maxHeight < 545;
      final heading = _header(narrow: constraints.maxWidth < 580);
      if (compact) {
        return ListView(
          padding: const EdgeInsets.all(10),
          children: [
            heading,
            const SizedBox(height: 8),
            _toolbar(root),
            const SizedBox(height: 8),
            if (_showFiles) ...[
              SizedBox(height: 210, child: _projectSidebar(root)),
              const SizedBox(height: 8),
            ],
            SizedBox(height: 340, child: _editorPanel()),
            const SizedBox(height: 8),
            SizedBox(height: 300, child: _output()),
          ],
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: 8),
            _toolbar(root),
            const SizedBox(height: 8),
            Expanded(child: _workspaceArea(root)),
          ],
        ),
      );
    },
  );
}
