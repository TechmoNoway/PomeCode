import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_pty2/flutter_pty2.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm2/xterm.dart' as xterm;

import 'appearance.dart';
import 'language.dart';

class WorkspaceTerminal extends StatefulWidget {
  const WorkspaceTerminal({
    super.key,
    required this.root,
    required this.active,
  });

  final String root;
  final bool active;

  @override
  State<WorkspaceTerminal> createState() => _WorkspaceTerminalState();
}

class _WorkspaceTerminalState extends State<WorkspaceTerminal> {
  final _focus = FocusNode(debugLabel: 'Project terminal');
  final _terminal = xterm.Terminal(
    maxLines: 4000,
    windowsPtyMode: Platform.isWindows,
  );
  PtySession? _session;
  bool _starting = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    if (widget.active) _activate();
  }

  @override
  void didUpdateWidget(WorkspaceTerminal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _activate();
  }

  void _activate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      _focus.requestFocus();
      if (_session == null && !_starting && _status == null) {
        unawaited(_start());
      }
    });
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _status = null;
    });
    PtySession? session;
    try {
      session = await Pty.spawn(
        PtySpawnOptions(
          executable: Platform.isWindows
              ? '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
                    r'\System32\WindowsPowerShell\v1.0\powershell.exe'
              : Platform.environment['SHELL'] ?? '/bin/sh',
          arguments: Platform.isWindows ? const ['-NoLogo'] : const [],
          workingDirectory: widget.root,
          size: PtySize(
            columns: _terminal.viewWidth,
            rows: _terminal.viewHeight,
          ),
        ),
      );
      if (!mounted) return;
      setState(() {
        _session = session;
        _starting = false;
      });
      if (widget.active) _focus.requestFocus();
      _terminal.onOutput = (data) => unawaited(_send(data));
      _terminal.onResize = (columns, rows, _, _) {
        if (rows > 0 && columns > 0) {
          try {
            _session?.resize(PtySize(columns: columns, rows: rows));
          } on PtyException {
            // A window resize can race with the shell shutting down.
          }
        }
      };
      await const Utf8Decoder(allowMalformed: true)
          .bind(session.output)
          .forEach((data) {
            if (mounted) _terminal.write(data);
          });
      await session.done;
      if (mounted) setState(() => _status = 'Terminal session ended.');
    } catch (error) {
      if (mounted) {
        setState(() => _status = 'Could not open the terminal.');
        _terminal.write('\r\n$error\r\n');
      }
    } finally {
      _terminal.onOutput = null;
      _terminal.onResize = null;
      if (session != null) await session.close();
      if (mounted) {
        setState(() {
          _starting = false;
          _session = null;
        });
      }
    }
  }

  Future<void> _send(String data) async {
    try {
      await _session?.input.writeUtf8(data);
    } on PtyException {
      // The prompt stops accepting input as soon as the session exits.
    }
  }

  @override
  void dispose() {
    _terminal.onOutput = null;
    _terminal.onResize = null;
    final session = _session;
    if (session != null) unawaited(session.close());
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 27,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr(
                      _status ??
                          (_starting ? 'Starting terminal…' : 'Project shell'),
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: colors.muted),
                  ),
                ),
                if (_status != null && _session == null && !_starting)
                  IconButton(
                    tooltip: context.tr('Restart terminal'),
                    style: IconButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: _start,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: xterm.TerminalView(
            _terminal,
            focusNode: _focus,
            readOnly: _session == null,
            theme: Theme.of(context).brightness == Brightness.dark
                ? xterm.TerminalThemes.defaultTheme
                : _lightTerminal,
            backgroundOpacity: 0,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            textStyle: const xterm.TerminalStyle(fontSize: 13),
          ),
        ),
      ],
    );
  }
}

const _lightTerminal = xterm.TerminalTheme(
  cursor: Color(0xff262626),
  selection: Color(0xffcbd9ee),
  foreground: Color(0xff252525),
  background: Color(0xfff7f7f7),
  black: Color(0xff252525),
  red: Color(0xffa1212b),
  green: Color(0xff246233),
  yellow: Color(0xff755000),
  blue: Color(0xff234c9e),
  magenta: Color(0xff7e377f),
  cyan: Color(0xff136475),
  white: Color(0xff444444),
  brightBlack: Color(0xff636363),
  brightRed: Color(0xffad2634),
  brightGreen: Color(0xff28743d),
  brightYellow: Color(0xff7d5600),
  brightBlue: Color(0xff285e97),
  brightMagenta: Color(0xff904583),
  brightCyan: Color(0xff196e7c),
  brightWhite: Color(0xff333333),
  searchHitBackground: Color(0xffe8d398),
  searchHitBackgroundCurrent: Color(0xfff5bd70),
  searchHitForeground: Color(0xff252525),
);
