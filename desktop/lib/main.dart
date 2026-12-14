import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_console.dart';
import 'build_log.dart';
import 'desktop_window.dart';
import 'git_clone_dialog.dart';
import 'language.dart';
import 'new_project.dart';
import 'pome_cli.dart';
import 'project_editor.dart';
import 'project_launcher.dart';
import 'project_schemes.dart';
import 'project_tree.dart';
import 'recent_projects.dart';
import 'setup_progress.dart';
import 'setup_wizard.dart';
import 'simulator_viewer.dart';
import 'workspace_navigators.dart';
import 'workspace_canvas.dart';
import 'workspace_panel.dart';
import 'storyboard.dart';
import 'studio_controls.dart';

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
    controls,
    transparency,
    panelOpacity,
    version,
  ) = await (
    windowChannel.invokeMethod<String>('getAppearance'),
    windowChannel.invokeMethod<String>('getLanguage'),
    windowChannel.invokeMethod<String>('getMaterial'),
    windowChannel.invokeMethod<String>('getWindowControls'),
    windowChannel.invokeMethod<int>('getTransparency'),
    windowChannel.invokeMethod<int>('getPanelOpacity'),
    windowChannel.invokeMethod<String>('getAppVersion'),
  ).wait;
  final local = Platform.environment['LOCALAPPDATA'];
  final setup = simulator
      ? null
      : await SetupStore.load(
          local == null || local.isEmpty
              ? null
              : File('$local\\PomeCode\\setup.json'),
          configured: hasMacOSProfile(),
        );
  runApp(
    PomeCode(
      setup: setup,
      simulatorDevice: simulator ? args[1].substring('--device='.length) : null,
      simulatorTitle: simulator ? args[2] : null,
      initialAppearance: appearanceMode(appearance),
      initialLanguage: appLocale(language),
      initialWindowsControls: controls == 'windows',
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
    this.setup,
    this.version,
    this.simulatorDevice,
    this.simulatorTitle,
    this.initialAppearance = ThemeMode.light,
    this.initialLanguage = const Locale('en'),
    this.initialAcrylic = true,
    this.initialWindowsControls = false,
    this.initialTransparency,
    this.initialPanelOpacity,
    this.recentProjects,
  });

  final String? version;
  final SetupStore? setup;
  final String? simulatorDevice;
  final String? simulatorTitle;
  final ThemeMode initialAppearance;
  final Locale initialLanguage;
  final bool initialAcrylic, initialWindowsControls;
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
  late bool _windowsControls = widget.initialWindowsControls;
  bool _fullscreen = false;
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
        case 'windowControlsChanged':
          setState(() => _windowsControls = call.arguments == 'windows');
        case 'fullscreenChanged':
          setState(() => _fullscreen = call.arguments == true);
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
      windowsControls: _windowsControls,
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
            workspace: device == null && !_launcherMode,
            child: navigator!,
          ),
        ),
        home: device == null
            ? Workspace(
                setup: widget.setup,
                version: widget.version,
                recentProjects: widget.recentProjects,
                maximized: _maximized,
                maximizeHovered: _maximizeHovered,
                fullscreen: _fullscreen,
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

enum _BuildMode { build, run }

enum _WorkspaceTool {
  builds('Builds', Icons.layers_outlined),
  devices('Devices', Icons.phone_iphone_outlined);

  const _WorkspaceTool(this.label, this.icon);

  final String label;
  final IconData icon;
}

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    this.setup,
    this.version,
    this.recentProjects,
    this.onLauncherChanged,
    this.fullscreen = false,
    this.maximized = false,
    this.maximizeHovered = false,
  });

  final String? version;

  final RecentProjectsStore? recentProjects;
  final SetupStore? setup;
  final ValueChanged<bool>? onLauncherChanged;
  final bool maximized, fullscreen;
  final bool maximizeHovered;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  final _target = TextEditingController();
  final _scheme = TextEditingController();
  final _buildLog = BuildLog();
  final _editor = ProjectEditorController();
  int _sidebarIndex = 0;
  late final RecentProjectsStore _recentProjects;
  late bool _showSetup = widget.setup?.progress.status == SetupStatus.active;
  final _toolTabs = <_WorkspaceTool>{};
  _WorkspaceTool? _activeTool;
  WorkspacePanelTab? _panelTab;
  bool _showPanel = false;
  final _menuToggleFocus = FocusNode(debugLabel: 'Workspace menu toggle');
  final _firstMenuFocus = FocusNode(debugLabel: 'First workspace menu');
  final _filterFocus = FocusNode(debugLabel: 'Quick open');
  final _searchFocus = FocusNode(debugLabel: 'Project search');
  final _menuController = MenuController();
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
  _BuildMode? _activeBuild;
  bool _packingSource = false;
  bool _showFiles = true;
  bool _showInspector = false;
  bool _showCanvas = false;
  bool _explicitRight = false;
  Process? _debugProcess;
  bool _debugStopped = false;
  String? _debugFunction;
  List<dynamic> _debugVariables = [];
  String? _runningBundle;
  double? _leftWidth, _rightWidth, _panelHeight;
  BuildLogEntry? _lastIssue;
  bool _loadingSchemes = false;
  bool _refreshingDevices = false;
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
  int _guestRequest = 0;
  bool? _guestConnected;
  bool _checkingGuest = false;
  bool _needsDesktopLogin = false;
  bool? _lastBuildSucceeded;
  String? _lastBuildDetail;
  String _status = 'Ready';
  bool _busy = false;
  bool _stoppingVM = false;
  bool _failed = false;
  bool _flutter = true;

  @override
  void initState() {
    super.initState();
    _recentProjects = widget.recentProjects ?? RecentProjectsStore.local();
    macOSProfileChanges.addListener(_profileChanged);
    unawaited(
      _updateRecent(_recentProjects.load, 'Could not load recent projects.'),
    );
  }

  @override
  void dispose() {
    macOSProfileChanges.removeListener(_profileChanged);
    _debugProcess?.stdin.close();
    _vmStatusTimer?.cancel();
    _menuToggleFocus.dispose();
    _firstMenuFocus.dispose();
    _searchFocus.dispose();
    _filterFocus.dispose();
    _target.dispose();
    _scheme.dispose();
    _buildLog.dispose();
    _editor.dispose();
    super.dispose();
  }

  void _profileChanged() {
    setState(() {
      _vmState = 'Unknown';
      _resetGuestConnection();
    });
    _refreshVM();
  }

  void _resetGuestConnection() {
    _guestRequest++;
    _guestConnected = null;
    _needsDesktopLogin = false;
    _checkingGuest = false;
  }

  Future<void> _probeGuest() async {
    if (_projectRoot == null || _checkingGuest) return;
    final request = ++_guestRequest;
    setState(() => _checkingGuest = true);
    bool? connected;
    bool needsLogin = false;
    try {
      final result = await runPome(['session']);
      if (result.exitCode == 0) {
        final session =
            jsonDecode(result.stdout as String) as Map<String, dynamic>;
        connected = session['signedIn'] as bool;
        needsLogin = !connected;
      } else {
        connected = false;
      }
    } catch (_) {
      // VM state remains available when the connection report cannot be read.
    }
    if (!mounted || request != _guestRequest) return;
    setState(() {
      _checkingGuest = false;
      _guestConnected = connected;
      _needsDesktopLogin = needsLogin;
    });
  }

  Future<void> _refreshVM({bool checkConnection = false}) async {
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
        setState(() {
          _vmState = 'Unknown';
          _resetGuestConnection();
        });
        return;
      }
      final vm = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      final state = vm['state'] as String;
      final pid = vm['pid'] as int?;
      final changed = _vmState != state || _vmPID != pid;
      setState(() {
        _vm = vm['name'] as String;
        _vmState = state;
        _vmPID = pid;
        if (changed) _resetGuestConnection();
      });
      if (state == 'running' &&
          (changed || checkConnection || _needsDesktopLogin)) {
        unawaited(_probeGuest());
      }
    } catch (_) {
      if (mounted && request == _vmStatusRequest) {
        setState(() {
          _vmState = 'Unknown';
          _resetGuestConnection();
        });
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
    if (_choosingProject || _openingProject || _closingProject) return;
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
      final options = await chooseProjectOptions(context);
      if (!mounted || options == null) return;
      final parent = await filePickerChannel.invokeMethod<String>(
        'choose',
        context.tr('Choose a location for the new project'),
      );
      if (!mounted || parent == null) return;
      final path = await createAppProject(parent, options);
      if (!mounted) return;
      await _openProject(path);
      if (mounted &&
          _projectRoot != null &&
          options.interface != 'Flutter' &&
          await FileSystemEntity.identical(_projectRoot!, path)) {
        await _openFile(
          '${options.name}/${options.interface == 'SwiftUI' ? 'ContentView.swift' : 'Main.storyboard'}',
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
      // Validate the destination first. Cancellation must leave all buffers intact.
      if (_projectRoot != null && (!await _canCloseProject() || !mounted)) {
        return;
      }
      _editor.clear();
      _buildLog.start();
      _lastIssue = null;
      _sidebarIndex = 0;
      setState(() {
        _projectRoot = root;
        _buildStartedAt = null;
        _showFiles = true;
        _showInspector = false;
        _toolTabs.clear();
        _activeTool = null;
        _panelTab = null;
        _showPanel = false;
        _explicitRight = false;
        _showCanvas =
            !flutter &&
            target.isNotEmpty &&
            MediaQuery.sizeOf(context).width >= 1100;
        _lastBuildSucceeded = null;
        _lastBuildDetail = null;
        _runningBundle = null;
        _lastRunDevice = null;
        _lastRunDeviceName = null;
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
      _sidebarIndex = 0;
      _vmStatusRequest++;
      _schemeRequest++;
      _vmStatusTimer?.cancel();
      setState(() {
        _projectRoot = null;
        _resetGuestConnection();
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
    bool debugSession = false,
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
      if (debugSession && mounted) {
        setState(() {
          _debugProcess = process;
          _activeTool = null;
          _panelTab = WorkspacePanelTab.debug;
          _showPanel = true;
        });
      }
      final stdout = process.stdout.transform(
        const Utf8Decoder(allowMalformed: true),
      );
      final output = debugSession
          ? stdout
                .transform(const LineSplitter())
                .forEach(_debugEvent)
                .then((_) => '')
          : stdout.join();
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
              if (entry.message.startsWith('LLDB:')) {
                errorMessage = entry.message;
              } else if (errorMessage == null &&
                  entry.message.startsWith('pome:')) {
                errorMessage = entry.message;
              }
              if (captureBuildOutput) _buildLog.append(entry);
            }
          });
      final code = await process.exitCode;
      final result = await output;
      await logs;
      if (debugSession) await process.stdin.close();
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
        if (debugSession) {
          setState(() {
            _debugProcess = null;
            if (_panelTab == WorkspacePanelTab.debug) {
              _panelTab = WorkspacePanelTab.output;
            }
            _debugFunction = null;
            _debugVariables = [];
            _debugStopped = false;
          });
        }
        await _refreshVM(
          checkConnection:
              _failed && (captureBuildOutput || args.first == 'devices'),
        );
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

  Future<void> _findDevices() async {
    if (!_controlsAvailable) return;
    setState(() => _refreshingDevices = true);
    try {
      await _action(['devices'], 'Finding iPhone simulators…', (output) {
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
    } finally {
      if (mounted) setState(() => _refreshingDevices = false);
    }
  }

  bool get _startingBuild => _activeBuild != null;

  Future<void> _runProject({required bool launch, bool debug = false}) async {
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
      _error('Choose a scheme in Run target.');
      return;
    }
    setState(() {
      _lastIssue = null;
      _activeTool = null;
      if (MediaQuery.sizeOf(context).width < 585) {
        _showCanvas = _showInspector = false;
      }
      _panelTab = WorkspacePanelTab.output;
      _showPanel = true;
      _activeBuild = launch ? _BuildMode.run : _BuildMode.build;
      _packingSource = true;
      _status = 'Preparing project…';
    });
    try {
      await _editor.saveAll();
      if (!mounted) return;
      _buildStartedAt = DateTime.now();
      final exitCode = await _action(
        [
          debug
              ? 'debug'
              : launch
              ? 'run'
              : 'build',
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
          if (debug)
            for (final point in _editor.breakpointArguments) ...[
              '--breakpoint',
              point,
            ],
        ],
        'Preparing project…',
        (output) {
          if (debug) return 'Debug session ended.';
          if (!launch) return 'iOS build succeeded.';
          final result = jsonDecode(output) as Map<String, dynamic>;
          final device = result['device'] as Map<String, dynamic>;
          _runningBundle = result['bundleId'] as String?;
          _lastRunDevice = device['udid'] as String?;
          _lastRunDeviceName = device['name'] as String?;
          return 'Opened ${result['bundleId']} on ${device['name']}.';
        },
        captureBuildOutput: true,
        debugSession: debug,
      );
      if (!mounted) return;
      setState(() {
        if (exitCode != 0 && _buildLog.issueCount > 0) {
          _panelTab = WorkspacePanelTab.warnings;
          _showPanel = true;
          _activeTool = null;
        }
        _lastBuildSucceeded = exitCode == 0;
        _lastBuildDetail = _status;
      });
    } catch (error) {
      _error('$error');
    } finally {
      if (mounted) {
        setState(() {
          _activeBuild = null;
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

  Future<void> _openFile(
    String path, {
    int? line,
    int? column,
    bool fromBuild = true,
  }) async {
    final root = _projectRoot;
    if (root == null || _openingProject) return;
    try {
      final result = await _editor.open(
        root,
        path,
        line: line,
        column: column,
        snapshotStartedAt: line == null || !fromBuild ? null : _buildStartedAt,
      );
      if (!mounted || root != _projectRoot) return;
      switch (result) {
        case ProjectOpenResult.opened:
          _showEditor();
        case ProjectOpenResult.stale:
          _notice(
            'This file changed after the build. Build again for current locations.',
          );
        case ProjectOpenResult.superseded:
          break;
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

  Widget _launcher() {
    final setup = widget.setup;
    if (setup != null && _showSetup) {
      return SetupWizard(
        store: setup,
        onExit: () => setState(() => _showSetup = false),
      );
    }
    return ProjectLauncher(
      onSetup: setup == null ? null : () => setState(() => _showSetup = true),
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
  }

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

  Future<void> _stopApp() async {
    if (_debugProcess != null) {
      _debugCommand('stop');
      return;
    }
    final device = _lastRunDevice, bundle = _runningBundle;
    if (_busy || device == null || bundle == null) return;
    await _action(['terminate', device, bundle], 'Stopping app…', (_) {
      _runningBundle = null;
      return 'App stopped.';
    });
  }

  void _debugEvent(String line) {
    if (!mounted || line.isEmpty) return;
    final event = jsonDecode(line) as Map<String, dynamic>;
    switch (event['event']) {
      case 'output':
        _buildLog.append(BuildLogEntry(event['text'] as String));
      case 'running':
        setState(() {
          _status = 'Running in debugger';
          _debugStopped = false;
          _debugVariables = [];
        });
      case 'stopped':
        setState(() {
          _panelTab = WorkspacePanelTab.debug;
          _showPanel = true;
          _activeTool = null;
          _status = 'Paused in debugger';
          _debugStopped = true;
          _debugFunction = event['function'] as String?;
          _debugVariables = event['variables'] as List<dynamic>;
        });
        if (event['path'] case final String path) {
          unawaited(_openFile(path, line: event['line'] as int));
        }
    }
  }

  void _debugCommand(String command) {
    _debugProcess?.stdin.writeln(command);
  }

  void _runFromToolbar() {
    _runProject(
      launch: true,
      debug: !_flutter && _editor.breakpointArguments.isNotEmpty,
    );
  }

  Future<void> _openProjectInXcode() async {
    final root = _projectRoot;
    final target = _target.text.trim();
    if (root == null || !_isXcodeContainer(target) || _busy) return;
    try {
      await _editor.saveAll();
      if (!mounted || _projectRoot != root) return;
      await _action(
        ['xcode', '--source', root, _xcodeTargetFlag(target), target],
        'Opening Xcode…',
        (output) =>
            '${context.tr('Project copy opened in Xcode')} · ${output.trim()}',
      );
    } catch (error) {
      if (mounted) _notice('$error');
    }
  }

  Future<void> _library() async {
    const snippets = {
      'Text': 'Text("Hello, world!")',
      'Button': 'Button("Continue") {\n    \n}',
      'Image': 'Image(systemName: "star")',
      'TextField': 'TextField("Name", text: \$name)',
      'VStack': 'VStack {\n    Text("Hello")\n}',
      'HStack':
          'HStack {\n    Image(systemName: "star")\n    Text("Favorite")\n}',
      'List': 'List {\n    Text("Item")\n}',
      'Spacer': 'Spacer()',
      'Divider': 'Divider()',
      'NavigationStack': 'NavigationStack {\n    Text("Home")\n}',
    };
    var query = '';
    final story = _editor.storyboard != null;
    final objects = story ? storyboardObjects : snippets;
    final insert =
        (story || _editor.selectedPath?.endsWith('.swift') == true) &&
        !_packingSource;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(context.tr('Object Library')),
          content: SizedBox(
            width: 360,
            height: 320,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  onChanged: (s) => update(() => query = s.toLowerCase()),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: context.tr(
                      story ? 'Find a control' : 'Find a SwiftUI view',
                    ),
                  ),
                ),
                if (!insert)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      context.tr('Open a Swift file to insert a view.'),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final item in objects.entries.where(
                        (e) => e.key.toLowerCase().contains(query),
                      ))
                        ListTile(
                          dense: true,
                          title: Text(item.key),
                          subtitle: story
                              ? null
                              : Text(item.value.split('\n').first),
                          enabled: insert,
                          onTap: () => Navigator.pop(dialog, item.value),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(context.tr('Close')),
            ),
          ],
        ),
      ),
    );
    if (mounted && choice != null) {
      if (story) {
        _editor.addStoryObject(choice);
      } else {
        _editor.insertSnippet(choice);
      }
    }
  }

  Widget _activityIcon(
    IconData icon, {
    required double size,
    required bool active,
    Color? color,
  }) {
    if (!active || MediaQuery.disableAnimationsOf(context)) {
      return Icon(active ? Icons.sync_rounded : icon, size: size, color: color);
    }
    return SizedBox.square(
      dimension: size,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: CircularProgressIndicator(
          strokeWidth: 1.7,
          strokeCap: StrokeCap.round,
          color: color ?? GlassPalette.of(context).muted,
        ),
      ),
    );
  }

  Widget _icon(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool selected = false,
    bool active = false,
  }) => IconButton(
    tooltip: context.tr(label),
    onPressed: action,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(30),
      minimumSize: const Size.square(28),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: selected
          ? GlassPalette.of(context).ink
          : GlassPalette.of(context).muted,
    ),
    icon: _activityIcon(icon, size: 17, active: active),
  );

  Future<void> _saveAll() async {
    if (_packingSource) return;
    try {
      await _editor.saveAll();
    } catch (error) {
      if (mounted) _notice('$error');
    }
  }

  void _toggleMenus() {
    if (_menuController.isOpen) {
      _menuController.close();
      _menuToggleFocus.requestFocus();
    } else {
      _menuController.open();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _menuController.isOpen) _firstMenuFocus.requestFocus();
      });
    }
  }

  Future<void> _toggleFullscreen() async {
    try {
      await windowChannel.invokeMethod<void>('toggleFullscreen');
    } on PlatformException {
      if (mounted) _notice(context.tr('Window mode could not be changed.'));
    }
  }

  void _keyboardHelp() {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('Keyboard shortcuts')),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (name, keys) in [
                  ('Workspace actions', 'F10'),
                  ('Open Project…', 'Ctrl+O'),
                  ('Go to file…', 'Ctrl+P'),
                  ('Find in project', 'Ctrl+Shift+F'),
                  ('Save all', 'Ctrl+Shift+S'),
                  ('Show navigator', 'Ctrl+0'),
                  ('Toggle bottom panel', 'Ctrl+Shift+Y'),
                  ('File Inspector', 'Ctrl+Alt+0'),
                  ('Run on iPhone', 'Ctrl+R'),
                  ('Build iOS', 'Ctrl+B'),
                  ('Stop app', 'Ctrl+.'),
                  ('Next issue', 'F8'),
                  if (!_flutter) ...[
                    ('Debug with LLDB', 'F5'),
                    ('Breakpoint', 'F9'),
                  ],
                  ('Toggle full screen', 'F11'),
                  ('Settings', 'Ctrl+,'),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.tr(name),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          keys,
                          style: TextStyle(
                            fontSize: 12,
                            color: GlassPalette.of(c).muted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(c.tr('Close')),
          ),
        ],
      ),
    );
  }

  bool get _controlsAvailable =>
      !_busy &&
      !_stoppingVM &&
      !_choosingProject &&
      !_openingProject &&
      !_closingProject &&
      !_startingBuild &&
      !_openingConsole;

  bool get _canBuild => _controlsAvailable && !_loadingSchemes;

  VoidCallback? get _stopAction =>
      _debugProcess != null || (_controlsAvailable && _runningBundle != null)
      ? _stopApp
      : null;

  VoidCallback? get _macConsoleAction =>
      !_openingConsole &&
          !_stoppingVM &&
          (!_busy || _waitingForLogin || _vmState == 'running')
      ? _openMacOSConsole
      : null;

  void _openTool(_WorkspaceTool tool) {
    if (_activeTool == tool) return;
    setState(() {
      _toolTabs.add(tool);
      _activeTool = tool;
      _showPanel = false;
    });
  }

  void _showEditor({bool focus = false}) {
    if (_activeTool == null) return;
    setState(() => _activeTool = null);
    if (focus) _editor.focusSelected();
  }

  void _closeTool(_WorkspaceTool tool) {
    final wasActive = _activeTool == tool;
    setState(() {
      _toolTabs.remove(tool);
      if (wasActive) _activeTool = null;
    });
    if (wasActive) _editor.focusSelected();
  }

  void _toggleOutput() {
    if (_showPanel) {
      _hidePanel();
      return;
    }
    _openPanel(_panelTab ?? WorkspacePanelTab.output);
  }

  void _openPanel(WorkspacePanelTab tab) {
    setState(() {
      _activeTool = null;
      if (MediaQuery.sizeOf(context).width < 585) {
        _showCanvas = _showInspector = false;
      }
      _panelTab = tab;
      _showPanel = true;
    });
  }

  void _hidePanel() {
    setState(() => _showPanel = false);
    if (_activeTool == null) _editor.focusSelected();
  }

  void _showSidebarTab(int index) {
    setState(() {
      _showFiles = true;
      if (MediaQuery.sizeOf(context).width < 900) {
        _showCanvas = _showInspector = false;
      }
      _sidebarIndex = index;
    });
    if (index == 0) _showEditor(focus: true);
    if (index == 1) _searchFocus.requestFocus();
  }

  void _quickOpen() {
    _showSidebarTab(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sidebarIndex == 0 && _showFiles) {
        _filterFocus.requestFocus();
      }
    });
  }

  Widget _workspaceMenu(String root) {
    final colors = GlassPalette.of(context);
    final canSwitch = _controlsAvailable && !_editor.isSaving;
    const shortcuts = {
      'Settings': SingleActivator(LogicalKeyboardKey.comma, control: true),
      'Open Project…': SingleActivator(LogicalKeyboardKey.keyO, control: true),
      'Save all': SingleActivator(
        LogicalKeyboardKey.keyS,
        control: true,
        shift: true,
      ),
      'Go to file…': SingleActivator(LogicalKeyboardKey.keyP, control: true),
      'Find in project': SingleActivator(
        LogicalKeyboardKey.keyF,
        control: true,
        shift: true,
      ),
      'Object Library': SingleActivator(
        LogicalKeyboardKey.keyL,
        control: true,
        shift: true,
      ),
      'Toggle full screen': SingleActivator(LogicalKeyboardKey.f11),
      'Debug with LLDB': SingleActivator(LogicalKeyboardKey.f5),
      'Build iOS': SingleActivator(LogicalKeyboardKey.keyB, control: true),
      'Run on iPhone': SingleActivator(LogicalKeyboardKey.keyR, control: true),
      'Stop app': SingleActivator(LogicalKeyboardKey.period, control: true),
    };
    final menus = <String, List<(String, IconData, VoidCallback?)>>{
      'View': [
        ('Toggle full screen', Icons.fullscreen, _toggleFullscreen),

        (
          _showFiles ? 'Hide project sidebar' : 'Show project sidebar',
          Icons.view_sidebar_outlined,
          _toggleNavigator,
        ),
        (
          'Issues',
          Icons.warning_amber_rounded,
          () => _openPanel(WorkspacePanelTab.warnings),
        ),
        (
          'Dependencies',
          Icons.inventory_2_outlined,
          () => _openPanel(WorkspacePanelTab.dependencies),
        ),
        ('Canvas', Icons.phone_iphone_outlined, _toggleRight),
        (
          'Build output',
          Icons.splitscreen_outlined,
          () => _openPanel(WorkspacePanelTab.output),
        ),
        (
          'File Inspector',
          Icons.view_sidebar_rounded,
          () => _toggleRight(inspector: true),
        ),
      ],
      'Build': [
        (
          'Build iOS',
          Icons.build_outlined,
          _canBuild ? () => _runProject(launch: false) : null,
        ),
        (
          'Refresh schemes',
          Icons.refresh_rounded,
          _canBuild ? () => _refreshSchemes(refresh: true) : null,
        ),

        (
          'Run on iPhone',
          Icons.play_arrow_rounded,
          _canBuild ? _runFromToolbar : null,
        ),
        ('Stop app', Icons.stop_rounded, _stopAction),
        (
          'Debug with LLDB',
          Icons.bug_report_outlined,
          _canBuild && !_flutter
              ? () => _runProject(launch: true, debug: true)
              : null,
        ),
        (
          'Refresh devices',
          Icons.refresh_rounded,
          _controlsAvailable ? _findDevices : null,
        ),
      ],
      'Tools': [
        ('Object Library', Icons.add, _library),

        (
          'Check connection',
          Icons.link_rounded,
          _controlsAvailable && !_checkingGuest
              ? () => _refreshVM(checkConnection: true)
              : null,
        ),
        ('Open macOS Console', Icons.monitor_outlined, _macConsoleAction),
        (
          'Open Xcode',
          Icons.open_in_new_rounded,
          _controlsAvailable
              ? () =>
                    _action(['xcode'], 'Opening Xcode…', (_) => 'Xcode opened.')
              : null,
        ),
        if (!_flutter && _isXcodeContainer(_target.text.trim()))
          (
            'Open project copy in Xcode',
            Icons.folder_open_outlined,
            _controlsAvailable ? _openProjectInXcode : null,
          ),
        (
          'Shut down macOS',
          Icons.power_settings_new,
          _controlsAvailable && !_stoppingVM && _vmState == 'running'
              ? _stopVM
              : null,
        ),
      ],
    };
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size(0, 31),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      foregroundColor: colors.ink,
      textStyle: const TextStyle(fontFamily: 'Segoe UI', fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final menuStyle = MenuStyle(
      backgroundColor: WidgetStatePropertyAll(colors.menu),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(2),
      shadowColor: const WidgetStatePropertyAll(Color(0x36000000)),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
      minimumSize: const WidgetStatePropertyAll(Size(268, 0)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colors.hairline),
        ),
      ),
    );
    Widget item(
      String label,
      IconData icon,
      VoidCallback? action, {
      Widget? trailing,
    }) => MenuItemButton(
      focusNode: label == 'Open Project…' ? _firstMenuFocus : null,
      style: buttonStyle,
      onPressed: action,
      shortcut: shortcuts[label],
      leadingIcon: Icon(icon, size: 15, color: colors.muted),
      trailingIcon: trailing,
      child: Text(context.tr(label)),
    );
    final divider = Divider(
      height: 9,
      indent: 5,
      endIndent: 5,
      color: colors.hairline,
    );
    return MenuAnchor(
      controller: _menuController,
      childFocusNode: _menuToggleFocus,
      alignmentOffset: const Offset(0, 4),
      style: menuStyle,
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('menu-project-settings'),
          style: buttonStyle,
          onPressed: _controlsAvailable ? _configureProject : null,
          leadingIcon: const Icon(Icons.view_in_ar_outlined, size: 18),
          trailingIcon: Icon(
            Icons.settings_outlined,
            size: 16,
            color: colors.muted,
          ),
          child: Tooltip(
            message: root,
            child: SizedBox(
              width: 175,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _baseName(root),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      [
                        _flutter ? 'Flutter' : 'Xcode',
                        context.tr('Project settings'),
                      ].join(' · '),
                      style: TextStyle(color: colors.muted, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        divider,
        item(
          'Open Project…',
          Icons.folder_open_outlined,
          canSwitch ? _chooseProject : null,
        ),
        SubmenuButton(
          style: buttonStyle,
          menuStyle: menuStyle,
          leadingIcon: Icon(Icons.history, size: 16, color: colors.muted),
          menuChildren: [
            for (final project in _recent)
              MenuItemButton(
                style: buttonStyle,
                onPressed: canSwitch
                    ? () => _openProject(project.path, fromRecent: true)
                    : null,
                child: Tooltip(
                  message: project.path,
                  child: SizedBox(
                    width: 245,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            project.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            divider,
            item(
              'Open project launcher',
              Icons.home_outlined,
              canSwitch ? _returnToLauncher : null,
            ),
          ],
          child: Text(context.tr('Recent Projects')),
        ),
        item('Save all', Icons.save_outlined, _packingSource ? null : _saveAll),
        divider,
        item('Go to file…', Icons.description_outlined, _quickOpen),
        item('Find in project', Icons.search, () => _showSidebarTab(1)),
        divider,
        item(
          'Devices',
          Icons.phone_iphone_outlined,
          () => _openTool(_WorkspaceTool.devices),
        ),
        item(
          'Simulator',
          Icons.open_in_new,
          _stoppingVM ? null : _openSimulatorWindow,
        ),
        item(
          'macOS Connection',
          Icons.monitor_outlined,
          () => DesktopWindow.showSettings(context, connection: true),
          trailing: _guestConnected == true
              ? Text(
                  context.tr('Connected'),
                  style: TextStyle(fontSize: 12, color: colors.success),
                )
              : Tooltip(
                  message: _vmState,
                  child: Icon(
                    _guestConnected == false
                        ? Icons.link_off
                        : Icons.help_outline,
                    color: colors.muted,
                    size: 16,
                  ),
                ),
        ),
        divider,
        for (final menu in menus.entries)
          SubmenuButton(
            style: buttonStyle,
            menuStyle: menuStyle,
            leadingIcon: Icon(
              switch (menu.key) {
                'View' => Icons.view_sidebar_outlined,
                'Build' => Icons.build_outlined,
                _ => Icons.tune,
              },
              size: 15,
              color: colors.muted,
            ),
            menuChildren: [
              for (final (label, icon, action) in menu.value)
                item(label, icon, action),
            ],
            child: Text(context.tr(menu.key)),
          ),
        divider,
        item('Keyboard shortcuts', Icons.keyboard_outlined, _keyboardHelp),
        item(
          'Settings',
          Icons.settings_outlined,
          () => DesktopWindow.showSettings(context),
        ),
      ],
      builder: (context, controller, child) => Tooltip(
        message: context.tr('Workspace actions'),
        child: TextButton(
          key: const ValueKey('workspace-menu'),
          focusNode: _menuToggleFocus,
          style: TextButton.styleFrom(
            backgroundColor: controller.isOpen ? colors.well : null,
            minimumSize: const Size(54, 32),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const PomeMark(size: 21),
              const SizedBox(width: 5),
              Icon(
                controller.isOpen
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                size: 15,
                color: colors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragRegion() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onDoubleTap: widget.fullscreen
        ? _toggleFullscreen
        : () => windowChannel.invokeMethod<void>('toggleMaximize'),
    onPanStart: (details) {
      if (!widget.fullscreen && details.kind == PointerDeviceKind.mouse) {
        windowChannel.invokeMethod<void>('dragWorkspace');
      }
    },
  );

  Set<String> get _schemeChoices => {
    if (_flutter) '',
    ..._schemes.where((name) => name.isNotEmpty),
    if (_scheme.text.isNotEmpty) _scheme.text,
  };

  void _selectScheme(String name) => setState(() {
    _scheme.text = name;
    _manualScheme = !_flutter && !_schemes.contains(name);
  });

  PopupMenuItem<VoidCallback> _choice(
    String text,
    VoidCallback select, {
    bool selected = false,
    IconData? icon,
  }) => PopupMenuItem(
    height: 34,
    value: select,
    child: Row(
      children: [
        SizedBox(
          width: 22,
          child: selected || icon != null
              ? Icon(selected ? Icons.check : icon, size: 16)
              : null,
        ),
        Expanded(
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );

  Widget _targetSelectors() {
    final colors = GlassPalette.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StudioSelector(
              key: const ValueKey('studio-scheme'),
              label: 'Scheme',
              value: _currentSchemeLabel,
              icon: Icons.view_in_ar_outlined,
              enabled: _canBuild,
              items: (_) => [
                for (final name in _schemeChoices)
                  _choice(
                    _schemeLabel(name),
                    () => _selectScheme(name),
                    selected: _scheme.text == name,
                  ),
                if (_schemeChoices.isNotEmpty) const PopupMenuDivider(),
                _choice(
                  context.tr('Refresh schemes'),
                  () => _refreshSchemes(refresh: true),
                  icon: Icons.refresh,
                ),
                _choice(
                  context.tr('Project settings'),
                  _configureProject,
                  icon: Icons.tune,
                ),
              ],
            ),
          ),
          VerticalDivider(
            width: 1,
            indent: 6,
            endIndent: 6,
            color: colors.muted.withValues(alpha: .4),
          ),
          Expanded(
            child: StudioSelector(
              key: const ValueKey('studio-device'),
              label: 'Device',
              value: _currentSimulatorLabel,
              icon: Icons.phone_iphone_outlined,
              enabled: _controlsAvailable,
              items: (_) => [
                _choice(
                  context.tr('Automatic'),
                  () => setState(() => _device = null),
                  selected: _device == null,
                ),
                for (final device in _devices)
                  _choice(
                    '${_deviceLabel(device)} · ${device.state}',
                    () => setState(() => _device = device.id),
                    selected: _device == device.id,
                  ),
                const PopupMenuDivider(),
                _choice(
                  context.tr('Refresh devices'),
                  _findDevices,
                  icon: Icons.refresh,
                ),
                _choice(
                  context.tr('Devices'),
                  () => _openTool(_WorkspaceTool.devices),
                  icon: Icons.devices_outlined,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _toggleNavigator() {
    if (_explicitRight &&
        _activeTool == null &&
        (_showCanvas || _showInspector) &&
        MediaQuery.sizeOf(context).width < 900) {
      _showSidebarTab(_sidebarIndex);
      return;
    }
    setState(() => _showFiles = !_showFiles);
  }

  void _toggleRight({bool inspector = false}) {
    setState(() {
      if (!_explicitRight && MediaQuery.sizeOf(context).width < 900) {
        _showCanvas = _showInspector = false;
      }
      _explicitRight = true;
      _activeTool = null;
      if (inspector) {
        _showInspector = !_showInspector;
        _showCanvas = false;
      } else {
        _showCanvas = !_showCanvas;
        _showInspector = false;
      }
    });
  }

  Widget _runStrip(double width) {
    final colors = GlassPalette.of(context);
    final compact = width < 455;
    final debugging = _debugProcess != null;
    final running = _runningBundle != null && !debugging && !_startingBuild;
    final label = debugging ? (_debugStopped ? 'Continue' : 'Pause') : 'Run';
    final scaled = MediaQuery.textScalerOf(context).scale(13) > 16;
    final text = !compact && !scaled;
    return SizedBox(
      height: 31,
      width: width,
      child: Row(
        children: [
          Expanded(child: _targetSelectors()),
          const SizedBox(width: 8),
          Tooltip(
            message: context.tr(debugging ? label : 'Run on iPhone'),
            child: FilledButton(
              key: const ValueKey('studio-run'),
              onPressed: debugging
                  ? () => _debugCommand(_debugStopped ? 'continue' : 'pause')
                  : _canBuild
                  ? _runFromToolbar
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                minimumSize: const Size(32, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.symmetric(horizontal: text ? 12 : 6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _activityIcon(
                    debugging && !_debugStopped
                        ? Icons.pause
                        : Icons.play_arrow_rounded,
                    active: _activeBuild == _BuildMode.run && !debugging,
                    size: 18,
                  ),
                  if (text) ...[
                    const SizedBox(width: 4),
                    Text(
                      context.tr(label),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (running && width >= 500 && !scaled)
            Tooltip(
              message: context.tr('Open Simulator Window'),
              child: TextButton.icon(
                onPressed: _stoppingVM ? null : _openSimulatorWindow,
                style: TextButton.styleFrom(
                  foregroundColor: colors.success,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                icon: const Icon(Icons.open_in_new, size: 15),
                label: Text(
                  context.tr('Running'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          if (_stopAction != null)
            _icon('Stop app', Icons.stop_rounded, _stopAction),
          if (text && !running && !debugging)
            Tooltip(
              message: context.tr('Build iOS'),
              child: TextButton.icon(
                onPressed: _canBuild ? () => _runProject(launch: false) : null,
                style: TextButton.styleFrom(
                  foregroundColor: colors.ink,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                ),
                icon: _activityIcon(
                  Icons.hardware_outlined,
                  size: 17,
                  active: _activeBuild == _BuildMode.build,
                ),
                label: Text(
                  context.tr('Build'),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            )
          else
            _icon(
              'Build iOS',
              Icons.hardware_outlined,
              _canBuild ? () => _runProject(launch: false) : null,
              active: _activeBuild == _BuildMode.build,
            ),
          if (!_flutter && width >= 400)
            _icon(
              'Debug with LLDB',
              Icons.bug_report_outlined,
              _canBuild ? () => _runProject(launch: true, debug: true) : null,
            ),
        ],
      ),
    );
  }

  Widget _studioTitle(String root, double width) {
    final colors = GlassPalette.of(context);
    final windows = AppearancePreferences.of(context).windowsControls;
    final stacked = width < (windows ? 1050 : 860);
    final margin = windows ? 322.0 : 192.0;
    final navigatorVisible =
        _showFiles &&
        (width >= 900 ||
            _activeTool != null ||
            !_explicitRight ||
            (!_showCanvas && !_showInspector));
    final controls = WorkspaceWindowControls(
      maximized: widget.maximized,
      maximizeHovered: widget.maximizeHovered,
      fullscreen: widget.fullscreen,
      onFullscreen: _toggleFullscreen,
      onClose: _controlsAvailable ? _returnToLauncher : null,
    );
    return Material(
      key: const ValueKey('studio-header'),
      color: colors.toolbar,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(child: _dragRegion()),
                Row(
                  children: [
                    const SizedBox(width: 13),
                    if (!windows) ...[controls, const SizedBox(width: 7)],
                    _workspaceMenu(root),
                    const Spacer(),
                    if (width >= (windows ? 480 : 365)) ...[
                      Transform.flip(
                        flipX: true,
                        child: _icon(
                          navigatorVisible
                              ? 'Hide project sidebar'
                              : 'Show project sidebar',
                          Icons.view_sidebar_outlined,
                          _toggleNavigator,
                          selected: navigatorVisible,
                        ),
                      ),
                      _icon(
                        'Toggle bottom panel',
                        Icons.splitscreen_outlined,
                        _toggleOutput,
                        selected: _showPanel,
                      ),
                      _icon(
                        'Canvas',
                        Icons.view_sidebar_outlined,
                        _toggleRight,
                        selected:
                            _showCanvas &&
                            (_explicitRight || width >= 900) &&
                            _activeTool == null,
                      ),
                      const VerticalDivider(
                        width: 12,
                        indent: 15,
                        endIndent: 15,
                      ),
                      _icon(
                        'Switch theme',
                        Theme.of(context).brightness == Brightness.dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        () => windowChannel.invokeMethod<void>(
                          'setAppearance',
                          Theme.of(context).brightness == Brightness.dark
                              ? 'light'
                              : 'dark',
                        ),
                      ),
                    ],
                    if (width >= (windows ? 310 : 330))
                      _icon(
                        'Settings',
                        Icons.settings_outlined,
                        () => DesktopWindow.showSettings(context),
                      ),
                    if (windows) controls else const SizedBox(width: 12),
                  ],
                ),
                if (!stacked)
                  _runStrip((width - 2 * margin).clamp(390.0, 510.0)),
              ],
            ),
          ),
          if (stacked)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _runStrip((width - 16).clamp(0.0, 510.0)),
            ),
        ],
      ),
    );
  }

  Widget _documentTabs() {
    final colors = GlassPalette.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Container(
      height: 41,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ProjectEditorTabs(
              controller: _editor,
              dragRegion: const SizedBox.shrink(),
              filesActive: _activeTool == null,
              onSelectFile: _showEditor,
              tools: [
                for (final tool in _toolTabs)
                  EditorTitleTab(
                    key: ValueKey(tool),
                    title: context.tr(tool.label),
                    icon: tool.icon,
                    selected: _activeTool == tool,
                    onSelect: () => _openTool(tool),
                    closeLabel: context.tr(
                      tool == _WorkspaceTool.builds
                          ? 'Close Builds'
                          : 'Close Devices',
                    ),
                    onClose: () => _closeTool(tool),
                  ),
              ],
            ),
          ),
          if (!narrow) _icon('Quick open', Icons.search, _quickOpen),
          if (!narrow)
            _icon(
              'File Inspector',
              Icons.view_sidebar_rounded,
              () => _toggleRight(inspector: true),
              selected: _showInspector,
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _executionStatus(
    IconData icon,
    String label,
    Color color, {
    bool active = false,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _activityIcon(icon, size: 16, color: color, active: active),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          context.tr(label),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  Widget _connectionStatus() {
    final colors = GlassPalette.of(context);
    final (icon, label, color) = switch ((
      _stoppingVM,
      _vmState,
      _guestConnected,
      _waitingForLogin || _needsDesktopLogin,
    )) {
      (true, _, _, _) => (
        Icons.sync_rounded,
        'macOS disconnecting…',
        colors.muted,
      ),
      (_, _, _, true) => (
        Icons.login_rounded,
        'macOS sign-in required',
        colors.muted,
      ),
      (_, 'running', _, _) when _checkingGuest => (
        Icons.sync_rounded,
        'Checking macOS…',
        colors.muted,
      ),
      (_, 'running', true, _) => (
        Icons.link_rounded,
        'macOS connected',
        colors.success,
      ),
      (_, 'running', false, _) => (
        Icons.link_off_rounded,
        'macOS disconnected',
        colors.muted,
      ),
      (_, 'running', null, _) => (
        Icons.help_outline_rounded,
        'macOS running · SSH unverified',
        colors.muted,
      ),
      (_, 'stopped', _, _) => (
        Icons.power_off_outlined,
        'macOS stopped',
        colors.muted,
      ),
      _ => (
        Icons.help_outline_rounded,
        'macOS status unavailable',
        colors.muted,
      ),
    };
    final text = context.tr(label);
    return Tooltip(
      message: _stoppingVM
          ? '$_vm · $text\n${context.message(_status)}'
          : '$_vm · $text',
      child: Semantics(
        liveRegion: true,
        child: _executionStatus(
          icon,
          label,
          color,
          active: icon == Icons.sync_rounded,
        ),
      ),
    );
  }

  String _schemeLabel(String value) =>
      value.isNotEmpty ? value : context.tr('Flutter default');

  String get _currentSchemeLabel => !_flutter && _scheme.text.isEmpty
      ? context.tr(_loadingSchemes ? 'Loading schemes…' : 'Choose a scheme')
      : _schemeLabel(_scheme.text);

  String get _currentSimulatorLabel =>
      _devices
          .where((device) => device.id == _device)
          .map((device) => device.name)
          .firstOrNull ??
      context.tr('Automatic');

  Widget _targetOption(String label, bool selected, VoidCallback? action) {
    final colors = GlassPalette.of(context);
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: ListTile(
        enabled: action != null,
        selected: selected,
        selectedColor: colors.ink,
        selectedTileColor: colors.well,
        minTileHeight: 35,
        contentPadding: const EdgeInsets.symmetric(horizontal: 9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        title: Text(label, style: const TextStyle(fontSize: 14)),
        trailing: SizedBox.square(
          dimension: 18,
          child: selected
              ? Icon(Icons.check_rounded, size: 17, color: colors.ink)
              : null,
        ),
        onTap: action,
      ),
    );
  }

  Widget _runTargetPage() {
    final colors = GlassPalette.of(context);
    final schemes = _schemeChoices;
    Widget section(String title, Widget refresh, List<Widget> options) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(context.tr(title), style: sectionTitle)),
                refresh,
              ],
            ),
            const SizedBox(height: 6),
            Material(
              color: colors.field,
              borderRadius: BorderRadius.circular(7),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(children: options),
              ),
            ),
          ],
        );
    final schemeOptions = section(
      'Scheme',
      _icon(
        'Refresh schemes',
        Icons.refresh_rounded,
        _canBuild ? () => _refreshSchemes(refresh: true) : null,
        active: _loadingSchemes,
      ),
      [
        if (schemes.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              context.tr(
                _loadingSchemes ? 'Loading schemes…' : 'No schemes found',
              ),
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          ),
        for (final name in schemes)
          _targetOption(
            _schemeLabel(name),
            name == _scheme.text,
            _canBuild ? () => _selectScheme(name) : null,
          ),
      ],
    );
    final simulatorOptions = section(
      'Simulator',
      _icon(
        'Refresh devices',
        Icons.refresh_rounded,
        _controlsAvailable ? _findDevices : null,
        active: _refreshingDevices,
      ),
      [
        _targetOption(
          context.tr('Automatic'),
          _device == null,
          _controlsAvailable ? () => setState(() => _device = null) : null,
        ),
        for (final device in _devices)
          _targetOption(
            _deviceLabel(device),
            _device == device.id,
            _controlsAvailable
                ? () => setState(() => _device = device.id)
                : null,
          ),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 750),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    context.tr('Run target'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, bounds) => bounds.maxWidth < 520
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          schemeOptions,
                          const SizedBox(height: 14),
                          simulatorOptions,
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: schemeOptions),
                          const SizedBox(width: 18),
                          Expanded(child: simulatorOptions),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _deviceLabel(Device device) {
    final label = '${device.name} · ${device.runtime}';
    final duplicate = _devices.any(
      (other) =>
          other.id != device.id &&
          other.name == device.name &&
          other.runtime == device.runtime,
    );
    return duplicate ? '$label · ${device.id.split('-').first}' : label;
  }

  Widget _buildStatus() {
    final colors = GlassPalette.of(context);
    final (icon, label, color) = switch ((_activeBuild, _lastBuildSucceeded)) {
      (_BuildMode.run, _) => (
        Icons.sync_rounded,
        'Run in progress',
        colors.muted,
      ),
      (_BuildMode.build, _) => (
        Icons.sync_rounded,
        'Build in progress',
        colors.muted,
      ),
      (_, true) when _debugProcess != null => (
        Icons.bug_report_outlined,
        _debugStopped ? 'Paused in debugger' : 'Running in debugger',
        colors.success,
      ),
      (_, true) when _runningBundle != null => (
        Icons.play_arrow_rounded,
        'Running',
        colors.success,
      ),
      (_, true) => (
        Icons.check_circle_outline_rounded,
        'Last build succeeded',
        colors.success,
      ),
      (_, false) => (
        Icons.error_outline_rounded,
        'Last build failed',
        Theme.of(context).colorScheme.error,
      ),
      _ => (Icons.history_rounded, 'No build yet', colors.muted),
    };
    return Tooltip(
      message: _startingBuild || _lastBuildDetail == null
          ? context.message(_status)
          : context.message(_lastBuildDetail!),
      child: Semantics(
        liveRegion: true,
        child: _executionStatus(icon, label, color, active: _startingBuild),
      ),
    );
  }

  void _nextIssue() {
    final issues = _buildLog.issues
        .where((e) => e.relativeFile != null && (e.line ?? 0) > 0)
        .toList();
    _openPanel(WorkspacePanelTab.warnings);
    if (issues.isEmpty) return;
    final index = _lastIssue == null ? -1 : issues.indexOf(_lastIssue!);
    _lastIssue = issues[(index + 1) % issues.length];
    _openLocation(_lastIssue!);
  }

  Widget _workspaceStatusBar() {
    final colors = GlassPalette.of(context);
    final error = _lastBuildSucceeded == false && !_startingBuild
        ? _buildLog.primaryError
        : null;
    final file = error?.relativeFile?.split('/').last;
    final line = error?.line;
    final operation =
        !_stoppingVM && (_busy || _failed && _status != _lastBuildDetail);
    return Material(
      key: const ValueKey('workspace-status-bar'),
      color: colors.toolbar,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              final narrow = bounds.maxWidth < 660;
              final status = Row(
                children: [
                  Flexible(
                    child: InkWell(
                      onTap: _waitingForLogin || _needsDesktopLogin
                          ? _macConsoleAction
                          : () => DesktopWindow.showSettings(
                              context,
                              connection: true,
                            ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 208),
                        child: _connectionStatus(),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 18, indent: 6, endIndent: 6),
                  Flexible(
                    child: InkWell(
                      onTap: () => _openPanel(WorkspacePanelTab.output),
                      child: _buildStatus(),
                    ),
                  ),
                  if (file != null && line != null)
                    Flexible(
                      child: Tooltip(
                        message: context.tr('Jump to first build error'),
                        child: TextButton(
                          onPressed: () => _openLocation(error!),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            '$file:$line',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  if (operation)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Tooltip(
                          message: context.message(_status),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              context.message(_status),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: _failed
                                    ? Theme.of(context).colorScheme.error
                                    : colors.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  children: [
                    if (narrow) SizedBox(height: 26, child: status),
                    SizedBox(
                      height: 29,
                      child: Row(
                        children: [
                          if (!narrow) ...[
                            if (bounds.maxWidth >= 1080 &&
                                !operation &&
                                file == null)
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 440,
                                ),
                                child: status,
                              )
                            else
                              Expanded(flex: 3, child: status),
                            const VerticalDivider(
                              width: 12,
                              indent: 6,
                              endIndent: 6,
                            ),
                          ],
                          ListenableBuilder(
                            listenable: _buildLog,
                            builder: (_, _) => Tooltip(
                              message: "${context.tr('Issues')} · F8",
                              child: TextButton(
                                onPressed: () =>
                                    _openPanel(WorkspacePanelTab.warnings),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.muted,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      size: 14,
                                      color: _buildLog.errorCount > 0
                                          ? Theme.of(context).colorScheme.error
                                          : colors.muted,
                                    ),
                                    Text(
                                      ' ${_buildLog.errorCount}   ',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Icon(
                                      Icons.warning_amber_outlined,
                                      size: 15,
                                      color:
                                          _buildLog.issueCount >
                                              _buildLog.errorCount
                                          ? (Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? const Color(0xffedc17c)
                                                : const Color(0xff855100))
                                          : colors.muted,
                                    ),
                                    Text(
                                      ' ${_buildLog.issueCount - _buildLog.errorCount}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListenableBuilder(
                              listenable: _editor,
                              builder: (_, _) => Text(
                                _editor.selectedPath == null ||
                                        _activeTool != null
                                    ? ''
                                    : [
                                        _editor.cursorPosition,
                                        if (bounds.maxWidth >= 950) 'UTF-8',
                                        if (bounds.maxWidth >= 1100)
                                          _editor.lineEndings,
                                      ].join('    '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: colors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                          const VerticalDivider(
                            width: 16,
                            indent: 6,
                            endIndent: 6,
                          ),
                          if (bounds.maxWidth >= 950 && _activeTool == null)
                            Tooltip(
                              message: context.tr('Open Simulator Window'),
                              child: TextButton.icon(
                                onPressed: _stoppingVM
                                    ? null
                                    : _openSimulatorWindow,
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.muted,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.open_in_new, size: 14),
                                label: Text(
                                  context.tr('Simulator'),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            )
                          else
                            _icon(
                              'Open Simulator Window',
                              Icons.open_in_new,
                              _stoppingVM ? null : _openSimulatorWindow,
                            ),
                          _icon(
                            _showPanel
                                ? 'Hide bottom panel'
                                : 'Show bottom panel',
                            Icons.splitscreen_outlined,
                            _toggleOutput,
                            selected: _showPanel,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget? _buildErrorSummary() {
    if (_lastBuildSucceeded != false || _startingBuild) return null;
    final error = _buildLog.primaryError;
    if (error == null) return null;
    final source = error.relativeFile;
    final line = error.line;
    final message = error.message.replaceFirst(
      RegExp(r'^.*?:\d+(?::\d+)?:\s*(?:fatal )?error:\s*'),
      '',
    );
    final colors = GlassPalette.of(context);
    final count = _buildLog.errorCount;
    final errorColor = Theme.of(context).colorScheme.error;
    return Container(
      color: colors.well,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: errorColor, size: 16),
          const SizedBox(width: 6),
          Tooltip(
            message: '$count ${context.tr(count == 1 ? 'error' : 'errors')}',
            child: Text(
              '$count ${context.tr(count == 1 ? 'error' : 'errors')}',
              style: TextStyle(color: errorColor, fontSize: 12),
            ),
          ),
          if (source != null && line != null) ...[
            const SizedBox(width: 3),
            Tooltip(
              message: context.tr('Jump to first build error'),
              child: TextButton(
                onPressed: () => _openLocation(error),
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Text(
                    '${source.split('/').last}:$line',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      decoration: TextDecoration.underline,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: message,
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.ink, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _output({bool inPanel = false}) {
    final console = BuildConsole(
      log: _buildLog,
      summary: inPanel ? null : _buildErrorSummary(),
      heading: inPanel
          ? null
          : Text(
              context.tr('Build output'),
              style: sectionTitle,
              overflow: TextOverflow.ellipsis,
            ),
      onOpenLocation: _openLocation,
    );
    return console;
  }

  Widget _debugView() {
    final console = _output(inPanel: true);
    return Column(
      children: [
        SizedBox(
          height: 28,
          child: Row(
            children: [
              _icon(
                _debugStopped ? 'Continue' : 'Pause',
                _debugStopped ? Icons.play_arrow : Icons.pause,
                () => _debugCommand(_debugStopped ? 'continue' : 'pause'),
              ),
              for (final (name, icon, command) in [
                ('Step over', Icons.redo, 'next'),
                ('Step into', Icons.south, 'in'),
                ('Step out', Icons.north, 'out'),
              ])
                _icon(
                  name,
                  icon,
                  _debugStopped ? () => _debugCommand(command) : null,
                ),
              Expanded(
                child: Text(
                  _debugStopped ? _debugFunction ?? 'LLDB' : 'LLDB',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  children: [
                    for (final v in _debugVariables)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: SelectableText(
                          '${v['name']}  ${v['type']}  ${v['value']}',
                          style: const TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: console),
            ],
          ),
        ),
      ],
    );
  }

  Widget _navigationItem(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool selected = false,
  }) {
    final colors = GlassPalette.of(context);
    return Semantics(
      key: ValueKey('workspace-nav-$label'),
      selected: selected,
      child: TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          foregroundColor: selected ? colors.ink : colors.muted,
          backgroundColor: selected ? colors.well : null,
          minimumSize: const Size(0, 28),
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          children: [
            if (label != 'Files') ...[
              Icon(icon, size: 16, color: colors.muted),
              const SizedBox(width: 7),
            ],
            Expanded(
              child: Text(
                context.tr(label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: label == 'Files' ? 12 : 13,
                  fontWeight: label == 'Files'
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _projectSidebar(String root, double width) {
    final colors = GlassPalette.of(context);
    return Material(
      color: colors.toolbar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.only(
              left: width >= 200 ? 10 : 3,
              right: width >= 200 ? 6 : 0,
            ),
            height: 41,
            child: Row(
              children: [
                Expanded(
                  child: _navigationItem(
                    'Files',
                    Icons.file_copy_outlined,
                    () => _showSidebarTab(0),
                  ),
                ),
                KeyedSubtree(
                  key: const ValueKey('workspace-nav-Search'),
                  child: _icon(
                    'Search',
                    Icons.search,
                    () => _showSidebarTab(1),
                    selected: _sidebarIndex == 1,
                  ),
                ),
                if (width >= 170)
                  _icon(
                    'Dependencies',
                    Icons.inventory_2_outlined,
                    () => _openPanel(WorkspacePanelTab.dependencies),
                  ),
                _icon(
                  'Project settings',
                  Icons.tune,
                  _controlsAvailable ? _configureProject : null,
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _sidebarIndex,
              children: [
                ListenableBuilder(
                  listenable: _editor,
                  builder: (_, _) => ProjectTree(
                    root: root,
                    selected: _editor.selectedPath,
                    onOpen: _openFile,
                    filterFocus: _filterFocus,
                    compact: true,
                  ),
                ),
                if (_sidebarIndex == 1)
                  ProjectSearch(
                    key: ValueKey(root),
                    root: root,
                    editor: _editor,
                    focusNode: _searchFocus,
                    onOpen: (hit) => _openFile(
                      hit.path,
                      line: hit.line,
                      column: hit.column,
                      fromBuild: false,
                    ),
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final tool in _WorkspaceTool.values)
            _navigationItem(
              tool.label,
              tool.icon,
              () => _openTool(tool),
              selected: _activeTool == tool,
            ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _studioRight(String root) {
    final colors = GlassPalette.of(context);
    return Material(
      color: colors.backdrop,
      child: Column(
        children: [
          Container(
            height: 41,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: colors.backdrop,
              border: Border(bottom: BorderSide(color: colors.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (label, preview) in [
                          ('Preview', true),
                          ('Inspector', false),
                        ])
                          TextButton(
                            onPressed: () => setState(() {
                              _explicitRight = true;
                              _showCanvas = preview;
                              _showInspector = !preview;
                            }),
                            style: studioTabStyle(
                              colors,
                              selected: preview == _showCanvas,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (preview) ...[
                                  const Icon(
                                    Icons.phone_iphone_outlined,
                                    size: 15,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  context.tr(label),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: preview == _showCanvas
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                _icon(
                  'Show simulator',
                  Icons.open_in_new,
                  _stoppingVM ? null : _openSimulatorWindow,
                ),
                _icon(
                  'Close',
                  Icons.close,
                  () => setState(() {
                    _showCanvas = false;
                    _showInspector = false;
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: _showCanvas
                ? WorkspaceCanvas(
                    deviceLabel: _currentSimulatorLabel,
                    root: root,
                    editor: _editor,
                    device: _device ?? _lastRunDevice,
                  )
                : FileInspector(root: root, editor: _editor),
          ),
        ],
      ),
    );
  }

  Widget _workspaceContent(String root, Widget editor) {
    final primary = IndexedStack(
      index: _activeTool == null ? 0 : _activeTool!.index + 1,
      sizing: StackFit.expand,
      children: [
        ExcludeFocus(excluding: _activeTool != null, child: editor),
        ExcludeFocus(
          excluding: _activeTool != _WorkspaceTool.builds,
          child: _toolTabs.contains(_WorkspaceTool.builds)
              ? _output()
              : const SizedBox.shrink(),
        ),
        ExcludeFocus(
          excluding: _activeTool != _WorkspaceTool.devices,
          child: _toolTabs.contains(_WorkspaceTool.devices)
              ? _runTargetPage()
              : const SizedBox.shrink(),
        ),
      ],
    );
    final tab = _panelTab;
    return LayoutBuilder(
      builder: (context, bounds) {
        final maxHeight = (bounds.maxHeight - 104).clamp(
          100.0,
          bounds.maxHeight,
        );
        final minHeight = (tab == WorkspacePanelTab.debug ? 175.0 : 138.0)
            .clamp(0.0, maxHeight);
        final height =
            (_panelHeight ??
                    (tab == WorkspacePanelTab.dependencies
                        ? 320.0
                        : tab == WorkspacePanelTab.debug
                        ? 255.0
                        : (bounds.maxHeight * .23).clamp(168.0, 260.0)))
                .clamp(minHeight, maxHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _documentTabs(),
            Expanded(child: primary),
            if (tab != null)
              Offstage(
                offstage: !_showPanel,
                child: SizedBox(
                  key: const ValueKey('workspace-bottom-panel'),
                  height: height,
                  child: ExcludeFocus(
                    excluding: !_showPanel,
                    child: Column(
                      children: [
                        StudioDivider(
                          key: const ValueKey('studio-resize-output'),
                          vertical: false,
                          move: (dy) => setState(
                            () => _panelHeight = (height - dy).clamp(
                              minHeight,
                              maxHeight,
                            ),
                          ),
                        ),
                        Expanded(
                          child: WorkspacePanel(
                            root: root,
                            xcodeTarget: _flutter ? null : _target.text.trim(),
                            flutter: _flutter,
                            tab: tab,
                            visible: _showPanel,
                            log: _buildLog,
                            output: _output(inPanel: true),
                            debug: _debugProcess == null ? null : _debugView(),
                            onOpenLocation: _openLocation,
                            onSelect: _openPanel,
                            onClose: _hidePanel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _workspaceArea(String root, BoxConstraints bounds) {
    final width = bounds.maxWidth;
    final colors = GlassPalette.of(context);
    final rightOpen =
        (_showCanvas || _showInspector) &&
        _activeTool == null &&
        (_explicitRight || width >= 900);
    final showLeft = _showFiles && (!rightOpen || width >= 900);
    final minLeft = width < 560 ? 132.0 : 175.0;
    final maxLeft = width < 560 ? 150.0 : (width * .30).clamp(175.0, 360.0);
    final left = (_leftWidth ?? width / 6).clamp(minLeft, maxLeft);
    final remaining = width - (showLeft ? left + 5 : 0);
    final maxRight = (remaining - 335).clamp(250.0, width);
    final right = (_rightWidth ?? width * .255).clamp(250.0, maxRight);
    final overlay = rightOpen && remaining < 585;
    final editor = ProjectEditor(
      controller: _editor,
      showTabs: false,
      projectLabel: showLeft && _sidebarIndex == 0 ? null : _baseName(root),
      saveEnabled: !_packingSource,
      diagnostics: _lastBuildSucceeded == false && !_startingBuild
          ? _buildLog
          : null,
      diagnosticsCapturedAt: _buildStartedAt,
    );
    final corners = BorderRadius.circular(9);
    return Material(
      color: colors.toolbar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _studioTitle(root, width),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: showLeft ? 0 : 8, right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Offstage(
                    offstage: !showLeft,
                    child: SizedBox(
                      width: left,
                      child: ExcludeFocus(
                        excluding: !showLeft,
                        child: _projectSidebar(root, left),
                      ),
                    ),
                  ),
                  if (showLeft)
                    StudioDivider(
                      vertical: true,
                      showLine: false,
                      move: (dx) => setState(
                        () => _leftWidth = (left + dx).clamp(minLeft, maxLeft),
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('studio-center'),
                    child: ClipRRect(
                      borderRadius: corners,
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: corners,
                          border: Border.all(color: colors.hairline),
                        ),
                        child: Material(
                          color: colors.surface,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: ExcludeFocus(
                                      excluding: overlay,
                                      child: _workspaceContent(root, editor),
                                    ),
                                  ),
                                  if (rightOpen && !overlay) ...[
                                    StudioDivider(
                                      vertical: true,
                                      move: (dx) => setState(
                                        () => _rightWidth = (right - dx).clamp(
                                          250.0,
                                          maxRight,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: right,
                                      child: _studioRight(root),
                                    ),
                                  ],
                                ],
                              ),
                              if (overlay) _studioRight(root),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final root = _projectRoot;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: root == null
          ? _launcher()
          : CallbackShortcuts(
              bindings: {
                if (_canBuild && !_flutter)
                  const SingleActivator(LogicalKeyboardKey.f5): () =>
                      _runProject(launch: true, debug: true),
                const SingleActivator(LogicalKeyboardKey.f8): _nextIssue,
                const SingleActivator(LogicalKeyboardKey.f10): _toggleMenus,
                const SingleActivator(LogicalKeyboardKey.f11):
                    _toggleFullscreen,
                if (widget.fullscreen)
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _toggleFullscreen,
                if (_controlsAvailable)
                  const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                      _chooseProject,
                const SingleActivator(
                  LogicalKeyboardKey.comma,
                  control: true,
                ): () =>
                    DesktopWindow.showSettings(context),
                const SingleActivator(
                  LogicalKeyboardKey.keyS,
                  control: true,
                  shift: true,
                ): _saveAll,
                const SingleActivator(LogicalKeyboardKey.digit0, control: true):
                    _toggleNavigator,
                const SingleActivator(
                  LogicalKeyboardKey.digit0,
                  control: true,
                  alt: true,
                ): () =>
                    _toggleRight(inspector: true),
                const SingleActivator(
                  LogicalKeyboardKey.keyY,
                  control: true,
                  shift: true,
                ): _toggleOutput,
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  control: true,
                  shift: true,
                ): () =>
                    _showSidebarTab(1),
                const SingleActivator(LogicalKeyboardKey.keyP, control: true):
                    _quickOpen,
                const SingleActivator(
                  LogicalKeyboardKey.keyK,
                  control: true,
                ): () =>
                    _showSidebarTab(1),
                const SingleActivator(
                  LogicalKeyboardKey.keyL,
                  control: true,
                  shift: true,
                ): _library,
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  control: true,
                ): () =>
                    _runFromToolbar(),
                const SingleActivator(
                  LogicalKeyboardKey.keyB,
                  control: true,
                ): () =>
                    _runProject(launch: false),
                const SingleActivator(LogicalKeyboardKey.period, control: true):
                    _stopApp,
              },
              child: Focus(
                autofocus: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final w = c.maxWidth < 355 ? 355.0 : c.maxWidth;
                          final h = c.maxHeight < 370 ? 370.0 : c.maxHeight;
                          final area = SizedBox(
                            width: w,
                            height: h,
                            child: LayoutBuilder(
                              builder: (_, size) => _workspaceArea(root, size),
                            ),
                          );
                          if (w == c.maxWidth && h == c.maxHeight) return area;
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SingleChildScrollView(child: area),
                          );
                        },
                      ),
                    ),
                    _workspaceStatusBar(),
                  ],
                ),
              ),
            ),
    );
  }
}
