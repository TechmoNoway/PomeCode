import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'build_log.dart';
import 'language.dart';

const filePickerChannel = MethodChannel('pomecode/folder');

class BuildConsole extends StatefulWidget {
  const BuildConsole({
    super.key,
    required this.log,
    required this.heading,
    this.onOpenLocation,
  });

  final BuildLog log;
  final Widget heading;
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
      BuildLogSeverity.error => const Color(0xffffa4a4),
      BuildLogSeverity.warning => const Color(0xffffd490),
      BuildLogSeverity.note => const Color(0xffa8c8f4),
      BuildLogSeverity.info =>
        dark ? const Color(0xfff0efed) : const Color(0xfff4e9ee),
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
              style: const TextStyle(color: Color(0xffb9b8b5)),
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
    if (widget.log.isEmpty) return _ConsoleStandby(dark: dark);
    if (_visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            context.tr('No log lines match these filters.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xffd9d4d8)),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 14, 4),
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
        if (!widget.log.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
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
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: ColoredBox(
                color: dark ? const Color(0xff161616) : const Color(0xff261e2a),
                child: _preview(dark),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConsoleStandby extends StatelessWidget {
  const _ConsoleStandby({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0, -0.12),
        radius: 0.83,
        colors: dark
            ? const [Color(0xff292929), Color(0xff1c1c1c), Color(0xff161616)]
            : const [Color(0xff4e3245), Color(0xff2d222f), Color(0xff231e28)],
      ),
    ),
    child: CustomPaint(
      painter: _ConsoleGrid(
        dark ? const Color(0x20ffffff) : const Color(0x24ebc3d2),
      ),
      child: LayoutBuilder(
        builder: (context, size) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (size.maxHeight >= 174 && size.maxWidth >= 190) ...[
                  SizedBox(
                    width: 180,
                    height: 134,
                    child: CustomPaint(painter: _DeviceLayers(dark: dark)),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  context.tr('Build logs will appear here.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: dark
                        ? const Color(0xffb9b8b5)
                        : const Color(0xffe0cdd8),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ConsoleGrid extends CustomPainter {
  const _ConsoleGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    for (double y = 12; y < size.height; y += 18) {
      for (double x = 12; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), 0.75, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_ConsoleGrid oldDelegate) => color != oldDelegate.color;
}

// Three rounded device planes share a projection so their edges line up.
class _DeviceLayers extends CustomPainter {
  const _DeviceLayers({required this.dark});
  final bool dark;

  static final _silhouette = RRect.fromRectAndRadius(
    const Rect.fromLTWH(-35, -61, 70, 122),
    const Radius.circular(12),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, 42);
    final surfaces = dark
        ? const [
            (44.0, Color(0xff393939), Color(0xff222222), Color(0xff5d5c5b)),
            (24.0, Color(0xff646361), Color(0xff373737), Color(0xff989794)),
            (0.0, Color(0xffcecdca), Color(0xff777674), Color(0xffe5e4e1)),
          ]
        : const [
            (44.0, Color(0xff584054), Color(0xff382c3e), Color(0xff967287)),
            (24.0, Color(0xff936079), Color(0xff50384e), Color(0xffc68ea7)),
            (0.0, Color(0xffefa8a8), Color(0xff975275), Color(0xffffd4ca)),
          ];
    for (final (drop, highlight, shade, edge) in surfaces) {
      canvas.save();
      canvas.translate(0, drop);
      canvas.scale(1.12, 0.55);
      canvas.rotate(0.91);
      canvas.drawRRect(
        _silhouette,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [highlight, shade],
          ).createShader(_silhouette.outerRect),
      );
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = edge;
      canvas.drawRRect(_silhouette, stroke);
      if (drop == 0) {
        final ink = Paint()
          ..color = dark ? const Color(0xff202020) : const Color(0xff42293e);
        canvas.drawRRect(_silhouette.deflate(4.5), ink);
        canvas.drawRRect(
          RRect.fromLTRBR(-8, -52, 8, -49, const Radius.circular(2)),
          stroke..style = PaintingStyle.fill,
        );
        stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(
          Path()
            ..moveTo(-12, -7)
            ..lineTo(-5, 0)
            ..lineTo(-12, 7),
          stroke,
        );
        canvas.drawLine(const Offset(1, 7), const Offset(12, 7), stroke);
        canvas.drawLine(
          const Offset(-8, 50),
          const Offset(8, 50),
          stroke..strokeWidth = 2,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DeviceLayers oldDelegate) => dark != oldDelegate.dark;
}
