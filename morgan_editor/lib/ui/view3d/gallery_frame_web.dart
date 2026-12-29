import 'dart:async';
import 'dart:js_interop';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;
import '../../models/studio_project.dart';

Widget frame({required String address, Json? land, ValueChanged<String>? onAddress}) => _Frame(address: address, land: land, onAddress: onAddress);

class _Frame extends StatefulWidget {
  final String address;
  final Json? land;
  final ValueChanged<String>? onAddress;
  const _Frame({required this.address, this.land, this.onAddress});

  @override
  State<_Frame> createState() => _FrameState();
}

class _FrameState extends State<_Frame> {
  static const String _page = '../3d/gallery.html?lang=en';

  web.HTMLIFrameElement? _frame;
  late final StreamSubscription<web.MessageEvent> _messages;

  /// The gallery is there and listens.
  bool _ready = false;

  /// What the gallery shows.
  late String _address = widget.address;
  Object? _land;

  @override
  void initState() {
    super.initState();
    _messages = const web.EventStreamProvider<web.MessageEvent>('message').forTarget(web.window).listen(_hear);
  }

  @override
  void didUpdateWidget(_Frame old) {
    super.didUpdateWidget(old);
    if (widget.address != _address) _frame?.src = '$_page#${_address = widget.address}';
    _tellLand();
  }

  @override
  void dispose() {
    _messages.cancel();
    super.dispose();
  }

  void _hear(web.MessageEvent e) {
    if (e.origin != web.window.location.origin || e.source != _frame?.contentWindow) return;
    final said = e.data.dartify();
    if (said is! Map || said['type'] != 'gallery') return;
    _ready = true;
    _tellLand();
    if (said['address'] case final String address when address != _address) widget.onAddress?.call(_address = address);
  }

  void _tellLand() {
    final land = widget.land;
    if (!_ready || land == null || land['id'] == _land) return;
    _land = land['id'];
    _frame?.contentWindow?.postMessage({'type': 'land', 'land': land}.jsify(), web.window.location.origin.toJS);
  }

  void _made(Object element) {
    _frame = element as web.HTMLIFrameElement
      ..src = widget.land == null ? '$_page#$_address' : '$_page&only=land'
      ..title = '3D view';
    _frame!.style
      ..border = 'none'
      ..width = '100%'
      ..height = '100%';
    _listenToPointer(false);
  }

  /// The pointer belongs to the gallery only while nothing of the window, a menu or a dialog, lies over it.
  void _listenToPointer(bool on) => _frame?.style.pointerEvents = on ? 'auto' : 'none';

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => _listenToPointer(true),
        onExit: (_) => _listenToPointer(false),
        child: HtmlElementView.fromTagName(tagName: 'iframe', onElementCreated: _made),
      );
}
