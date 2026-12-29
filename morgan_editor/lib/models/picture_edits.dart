import 'dart:convert';
import '../graphics/palette.dart';
import '../graphics/picture_head.dart';
import '../graphics/picture_doc.dart';
import '../graphics/png.dart';
import '../graphics/raster.dart';
import 'picture_id.dart';
import 'spot.dart';
import 'studio_project.dart';

/// One of the two looks of the game a picture can be drawn for.
enum Look {
  pixel('Pixel', 1),
  modern('Modern', kModernScale);

  final String label;
  final int scale;
  const Look(this.label, this.scale);
}

/// Something of the campaign that shows a picture, and where it is.
typedef Use = ({String text, Spot spot});

/// The pictures a campaign brings ("pictures" in its file).
extension PictureEdits on StudioProject {
  Json get pictures => mapOf(doc['pictures']);
  Json picture(PictureId id) => mapOf(pictures['$id']);
  bool hasPicture(PictureId id) => pictures.containsKey('$id');

  /// All numbers of a kind that have a picture: the original ones, then those the campaign adds.
  List<int> pictureNumbers(PictureKind kind, [String group = '']) {
    final count = switch (kind) {
      PictureKind.tile => kTilesPerSet,
      PictureKind.figure || PictureKind.fallen => kFigureCounts[group] ?? 0,
      PictureKind.item => kItemIcons,
      PictureKind.spell => kSpellAnimations,
      PictureKind.battle => kBattlePictures,
      PictureKind.ground => kGroundPictures,
      _ => 0,
    };
    final first = kind == PictureKind.item ? 1 : 0;
    return {for (var i = first; i < count + first; i++) i, for (final id in _own(kind, group)) id.number}.toList()..sort();
  }

  /// The names of a kind of pictures that has some: those the campaign adds behind the original ones, a picture for the
  /// English mode behind the one it belongs to.
  List<String> pictureNames(PictureKind kind) {
    final own = {for (final id in _own(kind, '')) id.name};
    final names = {
      if (kind == PictureKind.portrait) ...originals.portraits,
      if (kind == PictureKind.screen) ...{for (final (name, _) in kBackgrounds) '$name', ...kWindowScreens.keys},
      if (kind == PictureKind.window) ...kWindowParts.keys,
      ...own,
    };
    if (!kind.hasLanguages) return names.toList();
    PictureId id(String name) => PictureId.parse('${kind.name}/$name')!;
    bool follows(String name) => id(name).isEnglish && names.contains(id(name).german.name);
    return [
      for (final name in names) if (!follows(name)) ...[name, if (own.contains(id(name).english.name) && !id(name).isEnglish) id(name).english.name],
    ];
  }

  Iterable<PictureId> _own(PictureKind kind, String group) => pictures.keys.map(PictureId.parse).nonNulls.where((id) => id.kind == kind && id.group == group);

  /// The first number of a kind that has no picture yet, null if all are taken.
  int? freeNumber(PictureKind kind, [String group = '']) {
    final taken = pictureNumbers(kind, group).toSet();
    for (var n = 0; n <= (kHighestPicture[kind] ?? -1); n++) {
      if (!taken.contains(n) && n > 0) return n;
    }
    return null;
  }

  /// Changes the record of a picture; one that becomes empty goes.
  void editPicture(PictureId id, void Function(Json picture) change, {String? merge, String name = 'Edit picture'}) {
    edit(() {
      final all = doc.putIfAbsent('pictures', () => <String, dynamic>{}) as Json;
      final now = all.putIfAbsent('$id', () => <String, dynamic>{}) as Json;
      change(now);
      if (!now.containsKey('pixel') && !now.containsKey('modern')) all.remove('$id');
      if (all.isEmpty) doc.remove('pictures');
    }, merge: merge, name: name);
  }

  /// The campaign has a picture for this look, in the size it must have.
  bool hasLook(PictureId id, Look look) {
    final head = pictureHeadOf(picture(id)[look.name]);
    return head != null && head.width == id.width * look.scale && head.height == id.height * look.scale;
  }

  /// Puts a file into the campaign with its bytes as they are; it must have the form and size of the look.
  void putPictureFile(PictureId id, Look look, List<int> file) => editPicture(id, (picture) {
        picture[look.name] = base64Encode(file);
        mapOf(picture['layers']).remove(look.name);
        if (mapOf(picture['layers']).isEmpty) picture.remove('layers');
      }, name: 'Import ${id.label}');

  /// Puts what was drawn into the campaign: the picture as the game shows it, and its layers if it has several.
  void putPicture(PictureId id, Look look, PictureDoc drawn, {String? merge}) => editPicture(id, (picture) {
        picture[look.name] = base64Encode(writePng(drawn.flat()));
        final layers = mapOf(picture['layers']);
        drawn.layers.length > 1 ? layers[look.name] = <dynamic>[for (final l in drawn.layers) _layer(l)] : layers.remove(look.name);
        layers.isEmpty ? picture.remove('layers') : picture['layers'] = layers;
      }, merge: merge, name: 'Draw ${id.label}');

