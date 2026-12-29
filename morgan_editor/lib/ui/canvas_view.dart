import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

/// Which part of a picture or map is shown, and how large. A document keeps it while another one is open.
class ViewPort extends ChangeNotifier {
  /// Screen pixels per pixel of the content, from small to large. Whole steps keep pixels square.
  final List<double> levels;
  final double start;

  ViewPort({this.levels = const [0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8], this.start = 1});

  double _zoom = 0;
  Offset _offset = Offset.zero;
  Size _view = Size.zero;
  Size _content = Size.zero;

  double get zoom => _zoom == 0 ? start : _zoom;

  /// Place of the content's corner in the view.
  Offset get offset => _offset;
  Rect get shown => (-_offset / zoom) & (_view / zoom);

  Offset toContent(Offset inView) => (inView - _offset) / zoom;

  /// Called with every layout; the first one puts the content into the middle.
  void _layout(Size view, Size content) {
    if (view == _view && content == _content) return;
    final first = _view.isEmpty;
    final grown = view != _view && !first ? (view - _view as Offset) / 2 : Offset.zero;
    _view = view;
    _content = content;
    if (_zoom == 0) {
      _zoom = start == 0 ? _fitting(content) : start;
      // The bar with the zoom is built before the canvas.
      WidgetsBinding.instance.addPostFrameCallback((_) => hasListeners ? notifyListeners() : null);
      _offset = Offset(math.max(12, (view.width - content.width * _zoom) / 2), math.max(12, (view.height - content.height * _zoom) / 2));
    } else {
      _offset += Offset(grown.dx, 0);
      if (first) _fill();
    }
    _clamp();
  }

  double _fitting(Size content) {
    if (content.isEmpty || _view.isEmpty) return 1;
    final most = math.min((_view.width - 24) / content.width, (_view.height - 24) / content.height);
    return levels.lastWhere((l) => l <= most, orElse: () => levels.first);
  }

  /// Part of the content stays in sight.
  void _clamp() {
    const left = 40.0;
    final (w, h) = (_content.width * zoom, _content.height * zoom);
    _offset = Offset(
      _offset.dx.clamp(left - w, math.max(left - w, _view.width - left)).roundToDouble(),
      _offset.dy.clamp(left - h, math.max(left - h, _view.height - left)).roundToDouble(),
    );
  }

  /// Leaves no more room beside the content than there must be.
  void _fill() {
    double of(double at, double view, double content) => content < view - 24 ? (view - content) / 2 : at.clamp(view - content - 12, 12);
    _offset = Offset(of(_offset.dx, _view.width, _content.width * zoom), of(_offset.dy, _view.height, _content.height * zoom));
  }

  void pan(Offset by) {
    _offset += by;
    _clamp();
    notifyListeners();
  }

  /// Zooms by [steps] and keeps the content below [at] where it is.
  void zoomAt(Offset at, int steps) {
    var i = levels.indexWhere((l) => l >= zoom - 1e-6);
    if (i < 0) i = levels.length - 1;
    zoomTo(levels[(i + steps).clamp(0, levels.length - 1)], at);
  }

  void zoomTo(double level, [Offset? at]) {
    final fixed = at ?? _view.center(Offset.zero);
    final content = toContent(fixed);
    _zoom = level;
    _offset = fixed - content * _zoom;
    _clamp();
    notifyListeners();
  }

  void zoomIn() => zoomAt(_view.center(Offset.zero), 1);
  void zoomOut() => zoomAt(_view.center(Offset.zero), -1);

  /// All of the content.
  void fit() {
    _zoom = _fitting(_content);
    _offset = (_view - _content * _zoom as Offset) / 2;
    _clamp();
    notifyListeners();
  }

  /// Brings a part of the content into sight if it is not.
  void reveal(Rect part) {
    if (_view.isEmpty) {
      _zoom = zoom;
      // Not laid out yet: the first layout keeps this place.
      _offset = const Offset(300, 240) - part.center * zoom;
      return;
    }
    if (shown.contains(part.topLeft) && shown.contains(part.bottomRight)) return;
    _offset = _view.center(Offset.zero) - part.center * zoom;
    _fill();
    _clamp();
    notifyListeners();
  }
}

/// Something drawn on a canvas in the coordinates of its content.
class CanvasLayer {
  /// The layer is drawn anew when this is another one; null draws it anew every time.
  final Object? stamp;

  /// [shown] is the part of the content that can be seen.
  final void Function(Canvas canvas, Rect shown, double zoom) paint;

  /// Draws the layer anew without building the view.
  final Listenable? repaint;
  const CanvasLayer(this.paint, {this.stamp, this.repaint});
}

/// A surface that zooms with the wheel and moves with the middle or right button, or with Space held. The left
/// button works on the content.
class CanvasView extends StatefulWidget {
  final ViewPort port;
  final Size content;
  final List<CanvasLayer> layers;
  final void Function(Offset at, PointerDownEvent e)? onDown;
  final void Function(Offset at, PointerMoveEvent e)? onDrag;

  /// [cancelled]: the drag ended without a release.
  final void Function(bool cancelled)? onUp;

  /// Null when the pointer has left.
  final ValueChanged<Offset?>? onHover;
  final VoidCallback? onDoubleTap;

  /// A click with the right button; [global] is the place in the window.
  final void Function(Offset at, Offset global)? onMenu;
  final MouseCursor cursor;
  final Color colour;

