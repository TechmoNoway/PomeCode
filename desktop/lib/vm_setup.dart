import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'connection_setup.dart';
import 'language.dart';

class VMSetup extends StatefulWidget {
  const VMSetup({
    super.key,
    required this.api,
    required this.onBusy,
    required this.onCreated,
    required this.onExisting,
  });

  final SetupConnectionApi api;
  final ValueChanged<bool> onBusy;
  final Future<void> Function(String) onCreated;
  final VoidCallback onExisting;

  @override
  State<VMSetup> createState() => _VMSetupState();
}

class _VMSetupState extends State<VMSetup> {
  final _name = TextEditingController(text: 'pome-macos');
  String _version = 'sequoia';
  int _disk = 128;
  bool _busy = false;
  bool _starting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$').hasMatch(name)) {
      setState(() => _error = 'Choose a valid VM name.');
      return;
    }
    widget.onBusy(true);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.createVM(name, _version, _disk);
      if (!mounted) return;
      setState(() => _starting = true);
      await widget.onCreated(name);
    } catch (e) {
      _error = e is SetupFailure
          ? e.message
          : 'Could not confirm VM creation. Check Reims before retrying.';
    } finally {
      if (mounted) {
        widget.onBusy(false);
        setState(() {
          _busy = false;
          _starting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final version = DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: _version,
      decoration: InputDecoration(labelText: context.tr('macOS version')),
      items: const [
        DropdownMenuItem(value: 'sequoia', child: Text('Sequoia 15')),
        DropdownMenuItem(value: 'tahoe', child: Text('Tahoe 26')),
      ],
      onChanged: _busy ? null : (v) => setState(() => _version = v!),
    );
    final disk = DropdownButtonFormField<int>(
      isExpanded: true,
      initialValue: _disk,
      decoration: InputDecoration(labelText: context.tr('Virtual disk')),
      items: const [
        DropdownMenuItem(value: 128, child: Text('128 GB')),
        DropdownMenuItem(value: 256, child: Text('256 GB')),
      ],
      onChanged: _busy ? null : (v) => setState(() => _disk = v!),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr(
            'Reims downloads Recovery from Apple, creates a VM with 8 GB of RAM and sets up a local SSH port. Finish installation in the VM.',
          ),
          style: TextStyle(color: colors.muted),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _name,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: context.tr('VM name'),
            helperText: context.tr(
              'Up to 40 letters, numbers, hyphens or underscores.',
            ),
            helperMaxLines: 3,
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, bounds) {
            if (bounds.maxWidth < 420) {
              return Column(
                children: [version, const SizedBox(height: 14), disk],
              );
            }
            return Row(
              children: [
                Expanded(child: version),
                const SizedBox(width: 14),
                Expanded(child: disk),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        if (_busy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              context.tr(
                _starting ? 'Opening macOS Recovery…' : 'Preparing Recovery and creating the VM. Keep PomeCode open…',
              ),
            ),
          ),
        ] else ...[
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                context.tr(_error!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: widget.onExisting,
                child: Text(context.tr('Use an existing VM')),
              ),
              FilledButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.add_to_queue, size: 18),
                label: Text(context.tr('Create VM and start')),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class InstallationGuide extends StatelessWidget {
  const InstallationGuide({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final step in [
        '1. In Recovery, install macOS on the new virtual disk. If it is blank, use Disk Utility to format only that new disk as APFS.',
        '2. Create your first administrator and password in macOS. Remember the short account name.',
        '3. In System Settings → General → Sharing, enable Remote Login for this account.',
        '4. Enter the short name below and choose Pair SSH. After signing in, eject the installer for the next startup.',
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            context.tr(step),
            style: TextStyle(color: GlassPalette.of(context).muted),
          ),
        ),
    ],
  );
}
