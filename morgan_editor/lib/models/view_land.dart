import 'scene.dart';
import 'studio_project.dart';

/// A mission as the gallery of the 3D view takes it (morgan_3d/js/gallery/showground.js): its map, and who stands on it
/// at the start. It is seen from near [chosen].
extension ViewLand on StudioProject {
  Json viewLand(Json m, [Sel? chosen]) => {
        // The gallery prepares a land again only when it has another name.
        'id': '${m['level']}/${file.stamp}',
        'name': missionLabel(m),
        'set': intOf(m['tile_set'], 1),
        'width': intOf(m['width']),
        'height': intOf(m['height']),
        'tiles': grid(intOf(m['level'])).encode(),
        'light': ?m['light'],
        'figures': _figures(m),
        if (chosen != null)
          if (cellOf(m, chosen) case (final x, final y)) 'at': [x, y],
      };

  List<Json> _figures(Json m) {
    final out = <Json>[];
    for (final t in troopsOf(m)) {
      for (final (i, (x, y)) in t.cells.indexed) {
        out.add({
          'id': out.length + 1,
          'look': (i == 0 ? t.lead : t.unit).look,
          'side': switch (t.side) { 0 => 'own', 1 => 'ally', _ => 'enemy' },
          'cell': [x, y],
          'isLeader': i == 0,
        });
      }
    }
    return out;
  }
}

/// What the 3D view calls the figure of a picture: its sheet and row, "ol3".
extension Look on PictureId {
  String get look => '$group$name';
}