  void putRaster(PictureId id, Look look, Raster r) => putPicture(id, look, PictureDoc(r));

  /// Adds a picture that starts as a copy of [from], whose original pixels are [raster] while the campaign has no own
  /// ones. It takes the first free number, a portrait or screen the [name]. Null when there is no free one.
  PictureId? addPicture(PictureId from, Raster? raster, {String name = ''}) {
    final last = from.kind.isNamed ? name : '${freeNumber(from.kind, from.group) ?? ''}';
    final id = PictureId.parse([from.kind.name, if (from.group.isNotEmpty) from.group, last].join('/'));
    if (id == null || pictureExists(id)) return null;
    final like = from.original == null ? picture(from)['like'] : from.number;
    edit(() {
      _copyLooks(from, id, raster);
      final now = pictures['$id'] as Json;
      if (id.kind == PictureKind.tile) now['terrain'] = terrainIndex({'tile_set': int.parse(id.group)}, from.number);
      if (id.kind == PictureKind.figure && (id.group == 'oa' || id.group == 'ea') && like != null) now['like'] = like;
    }, rebuild: true, name: 'Add ${id.label}');
    return id;
  }

  /// Starts the picture for the English mode of the game as a copy of the one for both languages.
  void addEnglish(PictureId of, Raster? raster) => edit(() => _copyLooks(of, of.english, raster), rebuild: true, name: 'Add ${of.english.label}');

  /// Copies the pictures of both looks with their files as they are; the [raster] stands for pixels the campaign has not.
  void _copyLooks(PictureId from, PictureId to, Raster? raster) {
    final theirs = deepCopy(picture(from)) as Json;
    editPicture(to, (now) {
      for (final key in const ['pixel', 'modern', 'layers']) {
        if (theirs[key] != null) now[key] = theirs[key];
      }
      if (!now.containsKey('pixel') && (raster != null || !now.containsKey('modern'))) now['pixel'] = base64Encode(writePng(raster ?? Raster(to.width, to.height)));
    });
  }

  static Json _layer(Layer l) => {
        'name': l.name,
        'png': base64Encode(writePng(l.raster)),
        if (!l.visible) 'hidden': true,
        if (l.opacity < 255) 'opacity': l.opacity,
        if (l.blend != Blend.normal) 'blend': l.blend.name,
      };

  /// The layers of a picture as they were drawn, or its one picture; null if it has none for this look. A WebP is left to
  /// the platform (live_image.dart).
  List<Layer>? layersOf(PictureId id, Look look) {
    final (w, h) = (id.width * look.scale, id.height * look.scale);
    Raster? read(Object? text) {
      try {
        final r = text is String ? readPng(base64Decode(text)) : null;
        return r != null && r.width == w && r.height == h ? r : null;
      } on FormatException {
        return null;
      }
    }

    final now = picture(id);
    final whole = read(now[look.name]);
    if (whole == null) return null;
    final layers = <Layer>[];
    for (final l in listOf(mapOf(now['layers'])[look.name]).map(mapOf)) {
      final r = read(l['png']);
      if (r == null) return [Layer('Layer 1', whole)];
      layers.add(Layer('${l['name'] ?? 'Layer'}', r,
          visible: l['hidden'] != true,
          opacity: intOf(l['opacity'], 255),
          blend: Blend.values.where((b) => b.name == l['blend']).firstOrNull ?? Blend.normal));
    }
    return layers.isEmpty ? [Layer('Layer 1', whole)] : layers;
  }

  /// Takes the campaign's version away, for one look or for both; the original picture comes back.
  void dropPicture(PictureId id, [Look? look]) => editPicture(id, (picture) {
        for (final l in look == null ? Look.values : [look]) {
          picture.remove(l.name);
          mapOf(picture['layers']).remove(l.name);
        }
        if (mapOf(picture['layers']).isEmpty) picture.remove('layers');
      }, name: 'Reset picture');

  // ------------------------------------------------------------------ uses

