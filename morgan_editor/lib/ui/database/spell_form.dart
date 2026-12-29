import 'package:flutter/material.dart';
import '../fields.dart';
import '../pictures.dart';
import '../theme.dart';

/// Values of a spell: effect, target, and for ST 1 to 3 its cost and area.
class SpellForm extends StatelessWidget {
  final Rec rec;
  const SpellForm(this.rec, {super.key});

  @override
  Widget build(BuildContext context) {
    final effect = intOf(rec['effect_type'], 1);
    final frames = listOf(rec['frames']).map(intOf).toList();
    return Column(children: [
      Section('Spell', children: [
        NamePair(rec, 'name', 'Name'),
        ChoiceBox(rec, 'effect_type', 'Effect', kEffects, fallback: 1),
        ChoiceBox(rec, 'target_mode', 'Target', kTargetModes, fallback: 1),
        if (kOwnSideEffects.contains(effect)) const Note('Works for the player\'s side only, also when an enemy casts it.'),
        if (effect == 5) const Note('The shield is only shown: it changes nothing in a fight.'),
      ]),
      for (var st = 0; st < 3; st++) _Strength(rec, st),
      Section('Picture and sound', children: [
        SpellAnimation(animation: intOf(rec['anim_id']), frames: frames, fast: effect == 7),
        PictureBox(
            label: 'Animation',
            value: intOf(rec['anim_id']),
            cell: 80,
            choices: () => context.spellChoices,
            onChanged: (v) => rec.set('anim_id', v)),
        BoundText(
          id: '${rec.path}/frames',
          label: 'Order of its pictures',
          value: frames.join(' '),
          help: 'Numbers 0 to 6 with spaces',
          onChanged: (v) {
            final order = v.trim().split(RegExp(r'[\s,]+')).map(int.tryParse).toList();
            if (order.every((f) => f != null && f >= 0 && f < 7)) rec.set('frames', <dynamic>[...order], typing: true);
          },
        ),
        SwitchBox(rec, 'anim_only_valid_targets', 'Only on figures it works on', help: 'Off: on the whole area', keep: true),
        SwitchBox(rec, 'shakes_screen', 'Shakes the screen', keep: true),
        SoundBox(rec, 'sound', 'Sound'),
      ]),
    ]);
  }
}

/// Cost and area of a spell at one strength.
class _Strength extends StatelessWidget {
  final Rec rec;
  final int st;
  const _Strength(this.rec, this.st);

  static const int _maxRadius = 6;

  void _setCost(int cost) => rec.change((r) => r['mp_cost'] = <dynamic>[
        for (var i = 0; i < 3; i++) i == st ? cost : intOf(listOf(r['mp_cost']).elementAtOrNull(i)),
      ], merge: '${rec.path}/cost$st');

  void _setLevel(Json? level, {bool rebuild = false, String? merge}) => rec.change((r) => r['levels'] = <dynamic>[
        for (var i = 0; i < 3; i++) i == st ? level : listOf(r['levels']).elementAtOrNull(i),
      ], rebuild: rebuild, merge: merge);

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    final level = listOf(rec['levels']).elementAtOrNull(st) as Json?;
    if (level == null) {
      return Section('ST ${st + 1}', children: [
        const Note('This spell does not exist at this strength.'),
        AddButton('Add it', onPressed: () => _setLevel(<String, dynamic>{'radius': 1, 'ring_values': <dynamic>[1]}, rebuild: true)),
      ]);
    }
    final radius = intOf(level['radius'], 1);
    final values = listOf(level['ring_values']).map(intOf).toList();
    final rounds = intOf(rec['effect_type']) == 2;
    final areas = mapOf(mapOf(p.table('spells'))['aoe_tables']);
    return Section('ST ${st + 1}',
        action: st == 0 ? null : AddButton('Remove', icon: Icons.close, onPressed: () => _setLevel(null, rebuild: true)),
        children: [
          NumberBox.of(id: '${rec.path}/cost$st', label: 'MP', value: intOf(listOf(rec['mp_cost']).elementAtOrNull(st)), max: 99, onChanged: (v) => _setCost(v!)),
          ChoiceBox.of(
              label: 'Area',
              value: radius,
              options: [for (var r = 1; r <= _maxRadius; r++) (r, r == 1 ? 'One cell' : 'Radius ${r - 1}')],
              onChanged: (v) => _setLevel(<String, dynamic>{
                    'radius': v,
                    // Every ring of the area has a value.
                    'ring_values': <dynamic>[for (var i = 0; i < _maxRadius || i < values.length; i++) if (i < (v! as int) || i < values.length) i < values.length ? values[i] : 0],
                  }, rebuild: true)),
          for (var ring = 0; ring < radius && ring < values.length; ring++)
            NumberBox.of(
              id: '${rec.path}/ring$st/$ring',
              label: ring == 0 ? (rounds ? 'Rounds, middle' : 'Middle') : 'Ring $ring',
              value: values[ring],
              max: 99,
              onChanged: (v) => _setLevel(<String, dynamic>{...level, 'ring_values': <dynamic>[...values]..[ring] = v}, merge: '${rec.path}/ring$st/$ring'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: CustomPaint(size: const Size.square(11 * 16), painter: _AreaPainter(areaOf(areas, radius, values))),
          ),
        ]);
  }
}

/// Cells of a spell's area around its middle and what it does there (DogRules.spell_area).
Map<(int, int), int> areaOf(Json tables, int radius, List<int> values) {
  final offsets = listOf(tables['tile_offsets']).map(intOf).toList();
  final rings = listOf(tables['ring_distances']).map(intOf).toList();
  final counts = listOf(tables['half_plane_counts']).map(intOf).toList();
  if (radius < 1 || radius > counts.length) return const {};
  final out = <(int, int), int>{};
  for (var i = 0; i < (counts[radius - 1] > 0 ? counts[radius - 1] : 1); i++) {
    final dy = (offsets[i] + 32) ~/ kMapStride;
    final dx = offsets[i] - dy * kMapStride;
    final value = rings[i] < values.length ? values[rings[i]] : 0;
    out[(dx, dy)] = value;
    out[(-dx, -dy)] = value;
  }
  return out;
}

class _AreaPainter extends CustomPainter {
  final Map<(int, int), int> area;
  const _AreaPainter(this.area);

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 11;
    for (var y = -5; y <= 5; y++) {
      for (var x = -5; x <= 5; x++) {
        final r = Rect.fromLTWH((x + 5) * cell, (y + 5) * cell, cell, cell).deflate(0.5);
        final value = area[(x, y)];
        canvas.drawRect(r, Paint()..color = value == null ? Tone.field : Tone.skyBox);
        if (value == null) continue;
        final t = TextPainter(text: TextSpan(text: '$value', style: const TextStyle(fontSize: 9, color: Tone.ink)), textDirection: TextDirection.ltr)..layout();
        t.paint(canvas, r.center - Offset(t.width / 2, t.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(_AreaPainter old) => true;
}
