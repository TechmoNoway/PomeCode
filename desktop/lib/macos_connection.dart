import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'account_setup.dart';
import 'language.dart';
import 'pome_cli.dart';

class MacOSConnection extends StatefulWidget {
  const MacOSConnection({super.key});

  @override
  State<MacOSConnection> createState() => _MacOSConnectionState();
}

class _MacOSConnectionState extends State<MacOSConnection> {
  final _form = GlobalKey<FormState>();
  final _vm = TextEditingController();
  final _ssh = TextEditingController();
  final _port = TextEditingController();
  final _sshConfig = TextEditingController();
  Map<String, dynamic> _profile = {};
  List<Map<String, dynamic>> _checks = [];
  String? _status, _detail;
  bool _loaded = false, _working = false, _dirty = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _vm.dispose();
    _ssh.dispose();
    _port.dispose();
    _sshConfig.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await readMacOSProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _vm.text = profile['vm']?.toString() ?? '';
        _ssh.text = profile['ssh']?.toString() ?? '';
        final port = profile['port'];
        _port.text = port == null || port == 0 ? '' : port.toString();
        _sshConfig.text = profile['sshConfig']?.toString() ?? '';
        _loaded = true;
      });
    } catch (error) {
      _message(
        'Could not load macOS connection settings.',
        detail: '$error',
        failed: true,
      );
    }
  }

  void _message(String message, {String? detail, bool failed = false}) {
    if (!mounted) return;
    setState(() {
      _status = message;
      _detail = detail;
      _failed = failed;
    });
  }

  Future<void> _perform(Future<void> Function() action, String failure) async {
    if (_working) return;
    setState(() {
      _working = true;
      _status = null;
      _detail = null;
    });
    try {
      await action();
    } catch (error) {
      _message(failure, detail: '$error', failed: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await _perform(() async {
      final profile = {
        ..._profile,
        'vm': _vm.text.trim(),
        'ssh': _ssh.text.trim(),
        'port': int.tryParse(_port.text.trim()) ?? 0,
        'sshConfig': _sshConfig.text.trim(),
      };
      if ([
        'vm',
        'ssh',
        'port',
        'sshConfig',
      ].any((key) => profile[key] != _profile[key])) {
        profile.remove('pairFingerprint');
      }
      await saveMacOSProfile(profile);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _dirty = false;
        _checks = [];
      });
      _message('macOS connection settings saved.');
    }, 'Could not save the preference.');
  }

  Future<void> _command(List<String> args, {String? success}) =>
      _perform(() async {
        final result = await runPome(args);
        if (result.exitCode != 0) {
          _message(
            'macOS command failed.',
            detail: (result.stderr as String).trim(),
            failed: true,
          );
          return;
        }
        if (!mounted) return;
        if (success != null) {
          _message(success);
          return;
        }
        final report =
            jsonDecode(result.stdout as String) as Map<String, dynamic>;
        final checks = (report['checks'] as List).cast<Map<String, dynamic>>();
        setState(() => _checks = checks);
      }, 'macOS command failed.');

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? Function(String?)? validate,
    bool digits = false,
  }) => TextFormField(
    controller: controller,
    enabled: !_working,
    decoration: InputDecoration(labelText: context.tr(label), hintText: hint),
    validator: validate,
    inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
    onChanged: (_) {
      if (_dirty) return;
      setState(() {
        _dirty = true;
        _checks = [];
        _status = null;
      });
    },
  );

  Widget _checkRow(Map<String, dynamic> check) {
    final colors = GlassPalette.of(context);
    final (icon, color) = switch (check['status']) {
      'ready' => (Icons.check_circle_outline, colors.success),
      'action' => (Icons.info_outline, colors.accent),
      _ => (Icons.remove_circle_outline, colors.muted),
    };
    final label = switch (check['id']) {
      'vm' => 'Reims VM',
      'ssh' => 'SSH',
      'desktop' => 'macOS sign-in',
      'xcode' => 'Xcode',
      'runtime' => 'iOS Simulator runtime',
      _ => 'Screen recording',
    };
    final message = context.tr(check['message'] as String);
    final detail = check['detail'] as String?;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(context.tr(label)),
      subtitle: Text(detail == null ? message : '$message\n$detail'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRun = _loaded && !_working && !_dirty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loaded && _profile['pairFingerprint'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              context.tr(
                'Paired with PomeCode. Editing connection details switches to OpenSSH.',
              ),
            ),
          ),
        if (_loaded)
          Form(
            key: _form,
            child: Column(
              children: [
                _field(
                  _vm,
                  'Reims VM',
                  hint: context.tr('Automatic selection'),
                ),
                const SizedBox(height: 10),
                _field(
                  _ssh,
                  'SSH destination',
                  hint: 'mac-user@127.0.0.1',
                  validate: (text) {
                    final value = text?.trim() ?? '';
                    if (value.isEmpty ||
                        RegExp(
                          r'^(?:[A-Za-z0-9_.][A-Za-z0-9_.-]*@)?[A-Za-z0-9_.][A-Za-z0-9_.-]*$',
                        ).hasMatch(value)) {
                      return null;
                    }
                    return context.tr('Enter an SSH alias or user@host.');
                  },
                ),
                const SizedBox(height: 10),
                _field(
                  _port,
                  'SSH port',
                  hint: '22',
                  digits: true,
                  validate: (text) {
                    final value = text?.trim() ?? '';
                    final port = int.tryParse(value);
                    if (value.isEmpty ||
                        (port != null && port >= 0 && port <= 65535)) {
                      return null;
                    }
                    return context.tr('Enter a port from 0 to 65535.');
                  },
                ),
                const SizedBox(height: 10),
                _field(
                  _sshConfig,
                  'OpenSSH config',
                  hint: context.tr('Use OpenSSH defaults'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: _dirty && !_working ? _save : null,
              child: Text(context.tr('Save connection')),
            ),
            OutlinedButton(
              onPressed: canRun ? () => _command(['doctor', '--json']) : null,
              child: Text(context.tr('Check connection')),
            ),
            OutlinedButton(
              onPressed: canRun
                  ? () => showAccountSetup(context, _profile)
                  : null,
              child: Text(context.tr('Account & login')),
            ),
            OutlinedButton(
              onPressed: canRun
                  ? () => _command([
                      'vm',
                      'console',
                    ], success: 'macOS console opened.')
                  : null,
              child: Text(context.tr('Open macOS Console')),
            ),
            OutlinedButton(
              onPressed: canRun
                  ? () => _command(['xcode'], success: 'Xcode opened.')
                  : null,
              child: Text(context.tr('Open Xcode')),
            ),
            OutlinedButton(
              onPressed: canRun
                  ? () => _command([
                      'screen-recording',
                    ], success: 'Check macOS for the screen recording prompt.')
                  : null,
              child: Text(context.tr('Request screen recording')),
            ),
          ],
        ),
        if (_working)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (_status case final status?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SelectableText(
              [
                context.tr(status),
                if (_detail?.isNotEmpty ?? false) _detail!,
              ].join('\n'),
              style: TextStyle(
                color: _failed ? Theme.of(context).colorScheme.error : null,
              ),
            ),
          ),
        for (final check in _checks) _checkRow(check),
      ],
    );
  }
}
