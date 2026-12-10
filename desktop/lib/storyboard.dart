import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

import 'language.dart';

const storyboardObjects = <String, String>{
  'Label': 'label',
  'Button': 'button',
  'Text Field': 'textField',
  'Switch': 'switch',
  'View': 'view',
};

XmlElement? _child(XmlElement parent, String name, String key) => parent
    .findElements(name)
    .where((e) => e.getAttribute('key') == key)
    .firstOrNull;

/// Keep the source document intact when editing individual Interface Builder nodes.
class StoryboardModel {
  StoryboardModel(String source) : xml = XmlDocument.parse(source);
  final XmlDocument xml;
  List<XmlElement> get scenes => [
    for (final vc in xml.findAllElements('viewController'))
      ?_child(vc, 'view', 'view'),
  ];
  XmlElement? byId(String? id) => id == null
      ? null
      : xml.descendants
            .whereType<XmlElement>()
            .where((e) => e.getAttribute('id') == id)
            .firstOrNull;
  Rect frame(XmlElement e) {
    final rect = _child(e, 'rect', 'frame');
    double read(String k, double fallback) =>
        double.tryParse(rect?.getAttribute(k) ?? '') ?? fallback;
    return Rect.fromLTWH(
      read('x', 0),
      read('y', 0),
      read('width', 100).clamp(1, 1800),
      read('height', 30).clamp(1, 2400),
    );
  }

  String caption(XmlElement e) =>
      e.getAttribute('text') ??
      e.getAttribute('placeholder') ??
      _child(e, 'state', 'normal')?.getAttribute('title') ??
      '';
  void setCaption(XmlElement e, String text) {
    if (e.name.local == 'button') {
      final state = _child(e, 'state', 'normal') ?? XmlElement(XmlName('state'))
        ..setAttribute('key', 'normal');
      if (state.parent == null) e.children.add(state);
      state.setAttribute('title', text);
    } else {
      e.setAttribute(
        e.name.local == 'textField' ? 'placeholder' : 'text',
        text,
      );
    }
  }

  void move(XmlElement e, Offset position) {
    final rect = _child(e, 'rect', 'frame');
    rect?.setAttribute('x', position.dx.round().toString());
    rect?.setAttribute('y', position.dy.round().toString());
  }

  bool canMove(XmlElement e) {
    final id = e.getAttribute('id');
    return _child(e, 'rect', 'frame') != null &&
        !xml
            .findAllElements('constraint')
            .any(
              (c) =>
                  c.getAttribute('firstItem') == id ||
                  c.getAttribute('secondItem') == id,
            );
  }

  String add(String type, XmlElement scene) {
    final group =
        scene.getElement('subviews') ?? XmlElement(XmlName('subviews'));
    if (group.parent == null) {
      final index = scene.children.indexWhere(
        (e) =>
            e is XmlElement &&
            ['color', 'constraints', 'viewLayoutGuide'].contains(e.name.local),
      );
      scene.children.insert(index < 0 ? scene.children.length : index, group);
    }
    final random = Random.secure();
    String segment(int n) =>
        List.generate(n, (_) => random.nextInt(36).toRadixString(36)).join();
    String id;
    do {
      id = '${segment(3)}-${segment(2)}-${segment(3)}';
    } while (byId(id) != null);
    final element = XmlElement(XmlName(type))..setAttribute('id', id);
    final size = switch (type) {
      'switch' => const Size(51, 31),
      'view' => const Size(120, 90),
      _ => const Size(120, 35),
    };
    final rect = XmlElement(XmlName('rect'))
      ..setAttribute('key', 'frame')
      ..setAttribute('x', '24')
      ..setAttribute('y', '${70 + 42 * (group.childElements.length % 12)}')
      ..setAttribute('width', '${size.width.round()}')
      ..setAttribute('height', '${size.height.round()}');
    element.children.add(rect);
    if (['button', 'textField', 'label'].contains(type)) {
      setCaption(
        element,
        storyboardObjects.keys.firstWhere(
          (key) => storyboardObjects[key] == type,
        ),
      );
    }
    group.children.add(element);
    return id;
  }
}

class StoryboardCanvas extends StatefulWidget {
  const StoryboardCanvas({
    super.key,
    required this.model,
    required this.selected,
    required this.select,
    required this.sceneId,
    required this.selectScene,
    required this.onEdit,
  });
  final StoryboardModel model;
  final String? selected, sceneId;
  final ValueChanged<String?> select, selectScene;
  final VoidCallback onEdit;
  @override
  State<StoryboardCanvas> createState() => _StoryboardCanvasState();
}

class _StoryboardCanvasState extends State<StoryboardCanvas> {
  String? dragging;
  Offset delta = Offset.zero;
  Widget _node(XmlElement node) {
    final id = node.getAttribute('id'), type = node.name.local;
    final rect = widget.model
        .frame(node)
        .shift(id == dragging ? delta : Offset.zero);
    final selected = id != null && widget.selected == id;
    final text = widget.model.caption(node);
    final control = switch (type) {
      'switch' => const Icon(Icons.toggle_on, size: 31, color: Colors.green),
      'imageView' => const Icon(Icons.image_outlined, color: Colors.grey),
      _ => Text(
        text,
        style: TextStyle(
          fontSize: 17,
          color: type == 'button' ? Colors.blue : Colors.black87,
        ),
      ),
    };
    return Positioned.fromRect(
      rect: rect,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.select(id),
        onPanStart: widget.model.canMove(node)
            ? (_) {
                widget.select(id);
                setState(() {
                  dragging = id;
                  delta = Offset.zero;
                });
              }
            : null,
        onPanUpdate: (event) {
          if (dragging == id) setState(() => delta += event.delta);
        },
        onPanEnd: (_) {
          if (dragging != id || id == null) return;
          widget.model.move(node, widget.model.frame(node).topLeft + delta);
          setState(() {
            dragging = null;
            delta = Offset.zero;
          });
          widget.onEdit();
        },
        onPanCancel: () => setState(() {
          dragging = null;
          delta = Offset.zero;
        }),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: type == 'view' ? const Color(0xffe9e9ed) : null,
            border: selected
                ? Border.all(color: Colors.blue, width: 2)
                : type == 'textField'
                ? Border.all(color: Colors.grey)
                : null,
          ),
          child: Stack(
            children: [
              if (type != 'view')
                Align(
                  alignment: type == 'button'
                      ? Alignment.center
                      : Alignment.centerLeft,
                  child: control,
                ),
              for (final child
                  in node.getElement('subviews')?.childElements ??
                      <XmlElement>[])
                _node(child),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scenes = widget.model.scenes;
    if (scenes.isEmpty) {
      return Center(child: Text(context.tr('No view controller scene')));
    }
    final scene =
        scenes
            .where((e) => e.getAttribute('id') == widget.sceneId)
            .firstOrNull ??
        scenes.first;
    final frame = widget.model.frame(scene);
    return Column(
      children: [
        SizedBox(
          height: 32,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: scene.getAttribute('id'),
              isDense: true,
              items: [
                for (var i = 0; i < scenes.length; i++)
                  DropdownMenuItem(
                    value: scenes[i].getAttribute('id'),
                    child: Text(
                      'View Controller ${i + 1}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
              onChanged: widget.selectScene,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: frame.width,
                height: frame.height,
                child: ColoredBox(
                  color: Colors.white,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => widget.select(null),
                        ),
                      ),
                      for (final node
                          in scene.getElement('subviews')?.childElements ??
                              <XmlElement>[])
                        _node(node),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
