import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'pome_cli.dart';
import 'simulator_geometry.dart';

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

Stream<T> newestFrames<T extends Object>(Stream<T> frames) {
  late final StreamController<T> output;
  late final StreamSubscription<T> source;
  T? pending;
  var ended = false;
  output = StreamController<T>(
    sync: true,
    onListen: () {
      source = frames.listen(
        (frame) {
          if (output.isPaused) {
            pending = frame;
          } else {
            output.add(frame);
          }
        },
        onError: output.addError,
        onDone: () {
          ended = true;
          if (pending == null) unawaited(output.close());
        },
      );
    },
    onResume: () {
      final frame = pending;
      pending = null;
      if (frame != null) output.add(frame);
      if (ended) unawaited(output.close());
    },
    onCancel: () => source.cancel(),
  );
  return output.stream;
}

class SimulatorViewer extends StatefulWidget {
  const SimulatorViewer({
    super.key,
    required this.device,
    this.title,
    this.embedded = false,
  });

  final String device;
  final String? title;
  final bool embedded;

  @override
  State<SimulatorViewer> createState() => _SimulatorViewerState();
}

class _SimulatorViewerState extends State<SimulatorViewer>
    with WidgetsBindingObserver {
  static const _video = MethodChannel('pomecode/simulator_video');
  static const _windowsInput = MethodChannel('pomecode/simulator_input');
  final _keyboard = FocusNode(debugLabel: 'Simulator keyboard');
  Process? _process;
  ui.Image? _image;
  Size? _frameSize;
  int? _texture;
  int? _decoderSession;
  String _codec = 'h264';
  int _connection = 0;
  int _frameRate = 30;
  String _status = 'Connecting…';
  String _inputStatus = 'Connecting controls…';
  bool _live = false;
  Uint8List? _reference;
  Rect? _inputArea;
  (Size, Rect)? _lastInputArea;
  bool _inputConnected = false;
  bool _aligning = false;
  Timer? _alignmentRetry;
  int _alignmentAttempts = 0;
  int? _pointer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _windowsInput.setMethodCallHandler((call) async {
      if (call.method == 'text' && call.arguments is String) {
        _forwardText(call.arguments as String);
      }
    });
    _keyboard.addListener(_releaseOnFocusLoss);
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
    final codec = _codec;
    final fps = _frameRate;
    final previous = _process;
    _releasePointer();
    _process = null;
    if (previous != null) unawaited(_disconnect(previous));
    final oldDecoder = _decoderSession;
    _decoderSession = null;
    _texture = null;
    final oldImage = _image;
    _image = null;
    _alignmentRetry?.cancel();
    _alignmentAttempts = 0;
    _pointer = null;
    setState(() {
      _status = 'Connecting…';
      _live = false;
      _frameSize = null;
      _reference = null;
      _inputArea = null;
      _inputConnected = false;
      _aligning = false;
      _inputStatus = 'Connecting controls…';
    });
    oldImage?.dispose();

    int? decoder;
    try {
      if (oldDecoder != null) await _closeDecoder(oldDecoder);
      if (!_current(connection)) return;
      if (codec == 'h264') {
        final surface = await _video.invokeListMethod<int>('open', fps);
        if (surface == null) throw StateError('Could not open H.264 decoder.');
        decoder = surface[0];
        if (!_current(connection)) return;
        _decoderSession = decoder;
        _texture = surface[1];
      }
      final cli = locatePomeCLI();
      final process = await Process.start(
        cli.path,
        pomeArguments([
          'stream',
          '--input',
          '--fps',
          '$fps',
          '--codec',
          codec,
          if (widget.device.isNotEmpty) ...['--device', widget.device],
        ]),
        workingDirectory: cli.parent.path,
      );
      if (_current(connection)) _process = process;
      unawaited(
        process.stdin.done.then<void>(
          (_) {},
          onError: (Object _) {
            if (!_current(connection)) return;
            setState(() {
              _inputConnected = false;
              _inputStatus = 'Controls disconnected · Reconnect';
            });
            _pointer = null;
            unawaited(_disconnect(process));
          },
        ),
      );
      var diagnostic = '';
      final log = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
            final message = line.trim();
            const inputPrefix = '@pome-input ';
            const referencePrefix = '@pome-input-reference ';
            if (message == '@pome-input-reference-failed') {
              if (_current(connection)) _retryAlignment();
              return;
            }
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
                _inputConnected = status == 'Input ready';
                _inputStatus = _inputConnected
                    ? (_inputArea == null ? 'Aligning iPhone screen…' : status)
                    : status;
                if (status != 'Input ready') _inputArea = null;
              });
              if (status != 'Input ready') {
                _alignmentRetry?.cancel();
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
        final packets = simulatorFrames(process.stdout);
        // H.264 frames may reference previous frames. Feed every access unit.
        await for (final packet
            in codec == 'h264' ? packets : newestFrames(packets)) {
          if (!_current(connection)) break;
          if (decoder != null) {
            final size = await _video.invokeListMethod<int>('push', [
              decoder,
              packet,
            ]);
            if (!_current(connection)) break;
            if (size != null) {
              _showFrame(
                connection,
                Size(size[0].toDouble(), size[1].toDouble()),
              );
            }
            continue;
          }
          final imageCodec = await ui.instantiateImageCodec(packet);
          final ui.Image image;
          try {
            image = (await imageCodec.getNextFrame()).image;
          } finally {
            imageCodec.dispose();
          }
          if (!_current(connection)) {
            image.dispose();
            break;
          }
          final previousImage = _image;
          _image = image;
          _showFrame(
            connection,
            Size(image.width.toDouble(), image.height.toDouble()),
            repaint: true,
          );
          previousImage?.dispose();
        }
      } finally {
        await _disconnect(process);
        await log;
      }
      final exitCode = await process.exitCode;
      if (!_current(connection)) return;
      if (codec == 'h264' && diagnostic.contains('or newer for H.264')) {
        _codec = 'jpeg';
        unawaited(_connect());
        return;
      }
      setState(() {
        _live = false;
        _status = exitCode != 0 && diagnostic.isNotEmpty
            ? diagnostic.replaceFirst(RegExp(r'^pome:\s*'), '')
            : 'Simulator stream disconnected';
      });
    } catch (error) {
      if (!_current(connection)) return;
      if (codec == 'h264' && error is PlatformException) {
        _codec = 'jpeg';
        unawaited(_connect());
        return;
      }
      setState(() {
        _live = false;
        _status = 'Simulator stream disconnected · $error';
      });
    } finally {
      if (_current(connection)) {
        _process = null;
        _decoderSession = null;
        _texture = null;
      }
      if (decoder != null) await _closeDecoder(decoder);
    }
  }

  static Future<void> _closeDecoder(int decoder) async {
    await _video.invokeMethod<void>('close', [decoder]);
  }

  void _showFrame(int connection, Size size, {bool repaint = false}) {
    if (repaint || !_live || size != _frameSize) {
      setState(() {
        if (size != _frameSize) {
          _releasePointer();
          final previous = _lastInputArea;
          _inputArea = previous?.$1 == size ? previous?.$2 : null;
          if (_inputConnected) {
            _inputStatus = _inputArea == null
                ? 'Aligning iPhone screen…'
                : 'Input ready';
            _retryAlignment();
          }
        }
        _frameSize = size;
        _live = true;
        _status = 'Live · ${size.width.toInt()} × ${size.height.toInt()}';
      });
    }
    if (_reference != null) unawaited(_alignScreen(connection));
  }

  Future<ui.Image?> _windowImage() async {
    final decoder = _decoderSession;
    if (decoder == null) return _image?.clone();
    final snapshot = await _video.invokeListMethod<Object>('snapshot', [
      decoder,
    ]);
    if (snapshot == null) return null;
    final result = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      snapshot[2] as Uint8List,
      snapshot[0] as int,
      snapshot[1] as int,
      ui.PixelFormat.rgba8888,
      result.complete,
    );
    return result.future;
  }

  Future<void> _alignScreen(int connection) async {
    final reference = _reference;
    if (!_current(connection) || _aligning || reference == null || !_live) {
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
        final window = await _windowImage();
        if (window == null) break;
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
    if (!_current(connection) || !_live || !_inputConnected) return;
    setState(() {
      _aligning = false;
      if (area != null) {
        _inputArea = area;
        _lastInputArea = (_frameSize!, area);
      }
      _inputStatus = _inputArea == null
          ? 'Aligning iPhone screen…'
          : 'Input ready';
    });
    if (_inputArea == null) _retryAlignment();
  }

  bool get _canControl => _live && _inputConnected;

  void _retryAlignment() {
    if (!_inputConnected || _alignmentRetry?.isActive == true) return;
    if (_alignmentAttempts >= 3) {
      setState(() => _inputStatus = 'Click the iPhone image to align controls');
      return;
    }
    _alignmentRetry = Timer(const Duration(seconds: 2), () {
      if (!_canControl || _inputArea != null) return;
      _alignmentAttempts++;
      _sendInput({'type': 'align'});
    });
  }

  void _releaseOnFocusLoss() {
    if (!_keyboard.hasFocus) _releasePointer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _releasePointer();
  }

  void _releasePointer() {
    if (_pointer == null) return;
    _pointer = null;
    _sendInput({'type': 'release'});
  }

  void _sendInput(Map<String, Object> event) {
    final process = _process;
    if (!_canControl || process == null) return;
    try {
      process.stdin.writeln(jsonEncode(event));
    } on StateError {
      unawaited(_disconnect(process));
    }
  }

  KeyEventResult _keyEvent(FocusNode node, KeyEvent event) {
    if (!_canControl || !_keyboard.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyDownEvent &&
        keyboard.isControlPressed &&
        event.logicalKey == LogicalKeyboardKey.keyV) {
      unawaited(_paste());
      return KeyEventResult.handled;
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
    if (key == null) {
      final character = event.character;
      if (keyboard.isControlPressed ||
          keyboard.isAltPressed ||
          keyboard.isMetaPressed ||
          character == null) {
        return KeyEventResult.ignored;
      }
      _forwardText(character);
      return KeyEventResult.handled;
    }
    _sendInput({'type': 'key', 'key': key});
    return KeyEventResult.handled;
  }

  Future<void> _paste() async {
    final connection = _connection;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null && _current(connection)) _forwardText(text);
  }

  void _forwardText(String text) {
    if (!_keyboard.hasFocus || !_canControl) return;
    final printable = text.codeUnits
        .where((code) => code >= 32 && code <= 126)
        .toList();
    for (var offset = 0; offset < printable.length; offset += 128) {
      _sendInput({
        'type': 'text',
        'text': String.fromCharCodes(printable.skip(offset).take(128)),
      });
    }
  }

  void _pointerEvent(String type, PointerEvent event, Rect image) {
    final normalized = _inputArea;
    if (normalized == null) {
      if (type == 'press' &&
          _canControl &&
          image.contains(event.localPosition)) {
        _keyboard.requestFocus();
        _alignmentAttempts = 0;
        setState(() => _inputStatus = 'Aligning iPhone screen…');
        _sendInput({'type': 'align'});
      }
      return;
    }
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
    if (event is PointerCancelEvent || screen.isEmpty) {
      _releasePointer();
      return;
    }
    final input = <String, Object>{
      'type': type,
      'x': ((local.dx - screen.left) / screen.width).clamp(0.0, 0.99999),
      'y': ((local.dy - screen.top) / screen.height).clamp(0.0, 0.99999),
    };
    if (type == 'release') _pointer = null;
    _sendInput(input);
  }

  Widget _surface() => Focus(
    focusNode: _keyboard,
    onKeyEvent: _keyEvent,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = _frameSize;
        final texture = _texture;
        final viewport = constraints.biggest;
        final area = size == null
            ? Rect.zero
            : Alignment.center.inscribe(
                applyBoxFit(BoxFit.contain, size, viewport).destination,
                Offset.zero & viewport,
              );
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _pointerEvent('press', event, area),
          onPointerMove: (event) => _pointerEvent('move', event, area),
          onPointerUp: (event) => _pointerEvent('release', event, area),
          onPointerCancel: (event) => _pointerEvent('release', event, area),
          child: ColoredBox(
            color: size == null ? GlassPalette.of(context).well : Colors.black,
            child: size == null
                ? Center(
                    child: Icon(
                      Icons.phone_iphone_rounded,
                      size: 48,
                      color: GlassPalette.of(context).accent,
                    ),
                  )
                : texture == null
                ? RawImage(image: _image, fit: BoxFit.contain)
                : Center(
                    child: SizedBox.fromSize(
                      size: area.size,
                      child: Texture(textureId: texture),
                    ),
                  ),
          ),
        );
      },
    ),
  );

  @override
  void dispose() {
    _releasePointer();
    _connection++;
    WidgetsBinding.instance.removeObserver(this);
    _alignmentRetry?.cancel();
    final process = _process;
    if (process != null) unawaited(_disconnect(process));
    _windowsInput.setMethodCallHandler(null);
    _keyboard.dispose();
    _image?.dispose();
    super.dispose();
  }

  Widget _toolbar() => LayoutBuilder(
    builder: (context, constraints) {
      final title = Text(
        context.tr(widget.title ?? 'iPhone Simulator'),
        style: sectionTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      final controls = Wrap(
        spacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PopupMenuButton<String>(
            initialValue: _codec,
            tooltip: context.tr('Video codec'),
            onSelected: (codec) {
              if (_codec == codec) return;
              _codec = codec;
              unawaited(_connect());
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'h264', child: Text('H.264')),
              PopupMenuItem(value: 'jpeg', child: Text('JPEG')),
            ],
            child: _toolbarLabel(_codec == 'h264' ? 'H.264' : 'JPEG'),
          ),
          PopupMenuButton<int>(
            initialValue: _frameRate,
            tooltip: context.tr('Maximum capture frame rate'),
            onSelected: (rate) {
              if (_frameRate == rate) return;
              _frameRate = rate;
              unawaited(_connect());
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 30, child: Text(context.tr('30 FPS max'))),
              PopupMenuItem(value: 60, child: Text(context.tr('60 FPS max'))),
            ],
            child: _toolbarLabel('$_frameRate FPS'),
          ),
          IconButton(
            tooltip: context.tr('Reconnect'),
            onPressed: _connect,
            icon: const Icon(Icons.refresh_rounded, size: 19),
          ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.only(left: 4),
        child: constraints.maxWidth < 390
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, controls],
              )
            : Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 8),
                  controls,
                ],
              ),
      );
    },
  );

  Widget _toolbarLabel(String label) {
    final muted = GlassPalette.of(context).muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: muted),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    if (widget.embedded) {
      return ColoredBox(
        color: colors.surface,
        child: Column(
          children: [
            Expanded(child: _surface()),
            SizedBox(
              height: 27,
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  const Icon(Icons.phone_iphone, size: 14),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.message(_status),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr('Reconnect'),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.refresh, size: 15),
                    onPressed: _connect,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.all(8),
        child: Material(
          color: colors.panelSolid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: colors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toolbar(),
                const Divider(height: 5),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _surface(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 11),
                  child: Row(
                    children: [
                      Icon(
                        _live
                            ? Icons.videocam_outlined
                            : Icons.videocam_off_outlined,
                        size: 16,
                        color: _live ? colors.success : colors.muted,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _live
                              ? '${context.message(_status)} · ${context.message(_inputStatus)}'
                              : context.message(_status),
                          style: TextStyle(
                            color: _live ? colors.success : colors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
