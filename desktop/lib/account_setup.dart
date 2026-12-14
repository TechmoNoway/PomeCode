import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'pome_cli.dart';

typedef AccountRequest = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> input,
);

String generateAccountPassword() {
  final rng = Random.secure();
  const groups = [
    'ABCDEFGHJKLMNPQRSTUVWXYZ',
    'abcdefghijkmnpqrstuvwxyz',
    '23456789',
    '!@#%+-_',
  ];
  final pool = groups.join();
  String pick(String chars) => chars[rng.nextInt(chars.length)];
  final chars = [
    for (final group in groups) pick(group),
    for (var i = 0; i < 16; i++) pick(pool),
  ];
  chars.shuffle(rng);
  return chars.join();
}

Future<String?> showAccountSetup(
  BuildContext context,
  Map<String, dynamic> profile,
) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => AccountSetup(
    profile: profile,
    request: (input) async {
      if (input['action'] == 'console') {
        final result = await runPome([
          '--vm',
          profile['vm'] as String,
          'vm',
          'console',
        ]);
        if (result.exitCode != 0) {
          throw const SetupFailure('macOS command failed.');
        }
        return {};
      }
      return sendPomeInput('account', {
        ...input,
        'vm': profile['vm'],
        'ssh': profile['ssh'],
        'port': profile['port'],
      });
    },
  ),
);

enum _Mode { status, create, enable, disable, done }

class AccountSetup extends StatefulWidget {
  const AccountSetup({super.key, required this.profile, required this.request});
  final Map<String, dynamic> profile;
  final AccountRequest request;

  @override
  State<AccountSetup> createState() => _AccountSetupState();
}

class _AccountSetupState extends State<AccountSetup> {
  final _name = TextEditingController(text: 'pome');
  final _secret = TextEditingController();
  Map<String, dynamic>? _state;
  _Mode _mode = _Mode.status;
  bool _busy = false,
      _visible = false,
      _automatic = false,
      _save = false,
      _confirmed = false;
  String? _error;
  String? _created;

  @override
  void initState() {
    super.initState();
    _perform('status');
  }

  @override
  void dispose() {
    _secret.dispose();
    _name.dispose();
    super.dispose();
  }

  void _switch(_Mode mode) {
    setState(() {
      _error = null;
      _mode = mode;
      _confirmed = false;
      _visible = false;
      _automatic = false;
      _save = false;
      _secret.text = mode == _Mode.create ? generateAccountPassword() : '';
    });
  }

  Future<void> _perform(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.request({
        'action': action,
        if (action == 'create') ...{
          'name': _name.text.trim(),
          'save': _save,
          'automatic': _automatic,
        },
        if (action == 'enable' || action == 'create') 'password': _secret.text,
      });
      if (!mounted) return;
      if (action == 'console') return;
      if (action == 'settings') {
        Navigator.pop(context);
        return;
      }
      if (action == 'create' && result['created'] != true) {
        throw const SetupFailure(
          'Could not confirm account creation. Check Users & Groups before retrying.',
        );
      }
      _state = result;
      if (action == 'create') {
        _created = _name.text.trim();
        _mode = _Mode.done;
      } else {
        _switch(_Mode.status);
      }
    } catch (e) {
      _error = e is SetupFailure ? e.message : 'macOS command failed.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _password({bool readOnly = false}) => TextField(
    controller: _secret,
    enabled: !_busy,
    readOnly: readOnly,
    autocorrect: false,
    enableSuggestions: false,
    obscureText: !_visible,
    onChanged: (_) => setState(() => _confirmed = false),
    decoration: InputDecoration(
      labelText: context.tr('macOS password'),
      suffixIcon: IconButton(
        tooltip: context.tr(_visible ? 'Hide password' : 'Show password'),
        onPressed: () => setState(() => _visible = !_visible),
        icon: Icon(
          _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: 18,
        ),
      ),
    ),
  );

