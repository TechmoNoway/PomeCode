import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'simulator_geometry.dart';

File locatePomeCLI() {
  final directory = File(Platform.resolvedExecutable).parent.path;
  final file = File(
    Platform.environment['POMECODE_CLI'] ??
        '$directory${Platform.pathSeparator}pome.exe',
  ).absolute;
  if (!file.existsSync()) {
    throw StateError('PomeCode CLI missing at ${file.path}');
  }
  return file;
}

Stream<Uint8List> simulatorFrames(Stream<List<int>> bytes) async* {
  const maxFrameSize = 4 * 1024 * 1024;
  final chunks = StreamIterator(bytes);
  List<int> chunk = const [];
  var offset = 0;

  Future<Uint8List?> read(int length, {bool allowEof = false}) async {
    final buffer = Uint8List(length);
    var count = 0;
    while (count < length) {
      while (offset == chunk.length) {
        if (!await chunks.moveNext()) {
          if (allowEof && count == 0) return null;
          throw const FormatException('Incomplete simulator frame');
        }
        chunk = chunks.current;
        offset = 0;
      }
      final available = chunk.length - offset;
      final remaining = length - count;
      final size = available < remaining ? available : remaining;
      buffer.setRange(count, count + size, chunk, offset);
      offset += size;
      count += size;
    }
    return buffer;
  }

  try {
    while (true) {
      final header = await read(4, allowEof: true);
      if (header == null) return;
      final length = ByteData.sublistView(header).getUint32(0);
      if (length == 0) continue; // Heartbeat
      if (length > maxFrameSize) {
        throw const FormatException('Invalid simulator frame size');
      }
      yield (await read(length))!;
    }
  } finally {
    await chunks.cancel();
  }
}

class SimulatorViewer extends StatefulWidget {
  const SimulatorViewer({super.key, required this.device, required this.title});

  final String device;
  final String title;

  @override
  State<SimulatorViewer> createState() => _SimulatorViewerState();
}

class _SimulatorViewerState extends State<SimulatorViewer> {
  final _keyboard = FocusNode(debugLabel: 'Simulator keyboard');
  final _text = TextEditingController();
  Process? _process;
  ui.Image? _image;
  int _connection = 0;
  String _status = 'Connecting…';
  String _inputStatus = 'Connecting controls…';
  bool _live = false;
  Uint8List? _reference;
  Rect? _inputArea;
  bool _aligning = false;
  int? _pointer;

  @override
  void initState() {
    super.initState();
    _text.addListener(_forwardText);
    unawaited(_connect());
  }

  static Future<void> _disconnect(Process process) async {
    try {
      await process.stdin.close();
    } catch (_) {
      process.kill();
    }
  }

  bool _current(int connection) => mounted && connection == _connection;

