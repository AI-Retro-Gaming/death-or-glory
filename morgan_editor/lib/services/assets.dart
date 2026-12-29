import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../graphics/png.dart';
import '../graphics/raster.dart';
import '../models/bitmap_font.dart';
import '../models/picture_id.dart';
import '../models/studio_project.dart';
import 'studio_storage.dart';

export '../models/picture_id.dart';

/// A picture a campaign brings: its text in the file, and what became of it. Modern pictures are large: they are decoded
/// once they are to be [seen].
typedef _Own = ({String source, ui.Image? image, bool seen});

/// The pictures of the game, loaded once when the project is opened, and those of the open campaign, which take the
/// place of them. Painters and pickers get them at once.
class GameAssets extends ChangeNotifier {
  final Map<String, ui.Image> _images = {};
  final Map<String, Uint8List> _files = {};
  final Map<String, Raster?> _rasters = {};
  final Map<String, _Own> _own = {};
  StudioProject? _project;
  BitmapFont font = const BitmapFont({});

  /// Shows the modern pictures where the campaign has them.
  bool get modern => _modern;
  bool _modern = false;
  set modern(bool v) {
    _modern = v;
    stamp++;
    notifyListeners();
  }

  /// Differs whenever a picture has changed.
  int stamp = 0;

  /// The picture assets/[path], null if it is not there.
  ui.Image? image(String path) => _images[path];

  Future<void> load(StudioProject project) async {
    _images.clear();
    _files.clear();
    _rasters.clear();
    final paths = [
      for (var i = 1; i <= kTileSets; i++) 'tiles/mappic$i.png',
      for (final p in project.originals.portraits) 'dos/portraits/$p.png',
      for (final name in {for (final (name, _) in kBackgrounds) '$name', ...kWindowScreens.keys}) 'dos/screens/$name.png',
      for (var i = 0; i < kBattlePictures; i++) 'dos/battle/fgthg$i.png',
      for (var i = 0; i < kGroundPictures; i++) 'dos/battle/fgt$i.png',
      for (final s in kFigureCounts.keys) ...['dos/sprites/${s}_sprites.png', 'dos/sprites/${s}_fallen.png'],
      'dos/ui/items_icons.png',
      'dos/ui/spells.png',
      for (final name in kWindowParts.keys) windowFile(name),
      for (final ink in const ['blue', 'red', 'ink']) 'dos/font/gothic1_$ink.png',
    ];
    await Future.wait(paths.map((path) async {
      final bytes = await StudioStorage.asset(project, path);
      if (bytes == null) return;
      final file = _files[path] = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      _images[path] = await _decode(file);
    }));
    final glyphs = await StudioStorage.asset(project, 'dos/font/gothic1.json');
    if (glyphs != null) font = BitmapFont(mapOf(mapOf(jsonDecode(utf8.decode(glyphs)))['glyphs']));
    follow(project);
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  }

  // ----------------------------------------------- pictures of the campaign

  /// Keeps up with the pictures of the open campaign.
  void follow(StudioProject project) {
    _project?.removeListener(_look);
    _project = project..addListener(_look);
    _look();
  }

  @override
  void dispose() {
    _project?.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final pictures = mapOf(_project!.doc['pictures']);
    var gone = false;
    _own.removeWhere((key, _) {
      final (id, slot) = _slotOf(key);
      final left = mapOf(pictures[id])[slot] is! String;
      gone |= left;
      return left;
    });
    if (gone) _changed();
    for (final MapEntry(key: id, value: picture) in pictures.entries) {
      for (final slot in const ['pixel', 'modern']) {
        final source = mapOf(picture)[slot];
        if (source is! String || identical(_own['$id@$slot']?.source, source)) continue;
        final last = _own['$id@$slot'];
        // Until it is decoded the last one is shown.
        _own['$id@$slot'] = (source: source, image: last?.image, seen: last?.seen ?? slot == 'pixel');
        if (_own['$id@$slot']!.seen) _take(id, slot, source);
      }
    }
  }

  static (String, String) _slotOf(String key) => (key.substring(0, key.indexOf('@')), key.substring(key.indexOf('@') + 1));

