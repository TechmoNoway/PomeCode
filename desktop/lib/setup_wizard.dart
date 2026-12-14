import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'connection_setup.dart';
import 'desktop_window.dart';
import 'language.dart';
import 'project_launcher.dart';
import 'setup_progress.dart';
import 'system_requirements.dart';
import 'vm_setup.dart';

class SetupWizard extends StatefulWidget {
  const SetupWizard({
    super.key,
    required this.store,
    required this.onExit,
    this.probe = checkWindows,
    this.connectionApi = const SetupConnectionApi(),
  });

  final SetupStore store;
  final SetupConnectionApi connectionApi;
  final VoidCallback onExit;
  final Future<List<SystemCheck>> Function() probe;

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  late SetupProgress _progress;
  bool _saving = false;
  bool _connecting = false;
  bool _saveFailed = false;
  bool _consoleFailed = false;
  Future<List<SystemCheck>>? _checks;

  @override
  void initState() {
    super.initState();
    final saved = widget.store.progress;
    _progress = saved.status == SetupStatus.finished
        ? const SetupProgress()
        : saved.move(saved.step);
    if (saved.status != SetupStatus.active) {
      _go(_progress);
    } else if (_progress.step == SetupStep.requirements) {
      _checks = widget.probe();
    }
  }

  Future<void> _go(SetupProgress next) async {
    if (_saving) return;
    setState(() => _saving = true);
    var failed = false;
    try {
      await widget.store.save(next);
    } on FileSystemException {
      failed = true;
    }
    if (!mounted) return;
    if (next.status != SetupStatus.active) {
      if (failed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Could not save setup progress.'))),
        );
      }
      widget.onExit();
      return;
    }
    setState(() {
      _saving = false;
      _saveFailed = failed;
      _progress = next;
      _checks = next.step == SetupStep.requirements ? widget.probe() : null;
    });
  }

  Widget _choice(SetupPath path, IconData icon, String title, String hint) {
    final colors = GlassPalette.of(context);
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: _saving
          ? null
          : () => _go(_progress.move(SetupStep.requirements, choice: path)),
      child: Row(
        children: [
          Icon(icon, size: 25, color: colors.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr(title),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  context.tr(hint),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.normal,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: colors.muted),
        ],
      ),
    );
  }

  Widget _welcome() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: PomeMark(size: 62)),
      const SizedBox(height: 8),
      _title('Welcome to PomeCode', center: true),
      const SizedBox(height: 22),
      _choice(
        SetupPath.create,
        Icons.add_to_queue,
        'Set up a new environment',
        'Check this PC and create a macOS VM with Reims.',
      ),
      const SizedBox(height: 10),
      _choice(
        SetupPath.existing,
        Icons.link,
        'Connect an existing environment',
        'Use a macOS VM already configured in Reims.',
      ),
    ],
  );

  Widget _title(String label, {bool center = false}) => Semantics(
    header: true,
    child: Text(
      context.tr(label),
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: const TextStyle(
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
    ),
  );

  Widget _row(SystemCheck check) {
    final colors = GlassPalette.of(context);
    final (icon, color) = switch (check.state) {
      CheckState.info => (Icons.info_outline, colors.muted),
      CheckState.unknown => (Icons.help_outline, colors.muted),
      CheckState.ready => (Icons.check_circle_outline, colors.success),
      CheckState.attention => (Icons.error_outline, colors.accent),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, color: color, size: 17),
          const SizedBox(width: 9),
          Expanded(
            flex: 4,
            child: Text(
              context.tr(check.label),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 7,
            child: Text(
              context.tr(check.value),
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 13, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _requirements(AsyncSnapshot<List<SystemCheck>> snapshot) {
    final waiting = snapshot.connectionState != ConnectionState.done;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _title('System requirements'),
            if (!waiting)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _checks = widget.probe();
                  });
                },
                icon: const Icon(Icons.refresh, size: 17),
                label: Text(context.tr('Check again')),
              ),
          ],
        ),
        if (waiting) ...[
          const SizedBox(height: 24),
          const LinearProgressIndicator(),
          const SizedBox(height: 10),
          Text(context.tr('Checking this PC…')),
        ] else if (snapshot.hasError)
          Text(
            context.tr(
              'Windows checks failed. Try again or continue with manual setup.',
            ),
          )
        else ...[
          const Divider(height: 8),
          for (final check in snapshot.requireData) _row(check),
          const Divider(height: 12),
          Text(
            context.tr(
              'These checks are informational. You can still open the editor.',
            ),
            style: TextStyle(
              fontSize: 12,
              color: GlassPalette.of(context).muted,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _startInstaller(String name) async {
    final next = SetupProgress(
      step: SetupStep.nextSteps,
      path: SetupPath.create,
      createdVM: name,
    );
    // Persist before opening Recovery. A failed start must not create a second VM.
    try {
      await widget.store.save(next);
      _saveFailed = false;
    } on FileSystemException {
      _saveFailed = true;
    }
    _consoleFailed = false;
    try {
      await widget.connectionApi.console(name);
    } catch (_) {
      _consoleFailed = true;
    }
    if (mounted) setState(() => _progress = next);
  }

  Widget _nextSteps() {
    final create = _progress.path == SetupPath.create;
    final vm = create ? _progress.createdVM : null;
    void busy(bool value) => setState(() => _connecting = value);
    if (create && vm == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Prepare a macOS VM'),
          const SizedBox(height: 12),
          VMSetup(
            api: widget.connectionApi,
            onBusy: busy,
            onCreated: _startInstaller,
            onExisting: () => _go(
              _progress.move(SetupStep.nextSteps, choice: SetupPath.existing),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(create ? 'Finish installing macOS' : 'Connect your macOS VM'),
        const SizedBox(height: 10),
        if (vm != null) ...[
          if (_consoleFailed)
            Text(
              context.tr(
                'VM created. Use Open macOS Console to retry startup.',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const InstallationGuide(),
        ] else
          Text(
            context.tr(
              'Keep your existing macOS account and connection settings.',
            ),
            style: TextStyle(color: GlassPalette.of(context).muted),
          ),
        const SizedBox(height: 12),
        ConnectionSetup(
          key: ValueKey(vm),
          api: widget.connectionApi,
          createdVM: vm,
          onBusy: busy,
        ),
        if (vm != null)
          TextButton(
            onPressed: _connecting || _saving
                ? null
                : () => _go(
                    const SetupProgress(
                      step: SetupStep.nextSteps,
                      path: SetupPath.create,
                    ),
                  ),
            child: Text(context.tr('Set up another VM')),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<SystemCheck>>(future: _checks, builder: _page);

  Widget _page(
    BuildContext context,
    AsyncSnapshot<List<SystemCheck>> snapshot,
  ) {
    final colors = GlassPalette.of(context);
    final step = _progress.step;
    final first = step == SetupStep.welcome;
    final last = step == SetupStep.nextSteps;
    final checking =
        step == SetupStep.requirements &&
        snapshot.connectionState != ConnectionState.done;
    return CallbackShortcuts(
      bindings: {
        if (!_connecting)
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
              DesktopWindow.showSettings(context),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: colors.surface,
          child: Column(
            children: [
              LauncherDragBackground(
                child: Row(
                  children: [
                    const LauncherCloseButton(),
                    Expanded(
                      child: IgnorePointer(
                        child: Text(
                          context.tr('Setup'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: Text(
                        "${context.tr('Step')} ${step.index + 1} / ${SetupStep.values.length}",
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('Settings'),
                      onPressed: _connecting
                          ? null
                          : () => DesktopWindow.showSettings(context),
                      icon: const Icon(Icons.settings_outlined, size: 17),
                    ),
                  ],
                ),
              ),
              LinearProgressIndicator(
                value: (step.index + 1) / SetupStep.values.length,
                minHeight: 2,
                backgroundColor: colors.hairline,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) => SingleChildScrollView(
                    key: ValueKey(step),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: bounds.maxHeight),
                      child: Center(
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: first ? 520 : 650,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 22,
                            vertical: 12,
                          ),
                          child: switch (step) {
                            SetupStep.welcome => _welcome(),
                            SetupStep.requirements => _requirements(snapshot),
                            SetupStep.nextSteps => _nextSteps(),
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_saveFailed)
                Text(
                  context.tr('Could not save setup progress.'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const Divider(height: 1),
              Container(
                width: double.infinity,
                color: colors.panelSolid,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                child: Wrap(
                  alignment: switch (step) {
                    SetupStep.welcome => WrapAlignment.center,
                    SetupStep.requirements => WrapAlignment.spaceBetween,
                    SetupStep.nextSteps => WrapAlignment.end,
                  },
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!last)
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => _go(_progress.dismiss(SetupStatus.skipped)),
                        child: Text(context.tr('Skip for now')),
                      ),
                    if (!first)
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _saving || _connecting
                                ? null
                                : () => _go(
                                    _progress.move(
                                      last
                                          ? SetupStep.requirements
                                          : SetupStep.welcome,
                                    ),
                                  ),
                            child: Text(context.tr('Back')),
                          ),
                          FilledButton(
                            onPressed: _saving || checking || _connecting
                                ? null
                                : () => _go(
                                    last
                                        ? _progress.dismiss(
                                            SetupStatus.finished,
                                          )
                                        : _progress.move(SetupStep.nextSteps),
                                  ),
                            child: Text(
                              context.tr(last ? 'Open PomeCode' : 'Continue'),
                            ),
                          ),
                        ],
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