  const CanvasView({
    super.key,
    required this.port,
    required this.content,
    required this.layers,
    this.onDown,
    this.onDrag,
    this.onUp,
    this.onHover,
    this.onDoubleTap,
    this.onMenu,
    this.cursor = SystemMouseCursors.basic,
    this.colour = const Color(0xFF0E0E0E),
  });

  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> {
  /// The pointer that works on the content.
  int? _working;
  bool _panning = false;
  Offset _moved = Offset.zero;

  /// The second press of a double click; it counts when the pointer has not moved until it is released.
  bool _twice = false;
  Duration _lastDown = Duration.zero;
  Offset _lastPlace = Offset.zero;
  double _wheel = 0;

  bool get _space => HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.space);

  void _down(PointerDownEvent e) {
    _moved = Offset.zero;
    if (e.buttons != kPrimaryButton || _space) {
      setState(() => _panning = true);
      return;
    }
    _working = e.pointer;
    final twice = e.timeStamp - _lastDown < kDoubleTapTimeout && (e.localPosition - _lastPlace).distance < 6;
    _lastDown = twice ? Duration.zero : e.timeStamp;
    _lastPlace = e.localPosition;
    _twice = twice;
    widget.onDown?.call(widget.port.toContent(e.localPosition), e);
  }

  void _move(PointerMoveEvent e) {
    widget.onHover?.call(widget.port.toContent(e.localPosition));
    _moved += e.delta;
    if (_panning) {
      widget.port.pan(e.delta);
    } else if (e.pointer == _working) {
      widget.onDrag?.call(widget.port.toContent(e.localPosition), e);
    }
  }

  void _up(PointerEvent e, {bool cancelled = false}) {
    if (_panning) {
      setState(() => _panning = false);
      if (!cancelled && _moved.distance < 4 && e.kind == PointerDeviceKind.mouse && !_space && _button == kSecondaryButton) {
        widget.onMenu?.call(widget.port.toContent(e.localPosition), e.position);
      }
    } else if (e.pointer == _working) {
      _working = null;
      widget.onUp?.call(cancelled);
      if (_twice && !cancelled && _moved.distance < 4) widget.onDoubleTap?.call();
    }
  }

  int _button = 0;

  void _signal(PointerSignalEvent e) {
    if (e is PointerScaleEvent) return widget.port.zoomAt(e.localPosition, e.scale > 1 ? 1 : -1);
    if (e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final keys = HardwareKeyboard.instance;
      if (keys.isShiftPressed) return widget.port.pan(Offset(-e.scrollDelta.dy - e.scrollDelta.dx, 0));
      if (e.kind == PointerDeviceKind.trackpad && !keys.isControlPressed) return widget.port.pan(-e.scrollDelta);
      // A fine wheel sends many small steps.
      _wheel += e.scrollDelta.dy;
      final steps = e.scrollDelta.dy.abs() >= 50 ? e.scrollDelta.dy.sign.toInt() : (_wheel / 50).truncate();
      if (steps == 0) return;
      _wheel = 0;
      widget.port.zoomAt(e.localPosition, -steps);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, room) {
          widget.port._layout(room.biggest, widget.content);
          return MouseRegion(
            cursor: _panning ? SystemMouseCursors.grabbing : widget.cursor,
            onExit: (_) => widget.onHover?.call(null),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                _button = e.buttons;
                _down(e);
              },
              onPointerMove: _move,
              onPointerHover: (e) => widget.onHover?.call(widget.port.toContent(e.localPosition)),
              onPointerUp: _up,
              onPointerCancel: (e) => _up(e, cancelled: true),
              onPointerSignal: _signal,
              onPointerPanZoomUpdate: (e) => e.scale == 1 ? widget.port.pan(e.localPanDelta) : null,
              child: ClipRect(
                child: ColoredBox(
                  color: widget.colour,
                  child: Stack(fit: StackFit.expand, children: [
                    for (final layer in widget.layers) RepaintBoundary(child: CustomPaint(painter: _LayerPainter(widget.port, layer))),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

class _LayerPainter extends CustomPainter {
  final ViewPort port;
  final CanvasLayer layer;
  _LayerPainter(this.port, this.layer) : super(repaint: layer.repaint == null ? port : Listenable.merge([port, layer.repaint]));

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(port.offset.dx, port.offset.dy)
      ..scale(port.zoom);
    layer.paint(canvas, port.shown, port.zoom);
  }

  @override
  bool shouldRepaint(_LayerPainter old) => old.port != port || layer.stamp == null || old.layer.stamp != layer.stamp;
}

/// The zoom of a canvas, for its toolbar: smaller, the level, larger, all of it.
class ZoomBar extends StatelessWidget {
  final ViewPort port;
  const ZoomBar(this.port, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: port,
        builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(tooltip: 'Zoom out (-)', iconSize: 16, onPressed: port.zoomOut, icon: const Icon(Icons.remove)),
          InkWell(
            onTap: () => port.zoomTo(1),
            child: Tooltip(
              message: 'Actual size (1)',
              child: SizedBox(width: 44, child: Text('${(port.zoom * 100).round()}%', style: Type.small, textAlign: TextAlign.center)),
            ),
          ),
          IconButton(tooltip: 'Zoom in (+)', iconSize: 16, onPressed: port.zoomIn, icon: const Icon(Icons.add)),
          IconButton(tooltip: 'Show all (0)', iconSize: 16, onPressed: port.fit, icon: const Icon(Icons.fit_screen_outlined)),
        ]),
      );
}