  Future<void> _take(String id, String slot, String source) async {
    ui.Image? image;
    try {
      image = await _decode(base64Decode(source));
    } on Object {
      // Damaged: the check names it.
    }
    if (!identical(_own['$id@$slot']?.source, source)) return;
    _own['$id@$slot'] = (source: source, image: image, seen: true);
    _changed();
  }

  /// The modern picture, null when there is none or until it is decoded.
  ui.Image? _modernOf(PictureId id) {
    final own = _own['$id@modern'];
    if (own == null || own.seen) return own?.image;
    _own['$id@modern'] = (source: own.source, image: null, seen: true);
    _take('$id', 'modern', own.source);
    return null;
  }

  void _changed() {
    stamp++;
    notifyListeners();
  }

  // ------------------------------------------------------------------ cuts

  /// One frame of a picture: that of the campaign, or the original one.
  Cut cut(PictureId id, [int frame = 0]) {
    final (w, h) = (id.frameWidth.toDouble(), id.height.toDouble());
    const s = kModernScale;
    Cut fine(ui.Image image) => Cut(image, ui.Rect.fromLTWH(frame * w * s, 0, w * s, h * s), ui.Size(w, h));
    if (_modern) {
      if (_modernOf(id) case final better?) return fine(better);
    }
    final own = _own['$id@pixel']?.image;
    if (own != null) return Cut(own, ui.Rect.fromLTWH(frame * w, 0, w, h));
    if (id.original == null && !_own.containsKey('$id@pixel')) {
      if (_modernOf(id) case final only?) return fine(only);
    }
    if (id.isEnglish && !_own.containsKey('$id@modern')) return cut(id.german, frame);
    // Numbers beyond the original tiles look like the ones a hundred below.
    if (id.kind == PictureKind.tile && id.number >= kTilesPerSet) return cut(PictureId.tile(int.parse(id.group), id.number % kTilesPerSet));
    final at = id.original;
    if (at == null) return Cut(null, ui.Rect.fromLTWH(0, 0, w, h));
    return Cut(_images[at.$1], ui.Rect.fromLTWH(at.$2.left + frame * w, at.$2.top.toDouble(), w, h));
  }

  Cut tilePicture(int set, int number) => cut(PictureId.tile(set, number));

  /// A figure: sheet "ol" hero, "el" other leader, "oa" unit of a hero, "ea" other unit; frames 0 and 1 walk.
  Cut figure(String sheet, int row, [int frame = 0]) => cut(PictureId.figure(sheet, math.max(0, row)), frame);
  Cut itemIcon(int number) => cut(PictureId.item(number));
  Cut spellFrame(int animation, int frame) => cut(PictureId.spell(animation), frame);
  Cut portrait(String name) => cut(PictureId.portrait(name));
  Cut screen(String name, {bool english = false}) => cut(english ? PictureId.screen(name).english : PictureId.screen(name));
  Cut battle(int number) => cut(PictureId.battle(number));
  Cut ground(int number) => cut(PictureId.ground(number));
  Cut get chest => cut(PictureId.window('schatz'));

  // --------------------------------------------------------------- rasters

  /// The pixels of an original picture, null for a new one.
  Raster? original(PictureId id) {
    final at = id.original;
    final file = at == null ? null : _files[at.$1];
    if (file == null) return null;
    final sheet = _rasters.putIfAbsent(at!.$1, () => readPng(file));
    return sheet?.crop(PixelRect(at.$2.left, at.$2.top, at.$2.width, at.$2.height));
  }

  /// All colours of the file an original picture is in.
  Raster? sheetOf(PictureId id) {
    final path = id.original?.$1;
    final file = _files[path];
    return file == null ? null : _rasters.putIfAbsent(path!, () => readPng(file));
  }
}

/// A part of a picture, drawn at the [size] it has in the pixels of the original.
class Cut {
  final ui.Image? image;
  final ui.Rect rect;
  final ui.Size size;
  Cut(this.image, this.rect, [ui.Size? size]) : size = size ?? rect.size;

  Cut.whole(ui.Image? image) : this(image, image == null ? ui.Rect.zero : ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()));

  bool get exists => image != null && rect.right <= image!.width && rect.bottom <= image!.height && !rect.isEmpty;
}
