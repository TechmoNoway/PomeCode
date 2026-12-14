import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'account_setup.dart';
import 'desktop_window.dart';
import 'language.dart';
import 'pome_cli.dart';
export 'pome_cli.dart' show SetupFailure;

typedef ReimsVM = ({String name, String state, int? port});

class SetupConnectionApi {
  const SetupConnectionApi();

  Future<Map<String, dynamic>> profile() => readMacOSProfile();
  Future<void> save(Map<String, dynamic> value) => saveMacOSProfile(value);

  Future<void> createVM(String name, String macOS, int disk) async {
    final result = await sendPomeInput('provision', {
      'action': 'create',
      'name': name,
      'macos': macOS,
      'disk': disk,
    });
    if (result['name'] != name || result['state'] != 'stopped') {
      throw const FormatException();
    }
  }

  Future<void> eject(String vm) async {
    final result = await runPome(['--vm', vm, 'vm', 'eject']);
    if (result.exitCode != 0) {
      throw const SetupFailure(
        'Could not eject the installer. Try again in Reims.',
      );
    }
  }

  Future<List<ReimsVM>> discover() async {
    final result = await runPome(['vm', 'list']);
    if (result.exitCode != 0) throw const FormatException();
    final vms = jsonDecode(result.stdout as String) as List;
    return [
      for (final vm in vms)
        (
          name: vm['name'] as String,
          state: vm['state'] as String,
          port: vm['sshPort'] as int?,
        ),
    ];
  }

  Future<void> console(String vm) async {
    final result = await runPome(['--vm', vm, 'vm', 'console']);
    if (result.exitCode != 0) throw const FormatException();
  }

  // Never pass a password in process arguments or the saved profile.
  Future<Map<String, dynamic>> request(
    String action,
    Map<String, dynamic> target, {
    String? password,
  }) async {
    return sendPomeInput('pair', {
      'action': action,
      'vm': target['vm'],
      'ssh': target['ssh'],
      'port': target['port'],
      'fingerprint': target['pairFingerprint'],
      'password': ?password,
    });
  }
}

class ConnectionSetup extends StatefulWidget {
  const ConnectionSetup({
    super.key,
    required this.api,
    required this.onBusy,
    this.createdVM,
  });
  final String? createdVM;
  final SetupConnectionApi api;
  final ValueChanged<bool> onBusy;

  @override
  State<ConnectionSetup> createState() => _ConnectionSetupState();
}

class _ConnectionSetupState extends State<ConnectionSetup> {
  final _user = TextEditingController();
  final _port = TextEditingController();
  List<ReimsVM> _vms = [];
  ReimsVM? _selected;
  Map<String, dynamic> _profile = {};
  bool _loading = true, _busy = false, _error = false;
  String? _notice;
  bool _waiting = false;
  bool _canEject = false, _ejected = false;

  @override
  void initState() {
    super.initState();
    _load();
    macOSProfileChanges.addListener(_reload);
  }

  @override
  void dispose() {
    macOSProfileChanges.removeListener(_reload);
    _user.dispose();
    _port.dispose();
    super.dispose();
  }

  void _reload() {
    if (!_busy && !_loading) _load(reset: true);
  }