  Future<void> _connect() async {
    final connection = ++_connection;
    final previous = _process;
    _process = null;
    if (previous != null) unawaited(_disconnect(previous));
    _pointer = null;
    _keyboard.unfocus();
    setState(() {
      _status = 'Connecting…';
      _live = false;
      _reference = null;
      _inputArea = null;
      _aligning = false;
      _inputStatus = 'Connecting controls…';
    });

    try {
      final cli = locatePomeCLI();
      final process = await Process.start(cli.path, [
        'stream',
        '--input',
        if (widget.device.isNotEmpty) ...['--device', widget.device],
      ], workingDirectory: cli.parent.path);
      if (_current(connection)) _process = process;
      var diagnostic = '';
      final log = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
            final message = line.trim();
            const inputPrefix = '@pome-input ';
            const referencePrefix = '@pome-input-reference ';
            if (message.startsWith(referencePrefix)) {
              if (!_current(connection)) return;
              _reference = base64Decode(
                message.substring(referencePrefix.length),
              );
              if (_live) unawaited(_alignScreen(connection));
              return;
            }
            if (message.startsWith(inputPrefix)) {
              if (!_current(connection)) return;
              final status = message.substring(inputPrefix.length);
              setState(() {
                _inputStatus = status == 'Input ready'
                    ? 'Aligning iPhone screen…'
                    : status;
                if (status != 'Input ready') _inputArea = null;
              });
              if (status != 'Input ready') {
                _pointer = null;
                _keyboard.unfocus();
              }
              return;
            }
            if (message.isNotEmpty && !message.startsWith('capturing')) {
              if (diagnostic.isEmpty || !message.startsWith('pome: stream ')) {
                diagnostic = message;
              }
            }
          });
      try {
        if (!_current(connection)) {
          unawaited(_disconnect(process));
        }
        await for (final jpeg in simulatorFrames(process.stdout)) {
          if (!_current(connection)) break;
          final codec = await ui.instantiateImageCodec(jpeg);
          final ui.Image image;
          try {
            image = (await codec.getNextFrame()).image;
          } finally {
            codec.dispose();
          }
          if (!_current(connection)) {
            image.dispose();
            break;
          }
          final previousImage = _image;
          setState(() {
            _image = image;
            _live = true;
            _status = 'Live · ${image.width} × ${image.height}';
          });
          previousImage?.dispose();
          if (_reference != null) unawaited(_alignScreen(connection));
        }
      } finally {
        await _disconnect(process);
        await log;
      }
      final exitCode = await process.exitCode;
      if (!_current(connection)) return;
      setState(() {
        _live = false;
        _status = exitCode != 0 && diagnostic.isNotEmpty
            ? diagnostic.replaceFirst(RegExp(r'^pome:\s*'), '')
            : 'Simulator stream disconnected';
      });
    } catch (error) {
      if (!_current(connection)) return;
      setState(() {
        _live = false;
        _status = 'Simulator stream disconnected · $error';
      });
    } finally {
      if (_current(connection)) _process = null;
    }
  }

  Future<void> _alignScreen(int connection) async {
    final reference = _reference;
    if (!_current(connection) ||
        _aligning ||
        reference == null ||
        _image == null) {
      return;
    }
    _reference = null;
    _aligning = true;
    ui.Image? screen;
    Rect? area;
    try {
      final codec = await ui.instantiateImageCodec(reference);
      try {
        screen = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      for (
        var attempt = 0;
        attempt < 3 && _current(connection) && _live;
        attempt++
      ) {
        final window = _image!.clone();
        try {
          area = await findSimulatorScreen(window, screen);
        } finally {
          window.dispose();
        }
        if (area != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } on Exception {
      area = null;
    } finally {
      screen?.dispose();
    }
    if (!_current(connection) || !_live) return;
    setState(() {
      _aligning = false;
      _inputArea = area;
      _inputStatus = area == null
          ? 'Could not align the iPhone screen. Reconnect to retry.'
          : 'Input ready';
    });
  }

  bool get _canControl => _live && _inputArea != null;

  void _sendInput(Map<String, Object> event) {
    final process = _process;
    if (!_canControl || process == null) return;
    try {
      process.stdin.writeln(jsonEncode(event));
    } on StateError {
      unawaited(_disconnect(process));
    }
  }

  void _forwardText() {
    final value = _text.value;
    if (value.text.isEmpty || !value.composing.isCollapsed) return;
    _text.clear();
    final runes = value.text.runes.toList(growable: false);
    for (var start = 0; start < runes.length; start += 128) {
      _sendInput({
        'type': 'text',
        'text': String.fromCharCodes(runes.skip(start).take(128)),
      });
    }
  }

  KeyEventResult _keyEvent(FocusNode node, KeyEvent event) {
    if (!_canControl || !_keyboard.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = switch (event.logicalKey) {
      LogicalKeyboardKey.backspace => 'backspace',
      LogicalKeyboardKey.delete => 'delete',
      LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => 'enter',
      LogicalKeyboardKey.tab => 'tab',
      LogicalKeyboardKey.escape => 'escape',
      LogicalKeyboardKey.arrowLeft => 'left',
      LogicalKeyboardKey.arrowRight => 'right',
      LogicalKeyboardKey.arrowUp => 'up',
      LogicalKeyboardKey.arrowDown => 'down',
      _ => null,
    };
    if (key == null) return KeyEventResult.ignored;
    _sendInput({'type': 'key', 'key': key});
    return KeyEventResult.handled;
  }

  void _pointerEvent(String type, PointerEvent event, Rect image) {
    final normalized = _inputArea;
    if (normalized == null) return;
    final screen = Rect.fromLTWH(
      image.left + normalized.left * image.width,
      image.top + normalized.top * image.height,
      normalized.width * image.width,
      normalized.height * image.height,
    );
    final local = event.localPosition;
    if (type == 'press') {
      if (!_canControl ||
          _pointer != null ||
          event.buttons & kPrimaryButton == 0 ||
          !screen.contains(local)) {
        return;
      }
      _pointer = event.pointer;
      _keyboard.requestFocus();
    } else if (_pointer != event.pointer) {
      return;
    }
    if (type == 'release') _pointer = null;
    if (event is PointerCancelEvent || screen.isEmpty) {
      _sendInput({'type': 'release'});
      return;
    }
    _sendInput({
      'type': type,
      'x': ((local.dx - screen.left) / screen.width).clamp(0.0, 0.99999),
      'y': ((local.dy - screen.top) / screen.height).clamp(0.0, 0.99999),
    });
  }

  Widget _surface() => Focus(
    onKeyEvent: _keyEvent,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final frame = _image;
        final viewport = constraints.biggest;
        final area = frame == null
            ? Rect.zero
            : Alignment.center.inscribe(
                applyBoxFit(
                  BoxFit.contain,
                  Size(frame.width.toDouble(), frame.height.toDouble()),
                  viewport,
                ).destination,
                Offset.zero & viewport,
              );
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: area.left,
              top: area.top,
              width: 1,
              height: 1,
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0,
                    child: EditableText(
                      controller: _text,
                      focusNode: _keyboard,
                      style: const TextStyle(fontSize: 14),
                      cursorColor: Colors.white,
                      backgroundCursorColor: Colors.black,
                      autocorrect: false,
                      enableSuggestions: false,
                    ),
                  ),
                ),
              ),
            ),
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) => _pointerEvent('press', event, area),
              onPointerMove: (event) => _pointerEvent('move', event, area),
              onPointerUp: (event) => _pointerEvent('release', event, area),
              onPointerCancel: (event) => _pointerEvent('release', event, area),
              child: ColoredBox(
                color: Colors.black,
                child: frame == null
                    ? const Icon(Icons.phone_iphone, size: 54)
                    : RawImage(image: frame, fit: BoxFit.contain),
              ),
            ),
          ],
        );
      },
    ),
  );

  @override
  void dispose() {
    _connection++;
    final process = _process;
    if (process != null) unawaited(_disconnect(process));
    _text.dispose();
    _keyboard.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          tooltip: 'Reconnect',
          onPressed: _connect,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Column(
      children: [
        Expanded(child: _surface()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            _live ? '$_status · $_inputStatus' : _status,
            style: TextStyle(
              color: _live ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        ),
      ],
    ),
  );
}
