import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_log.dart';
import 'language.dart';

const filePickerChannel = MethodChannel('pomecode/folder');

class BuildConsole extends StatefulWidget {
  const BuildConsole({
    super.key,
    required this.log,
    required this.heading,
    this.summary,
    this.onOpenLocation,
  });

  final BuildLog log;
  final Widget heading;
  final Widget? summary;
  final ValueChanged<BuildLogEntry>? onOpenLocation;

  @override
  State<BuildConsole> createState() => _BuildConsoleState();
}

class _BuildConsoleState extends State<BuildConsole> {
  static final _ansiColor = RegExp(r'\x1b\[[0-9;]*m');
  final _scroll = ScrollController(keepScrollOffset: false);
  final _visible = <BuildLogEntry>[];
  BuildLogSource? _source;
  BuildLogSeverity? _severity;
  int _indexed = 0;
  int _session = 0;
  bool _followScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.log.addListener(_onLogChanged);
    _reload();
  }

  @override
  void didUpdateWidget(BuildConsole oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.log != oldWidget.log) {
      oldWidget.log.removeListener(_onLogChanged);
      widget.log.addListener(_onLogChanged);
      _reload();
    }
  }

  @override
  void dispose() {
    widget.log.removeListener(_onLogChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _addNewEntries() {
    final log = widget.log;
    while (_indexed < log.length) {
      final entry = log[_indexed++];
      if ((_source == null || _source == entry.source) &&
          (_severity == null || _severity == entry.severity)) {
        _visible.add(entry);
      }
    }
  }

  void _reload() {
    _session = widget.log.session;
    _indexed = 0;
    _visible.clear();
    _addNewEntries();
  }

  void _onLogChanged() {
    if (_session != widget.log.session) {
      setState(_reload);
      return;
    }
    final position = _scroll.hasClients ? _scroll.position : null;
    final previousLength = _visible.length;
    setState(_addNewEntries);
    if (_visible.length == previousLength ||
        _followScheduled ||
        (position != null && position.extentAfter > 16)) {
      return;
    }
    final offset = position?.pixels;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      final current = _scroll.position;
      if (offset == null || (current.pixels - offset).abs() < 1) {
        _scroll.jumpTo(current.maxScrollExtent);
      }
    });
  }

  void _filter({BuildLogSource? source, BuildLogSeverity? severity}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _source = source;
      _severity = severity;
      _reload();
    });
  }

  Future<void> _saveLog() async {
    final text = widget.log.text;
    try {
      final path = await filePickerChannel.invokeMethod<String>(
        'saveLog',
        context.tr('Save build log'),
      );
      if (path == null) return;
      await File(path).writeAsString(text);
      if (mounted) _showMessage('Build log saved.');
    } catch (_) {
      if (mounted) _showMessage('Could not save the build log.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.tr(message))));
  }

  Widget _filterMenu<T>({
    required String label,
    required String all,
    required T? value,
    required List<T> items,
    required String Function(T) itemLabel,
    required ValueChanged<T?> onChanged,
  }) {
    return Expanded(
      child: Tooltip(
        message: context.tr(label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isDense: true,
            isExpanded: true,
            hint: Text(context.tr(all), overflow: TextOverflow.ellipsis),
            items: [
              DropdownMenuItem<T>(
                child: Text(context.tr(all), overflow: TextOverflow.ellipsis),
              ),
              for (final item in items)
                DropdownMenuItem<T>(
                  value: item,
                  child: Text(
                    context.tr(itemLabel(item)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  Widget _line(BuildLogEntry entry, bool dark) {
    final message = entry.message.replaceAll(_ansiColor, '');
    final color = switch (entry.severity) {
      BuildLogSeverity.error =>
        dark ? const Color(0xffffa4a4) : const Color(0xffad2634),
      BuildLogSeverity.warning =>
        dark ? const Color(0xffffd490) : const Color(0xff895900),
      BuildLogSeverity.note =>
        dark ? const Color(0xffa8c8f4) : const Color(0xff285e97),
      BuildLogSeverity.info =>
        dark ? const Color(0xfff0efed) : const Color(0xff302e33),
    };
    final details = [entry.target, entry.location].nonNulls
        .where((detail) => detail.isNotEmpty && !message.contains(detail))
        .join(' · ');
    final text = Text.rich(
      TextSpan(
        text: message,
        children: [
          if (details.isNotEmpty)
            TextSpan(
              text: '\n$details',
              style: TextStyle(color: GlassPalette.of(context).muted),
            ),
        ],
      ),
      style: TextStyle(
        color: color,
        fontFamily: 'Consolas',
        fontSize: 13,
        height: 1.6,
      ),
    );
    final openLocation = widget.onOpenLocation;
    if (openLocation == null ||
        entry.relativeFile?.isNotEmpty != true ||
        (entry.line ?? 0) <= 0) {
      return text;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => openLocation(entry),
              child: text,
            ),
          ),
        ),
        IconButton(
          tooltip: context.tr('Open source location'),
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          padding: EdgeInsets.zero,
          color: color,
          onPressed: () => openLocation(entry),
          icon: const Icon(Icons.open_in_new_rounded, size: 16),
        ),
      ],
    );
  }

  Widget _preview(bool dark) {
    if (widget.log.isEmpty) {
      return Center(
        child: Text(
          context.tr('Build logs will appear here.'),
          style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor),
        ),
      );
    }
    if (_visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            context.tr('No log lines match these filters.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: GlassPalette.of(context).muted),
          ),
        ),
      );
    }
    return Scrollbar(
      controller: _scroll,
      child: SelectionArea(
        child: ListView.builder(
          key: ValueKey(widget.log.session),
          controller: _scroll,
          padding: const EdgeInsets.all(18),
          itemCount: _visible.length,
          itemBuilder: (_, index) => _line(_visible[index], dark),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: GlassPalette.of(context).panelSolid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(child: widget.heading),
                IconButton(
                  tooltip: context.tr('Copy full build log'),
                  onPressed: widget.log.isEmpty
                      ? null
                      : () => Clipboard.setData(
                          ClipboardData(text: widget.log.text),
                        ),
                  icon: const Icon(Icons.content_copy_outlined, size: 18),
                ),
                IconButton(
                  tooltip: context.tr('Save build log'),
                  onPressed: widget.log.isEmpty ? null : _saveLog,
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                ),
              ],
            ),
          ),
          ?widget.summary,
          if (!widget.log.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
              child: Row(
                children: [
                  _filterMenu<BuildLogSource>(
                    label: 'Filter log source',
                    all: 'All sources',
                    value: _source,
                    items: BuildLogSource.values,
                    itemLabel: (source) => source.label,
                    onChanged: (source) =>
                        _filter(source: source, severity: _severity),
                  ),
                  const SizedBox(width: 16),
                  _filterMenu<BuildLogSeverity>(
                    label: 'Filter log severity',
                    all: 'All levels',
                    value: _severity,
                    items: BuildLogSeverity.values,
                    itemLabel: (severity) => severity.label,
                    onChanged: (severity) =>
                        _filter(source: _source, severity: severity),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.zero,
                child: ColoredBox(
                  color: dark
                      ? const Color(0xff181818)
                      : const Color(0xfffafafa),
                  child: _preview(dark),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