  void _select(ReimsVM? vm) {
    _selected = vm;
    _canEject = false;
    final saved =
        vm != null &&
        (_profile['vm'] == vm.name ||
            (widget.createdVM == null &&
                _vms.length == 1 &&
                (_profile['vm'] ?? '') == ''));
    final destination = saved ? _profile['ssh'] as String? : null;
    _user.text = destination?.endsWith('@127.0.0.1') == true
        ? destination!.split('@').first
        : '';
    final port = vm?.port ?? (saved ? _profile['port'] : null);
    _port.text = port == null || port == 0 ? '' : port.toString();
    _notice = null;
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      _loading = true;
      _notice = null;
      _error = false;
    });
    try {
      final machines = await widget.api.discover();
      final vms = widget.createdVM == null
          ? machines
          : machines.where((v) => v.name == widget.createdVM).toList();
      final profile = await widget.api.profile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _vms = vms;
        final wanted = reset ? profile['vm'] : _selected?.name ?? profile['vm'];
        final vm =
            vms.where((v) => v.name == wanted).firstOrNull ??
            (vms.length == 1 ? vms.first : null);
        if (!reset && _selected != null && _selected?.name == vm?.name) {
          if (vm?.port != null &&
              (_port.text.isEmpty ||
                  _port.text == _selected?.port.toString())) {
            _port.text = vm!.port.toString();
          }
          _selected = vm;
        } else {
          _select(vm);
        }
      });
    } catch (_) {
      _vms = [];
      _selected = null;
      _error = true;
      _notice =
          'Cannot load Reims VMs. Check reims-ctl and connection settings.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy || _loading) return;
    widget.onBusy(true);
    setState(() {
      _busy = true;
      _error = false;
      _notice = null;
    });
    try {
      await work();
    } catch (e) {
      _notice = e is SetupFailure ? e.message : 'macOS command failed.';
      _error = true;
    } finally {
      if (mounted) {
        widget.onBusy(false);
        setState(() {
          _busy = false;
          _waiting = false;
        });
      }
    }
  }

  Map<String, dynamic> _target() {
    final ssh = '${_user.text.trim()}@127.0.0.1';
    final port = int.tryParse(_port.text);
    final vm = _selected?.name;
    final same =
        vm == _profile['vm'] &&
        ssh == _profile['ssh'] &&
        port == _profile['port'];
    return {
      'vm': vm,
      'ssh': ssh,
      'port': port,
      'sshConfig': 'none',
      if (same && _profile['pairFingerprint'] != null)
        'pairFingerprint': _profile['pairFingerprint'],
    };
  }

  Future<void> _save(Map<String, dynamic> target) async {
    final next = {..._profile}..remove('pairFingerprint');
    next.addAll(target);
    try {
      await widget.api.save(next);
      _profile = next;
    } catch (_) {
      throw const SetupFailure('Could not save the preference.');
    }
  }

  Future<void> _connect(bool pair) => _run(() => _check(pair));

  Future<void> _check(bool pair, {bool save = true}) async {
    final target = _target();
    final port = target['port'] as int?;
    if (!RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]*$').hasMatch(_user.text.trim()) ||
        _user.text.trim() == 'root' ||
        port == null ||
        port < 1 ||
        port > 65535) {
      throw const SetupFailure(
        'Enter a non-root macOS username and port from 1 to 65535.',
      );
    }
    String? password;
    setState(() {
      _waiting = true;
      _notice = 'Waiting for SSH and macOS login…';
    });
    if (pair) {
      final info = await widget.api.request('inspect', target);
      if (!mounted) return;
      setState(() {
        _waiting = false;
        _notice = null;
      });
      final fingerprint = info['fingerprint'] as String;
      password = await showDialog<String>(
        context: context,
        builder: (_) => _PairDialog(
          target: target,
          fingerprint: fingerprint,
          hasPassword: info['hasPassword'] == true,
        ),
      );
      if (password == null || !mounted) return;
      target['pairFingerprint'] = fingerprint;
    }
    final result = await widget.api.request(
      !pair
          ? 'check'
          : password == ''
          ? 'connectSaved'
          : 'connect',
      target,
      password: password,
    );
    if (!mounted) return;
    if (result['signedIn'] is! bool) throw const FormatException();
    if (save) await _save(target);
    _canEject = result['signedIn'] == true && widget.createdVM == target['vm'];
    _notice = result['signedIn'] == true
        ? 'Connected and saved. The macOS desktop is ready.'
        : 'SSH saved. Open the console and sign in with the same account.';
  }

  Future<void> _forget() => _run(() async {
    final target = _target();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(ctx.tr('Forget local key?')),
        content: Text(
          ctx.tr(
            'This deletes the private key from Windows. The public key remains on the VM.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.tr('Forget key')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.api.request('forget', target);
    target.remove('pairFingerprint');
    await _save(target);
    _notice = 'Local key removed.';
  });

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final vm = _selected;
    final enabled = !_loading && !_busy;
    final running = enabled && vm?.state == 'running';
    final paired = _target()['pairFingerprint'] != null;
    void changed(String _) => setState(() {
      _notice = null;
      _canEject = false;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: enabled ? _load : null,
              icon: const Icon(Icons.refresh, size: 17),
              label: Text(context.tr('Refresh VMs')),
            ),
            TextButton.icon(
              onPressed: enabled
                  ? () => DesktopWindow.showSettings(context, connection: true)
                  : null,
              icon: const Icon(Icons.tune, size: 17),
              label: Text(context.tr('macOS Connection')),
            ),
          ],
        ),
        if ((_loading || _busy) && ModalRoute.isCurrentOf(context) != false)
          const LinearProgressIndicator(),
        if (_waiting) Text(context.tr('Startup can take up to three minutes.')),
        if (_notice case final notice?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10, top: 6),
              child: Text(
                context.tr(notice),
                style: TextStyle(
                  color: _error
                      ? Theme.of(context).colorScheme.error
                      : colors.ink,
                ),
              ),
            ),
          ),
        if (_vms.isEmpty && !_loading && _notice == null)
          Text(
            context.tr(
              widget.createdVM == null
                  ? 'No VMs found. Create one in Reims, then refresh.'
                  : 'The new VM was not found. Check Reims and refresh.',
            ),
          ),
        if (_vms.isNotEmpty) ...[
          DropdownButtonFormField<ReimsVM>(
            key: ValueKey(vm),
            initialValue: vm,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Reims VM')),
            items: [
              for (final item in _vms)
                DropdownMenuItem(
                  value: item,
                  child: Text(
                    "${item.name}  ·  ${context.tr(item.state)}",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: enabled && widget.createdVM == null
                ? (v) => setState(() => _select(v))
                : null,
          ),
          if (vm != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _user,
                    enabled: enabled,
                    onChanged: changed,
                    decoration: InputDecoration(
                      labelText: context.tr('macOS username'),
                      hintText: 'mac-user',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _port,
                    enabled: enabled,
                    onChanged: changed,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: context.tr('SSH port'),
                      hintText: '2222',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              context.tr(
                vm.state != 'running'
                    ? 'Open the console, sign in to macOS and refresh the VM list.'
                    : 'Enable Remote Login in macOS. Check an existing key or pair using your password.',
              ),
              style: TextStyle(fontSize: 13, color: colors.muted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: enabled
                      ? () => _run(() async {
                          await widget.api.console(vm.name);
                          if (!mounted) return;
                          await _load();
                          if (mounted &&
                              _selected?.state == 'running' &&
                              _selected?.name == _profile['vm'] &&
                              _target()['ssh'] == _profile['ssh'] &&
                              _target()['port'] == _profile['port'] &&
                              _user.text.isNotEmpty &&
                              (_profile['sshConfig'] ?? 'none') == 'none') {
                            await _check(false, save: false);
                            return;
                          }
                          _notice ??= 'macOS console opened.';
                        })
                      : null,
                  child: Text(context.tr('Open macOS Console')),
                ),
                OutlinedButton(
                  onPressed: running ? () => _connect(false) : null,
                  child: Text(context.tr('Check & save')),
                ),
                FilledButton(
                  onPressed: running ? () => _connect(true) : null,
                  child: Text(context.tr('Pair SSH')),
                ),
                if (_profile['vm'] == vm.name &&
                    _target()['ssh'] == _profile['ssh'] &&
                    _target()['port'] == _profile['port'])
                  OutlinedButton(
                    onPressed: running
                        ? () async {
                            final name = await showAccountSetup(
                              context,
                              _profile,
                            );
                            if (mounted && name != null) {
                              setState(() {
                                _canEject = false;
                                _user.text = name;
                                _notice = 'Enable Remote Login for the new account, then pair SSH.';
                              });
                            }
                          }
                        : null,
                    child: Text(context.tr('Account & login')),
                  ),
                if (paired)
                  TextButton(
                    onPressed: enabled ? _forget : null,
                    child: Text(context.tr('Forget key')),
                  ),
                if (_canEject && !_ejected)
                  OutlinedButton(
                    onPressed: enabled
                        ? () => _run(() async {
                            await widget.api.eject(vm.name);
                            _ejected = true;
                            _notice = 'Installer ejected for the next startup.';
                          })
                        : null,
                    child: Text(context.tr('Eject installer')),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _PairDialog extends StatefulWidget {
  const _PairDialog({
    required this.target,
    required this.fingerprint,
    required this.hasPassword,
  });
  final bool hasPassword;
  final Map<String, dynamic> target;
  final String fingerprint;
  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  bool _verified = false;
  late bool _useSaved = widget.hasPassword;
  final _password = TextEditingController();
  @override
  void dispose() {
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final old = target['pairFingerprint'];
    return AlertDialog(
      scrollable: true,
      backgroundColor: GlassPalette.of(context).surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.all(14),
      title: Text(context.tr('Verify the macOS host')),
      content: SizedBox(
        width: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("${target['vm']}  ·  ${target['ssh']}:${target['port']}"),
            if (old != null && old != widget.fingerprint)
              Text(
                context.tr(
                  'The SSH host key has changed. Verify the VM before pairing again.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Compare this fingerprint with the result in macOS Terminal.',
              ),
            ),
            const SelectableText(
              'ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub',
            ),
            SelectableText(
              widget.fingerprint,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _verified,
              onChanged: (v) => setState(() => _verified = v == true),
              title: Text(context.tr('The fingerprints match.')),
            ),
            if (widget.hasPassword)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _useSaved,
                onChanged: (v) => setState(() => _useSaved = v == true),
                title: Text(context.tr('Use the saved password for this VM')),
              ),
            if (!_useSaved)
              TextField(
                controller: _password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enabled: _verified,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: context.tr('macOS password'),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                _useSaved
                    ? 'The SSH key will be stored separately from your saved password.'
                    : 'Adds a public key to this account. Windows Credential Manager stores the private key. Your password is not saved.',
              ),
              style: TextStyle(
                fontSize: 12,
                color: GlassPalette.of(context).muted,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _verified && (_useSaved || _password.text.isNotEmpty)
              ? () => Navigator.pop(context, _useSaved ? '' : _password.text)
              : null,
          child: Text(context.tr('Pair & save')),
        ),
      ],
    );
  }
}
