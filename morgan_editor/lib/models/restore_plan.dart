import 'bitmap_font.dart';
import 'campaign_diff.dart';
import 'checker.dart';
import 'studio_project.dart';

/// What the open campaign becomes when a difference from an earlier version is taken back, worked out on a copy.
class RestorePlan {
  final Json doc;

  /// The differences that would still be there although they should have gone.
  final List<Difference> left;

  /// Those of the document that cannot be taken back here: records of a table others may count on by their numbers.
  final List<Difference> stay;

  /// The errors the campaign would have that it does not have now.
  final List<Finding> broken;
  const RestorePlan._(this.doc, this.left, this.stay, this.broken);

  /// For the difference [d] from [old], or with [document] all of its document.
  factory RestorePlan(StudioProject p, Json old, Difference d, BitmapFont font, {bool document = false}) {
    StudioProject copyOf(Json doc) => StudioProject()..open(p.originals, [CampaignFile(deepCopy(doc) as Json)]);
    final copy = copyOf(p.doc);
    List<Difference> all() => [for (final x in CampaignDiff.of(copy, old)) if (document ? x.document == d.document : x.isSame(d)) x];
    List<Difference> meant() => [for (final x in all()) if (x.restore != null) x];
    var left = meant();
    copy.edit(() {
      if (!document) {
        // Equal records of a list have the same id: the one at the place of this one goes, and there is one less.
        final same = left.length;
        left.where((x) => x.at == d.at).firstOrNull?.restore!();
        left = meant();
        if (left.length < same) left = [];
        return;
      }
      // One after the other: each can move the places of those behind it, and shows some that were hidden by it.
      for (var most = left.length * 2 + 20; most > 0 && left.isNotEmpty; most--) {
        left.first.restore!();
        left = meant();
      }
    });
    final now = <String, int>{};
    for (final f in Checker.run(p, font).where((f) => f.error)) {
      now.update(_place(f), (n) => n + 1, ifAbsent: () => 1);
    }
    return RestorePlan._(copy.doc, left, [if (document) for (final x in all()) if (x.restore == null) x], [
      for (final f in Checker.run(copy, font).where((f) => f.error))
        if (now.update(_place(f), (n) => n - 1, ifAbsent: () => -1) < 0) f,
    ]);
  }

  /// A finding by what stays the same when other things around it move.
  static String _place(Finding f) => '${f.level}/${f.spot.area.name}/${f.spot.list}/${f.spot.key ?? ''}/${f.text}';
}