  /// Where the campaign shows a picture.
  List<Use> usesOf(PictureId id) {
    final out = <Use>[];
    final n = id.number;
    void add(String text, Spot spot) => out.add((text: text, spot: spot));
    void rows(String table, String title, bool Function(Json r) shows) {
      for (final (i, r) in recordsOf(table, this.table(table)).indexed) {
        if (r is Json && shows(r)) add('${r[title]}', Spot(Area.tables, list: table, index: i));
      }
    }

    void leaders(bool Function(Json l) shows) {
      for (final m in file.missions) {
        for (final (i, l) in listOf(m['army']).indexed) {
          if (l is Json && shows(l)) add('${l['name']}, ${missionLabel(m)}', Spot(Area.army, level: intOf(m['level']), list: 'army', index: i));
        }
        for (final e in mapOf(m['reserve']).entries) {
          if (shows(mapOf(e.value))) add('${e.value['name']}, ${missionLabel(m)}', Spot(Area.army, level: intOf(m['level']), list: 'reserve', key: e.key));
        }
      }
    }

    switch (id.kind) {
      case PictureKind.tile:
        for (final m in file.missions.where((m) => intOf(m['tile_set'], 1) == int.parse(id.group))) {
          final grid = TileGrid.ofMission(m);
          (int, int)? first;
          var count = 0;
          for (var y = 0; y <= grid.height; y++) {
            for (var x = 0; x <= grid.width; x++) {
              final t = grid.tile(x, y);
              if (t != n && !(t >= kTilesPerSet && t % kTilesPerSet == n && !hasPicture(PictureId.tile(int.parse(id.group), t)))) continue;
              first ??= (x, y);
              count++;
            }
          }
          if (first != null) add('${missionLabel(m)}: $count cells', Spot(Area.map, level: intOf(m['level']), cell: first));
        }
      case PictureKind.figure || PictureKind.fallen:
        if (id.group == 'ol') rows('classes', 'title', (r) => intOf(r['portrait_id']) == 100 + n);
        if (id.group == 'oa') rows('recruit_units', 'name', (r) => intOf(r['sprite_id']) == n);
        if (id.group == 'ol' || id.group == 'el') {
          rows('start_armies', 'name', (r) => intOf(r['portrait_id']) == 100 + n && _isHeroRow(r, id.group == 'ol'));
        }
        if (id.group == 'el') leaders((l) => intOf(l['portrait_id'], 100) == 100 + n);
        if (id.group == 'ea') leaders((l) => intOf(l['combat_archetype']) == n);
      case PictureKind.portrait:
        rows('start_armies', 'name', (r) => r['portrait'] == id.name && _isHeroRow(r, null));
        rows('classes', 'title', (r) => r['portrait'] == id.name);
        leaders((l) => l['portrait'] == id.name);
        for (final e in mapOf(doc['dialogues']).entries) {
          if (listOf(e.value['pages']).any((x) => x['portrait'] == id.name)) add('Dialogue ${e.key}', Spot(Area.dialogues, list: 'dialogues', key: e.key));
        }
      case PictureKind.item:
        for (final (i, r) in items.indexed) {
          if (intOf(r['icon'], i) == n) add('${r['name']}', Spot(Area.tables, list: 'items', index: i));
        }
      case PictureKind.spell:
        rows('spells', 'name', (r) => intOf(r['anim_id']) == n);
      case PictureKind.ground:
        rows('tile_table', 'name', (r) => intOf(r['ground']) == n);
      case PictureKind.battle:
        for (final m in file.missions.where((m) => intOf(m['battle_background']) == n)) {
          add(missionLabel(m), Spot(Area.mission, level: intOf(m['level'])));
        }
      case PictureKind.window:
        break;
      case PictureKind.screen:
        for (final e in mapOf(doc['books']).entries) {
          final book = mapOf(e.value);
          if (book['cover'] == id.name) add('Cover of ${book['title']}', Spot(Area.books, key: e.key));
          for (final (i, c) in listOf(book['chapters']).indexed) {
            if (listOf(c['parts']).any((x) => x['picture'] == id.name)) add('${book['title']}, chapter ${i + 1}', Spot(Area.books, key: e.key, index: i));
          }
        }
        if (mapOf(doc['intro'])['background'] == id.name) add('Text before the first mission', const Spot(Area.campaign));
        for (final m in file.missions) {
          if ([mapOf(m['briefing'])['picture'], mapOf(m['story'])['picture']].contains(id.name)) {
            add(missionLabel(m), Spot(Area.mission, level: intOf(m['level'])));
          }
        }
    }
    return out;
  }

  /// A record of start_armies is one of the heroes, of those with figures of their own ([own]) or the others.
  bool _isHeroRow(Json r, bool? own) {
    final i = kHeroKeys.indexWhere((k) => identical(hero(k), r));
    return i >= 0 && (own == null || own == hasHeroFigure(kHeroKeys[i]));
  }

  /// The campaign or the original has this picture.
  bool pictureExists(PictureId id) =>
      hasPicture(id) ||
      switch (id.kind) {
        PictureKind.portrait => originals.portraits.contains(id.name),
        PictureKind.screen => kWindowScreens.containsKey(id.name) || kBackgrounds.any((b) => b.$1 == id.name),
        _ => id.original != null,
      };

  /// The colours of the campaign's pictures of a kind, for a common palette.
  Palette ownPalette(PictureKind kind) {
    final colours = <Rgba>{};
    for (final id in pictures.keys.map(PictureId.parse).nonNulls.where((id) => id.kind == kind)) {
      for (final l in layersOf(id, Look.pixel) ?? const <Layer>[]) {
        colours.addAll(l.raster.colours().keys);
      }
      if (colours.length > Palette.most) break;
    }
    return Palette(colours.take(Palette.most).toList()).sorted();
  }
}