  Widget _option(String label, bool value, ValueChanged<bool> update) =>
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        dense: true,
        visualDensity: VisualDensity.compact,
        onChanged: _busy ? null : (v) => setState(() => update(v == true)),
        title: Text(context.tr(label)),
      );

  Widget _note(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      context.tr(message),
      style: TextStyle(fontSize: 13, color: GlassPalette.of(context).muted),
    ),
  );

  List<Widget> _content() {
    final state = _state;
    if (state == null) return [];
    final admin = state['admin'] == true;
    final automatic = state['automatic'] == true;
    final allowed = state['fileVault'] == 'off';
    final signedIn = state['signedIn'] == true;
    switch (_mode) {
      case _Mode.status:
        return [
          Text(
            "${widget.profile['vm']}  ·  ${widget.profile['ssh']}",
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          _note(admin ? 'Administrator' : 'Standard account'),
          Text(
            context.tr(
              signedIn
                  ? 'The SSH account is signed in to macOS.'
                  : 'Sign in to macOS with the SSH account.',
            ),
          ),
          const Divider(height: 22),
          Text(
            context.tr(
              automatic
                  ? 'Automatic login is configured for this account.'
                  : 'Automatic login is not configured for this account.',
            ),
          ),
          if (!allowed)
            _note(
              'Automatic login requires FileVault to be off. Check Users & Groups.',
            ),
          if (admin)
            _note(
              'Use a standard account for automatic login. Anyone who starts the VM can access its desktop.',
            ),
          if (signedIn)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (automatic || (!admin && allowed))
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () =>
                              _switch(automatic ? _Mode.disable : _Mode.enable),
                    child: Text(
                      context.tr(
                        automatic
                            ? 'Turn off automatic login'
                            : 'Enable automatic login',
                      ),
                    ),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _perform('settings'),
                  child: Text(context.tr('Open Users & Groups')),
                ),
                if (admin)
                  FilledButton(
                    onPressed: _busy ? null : () => _switch(_Mode.create),
                    child: Text(context.tr('Create standard account')),
                  ),
              ],
            ),
          if (!signedIn)
            _note('Open the macOS console and sign in, then refresh.'),
        ];
      case _Mode.create:
        return [
          _note(
            'Create a separate standard account in this VM. Approve the administrator prompt in macOS.',
          ),
          TextField(
            controller: _name,
            enabled: !_busy,
            onChanged: (_) => setState(() => _confirmed = false),
            decoration: InputDecoration(
              labelText: context.tr('macOS username'),
            ),
          ),
          const SizedBox(height: 12),
          _password(),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _secret.text = generateAccountPassword();
                      _confirmed = false;
                    }),
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(context.tr('Generate password')),
            ),
          ),
          _option(
            'Save the new password in Windows Credential Manager',
            _save,
            (v) => _save = v,
          ),
          if (allowed)
            _option(
              'Automatically sign in to this account on startup',
              _automatic,
              (v) {
                _automatic = v;
                _confirmed = false;
              },
            )
          else
            _note(
              'Automatic login requires FileVault to be off. Check Users & Groups.',
            ),
          if (_automatic)
            _note(
              'This replaces the current automatic login. Anyone who starts the VM can access this desktop.',
            ),
          _option(
            'I have a copy of the password and want to create this account.',
            _confirmed,
            (v) => _confirmed = v,
          ),
        ];
      case _Mode.enable:
        return [
          _note(
            'This replaces the current automatic login. Anyone who starts the VM can access this desktop.',
          ),
          _password(),
          _note('Approve the change in macOS. The password is used once.'),
        ];
      case _Mode.disable:
        return [
          _note(
            'The next startup will require manual desktop sign-in. Approve this change in macOS.',
          ),
        ];
      case _Mode.done:
        return [
          Text("${context.tr('Standard account created')} · $_created"),
          const SizedBox(height: 10),
          _password(readOnly: true),
          if (_save)
            _note(
              state['saved'] == true
                  ? 'Password saved in Windows Credential Manager.'
                  : 'Could not save this password. Keep a copy before closing.',
            ),
          if (_automatic)
            _note(
              state['loginSet'] == true
                  ? 'Automatic login is configured for this account.'
                  : 'Automatic login was not confirmed. Check Users & Groups.',
            ),
          _note('Enable Remote Login for the new account, then pair SSH.'),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final confirm = switch (_mode) {
      _Mode.create => 'Create standard account',
      _Mode.enable => 'Enable automatic login',
      _Mode.disable => 'Turn off automatic login',
      _ => '',
    };
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
        actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        backgroundColor: GlassPalette.of(context).surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              context.tr('Account & login'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            if (_mode == _Mode.status && widget.profile['vm'] != null)
              TextButton.icon(
                onPressed: _busy ? null : () => _perform('console'),
                icon: const Icon(Icons.monitor, size: 16),
                label: Text(context.tr('Open macOS Console')),
              ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy) ...[
                const LinearProgressIndicator(),
                _note(
                  _mode == _Mode.status
                      ? 'Waiting for SSH and macOS login…'
                      : 'Check the macOS console for an authorization prompt.',
                ),
              ],
              if (_error != null)
                Text(
                  context.tr(_error!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ..._content(),
            ],
          ),
        ),
        actions: [
          if (confirm.isEmpty) ...[
            if (_mode == _Mode.status)
              TextButton(
                onPressed: _busy ? null : () => _perform('status'),
                child: Text(context.tr('Check again')),
              ),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, _created),
              child: Text(context.tr('Close')),
            ),
          ] else ...[
            TextButton(
              onPressed: _busy ? null : () => _switch(_Mode.status),
              child: Text(context.tr('Back')),
            ),
            FilledButton(
              onPressed: _busy || (_mode == _Mode.create && !_confirmed)
                  ? null
                  : () => _perform(_mode.name),
              child: Text(context.tr(confirm)),
            ),
          ],
        ],
      ),
    );
  }
}
