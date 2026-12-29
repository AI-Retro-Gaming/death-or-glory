import 'package:flutter/material.dart';
import '../dialogue/dialogue_fields.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import 'cell_fields.dart';

/// What the player reads before and after a mission. The window of the game stands beside the texts all the time.
class StoryView extends StatefulWidget {
  final MissionState state;
  const StoryView(this.state, {super.key});

  @override
  State<StoryView> createState() => _StoryViewState();
}

class _StoryViewState extends State<StoryView> {
  /// The page of the story that is shown, null for the briefing.
  int? _page;

  /// The preview shows the page and language that is typed, until another one is chosen above it.
  void _look(int? page, bool english) {
    final w = context.workspace;
    if (_page != page) setState(() => _page = page);
    if (w.english != english) w.update(() => w.english = english);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.state.rec;
    if (m.has('second_map_of')) {
      return Nothing('The texts belong to the mission this map is part of.',
          action: AddButton('Open ${context.project.missionLabel(context.project.armyMission!)}',
              icon: Icons.open_in_new, onPressed: () => context.workspace.open(DocRef.mission(intOf(m['second_map_of'])))));
    }
    final briefing = m.child('briefing');
    final story = m.child('story');
    final (german, english) = (story.list('pages'), story.list('pages_en'));
    final count = german.length > english.length ? german.length : english.length;
    final page = _page == null || _page! >= count ? null : _page;
    void brief(bool english) => _look(null, english);
    final form = PageBody(width: 720, labelWidth: 110, children: [
      Section('Briefing', help: 'The number the player sees is the place in the campaign.', children: [
        // The lines of an original chapter card stand for the old title.
        TextPair(m, 'title', 'Title', room: TextRoom.title, drops: 'card', onFocus: brief),
        TextPair(briefing, 'taunt', 'Taunt', lines: 2, room: TextRoom.taunt, help: 'Of the enemy, beside his portrait', onFocus: brief),
        TextPair(briefing, 'goal', 'Goal', lines: 2, room: TextRoom.goal, onFocus: brief),
        TextPair(briefing, 'defeat', 'Defeat', lines: 2, room: TextRoom.goal, help: 'Empty: "Tod von" and the names of those who must survive', onFocus: brief),
        PortraitBox(briefing, none: 'The first enemy'),
        ScreenBox(briefing, 'picture', none: 'Parchment, as in the original'),
      ]),
      Section('Dialogues at the start', children: [DialogueList(m, 'start_dialogues', 'Dialogues')]),
      Section('Story after the victory',
          action: AddButton('Page', onPressed: () {
            story.add('pages', '', name: 'Add page');
            setState(() => _page = count);
          }),
          children: [
            ScreenBox(story, 'picture', none: 'Skeleton, as in the original'),
            if (count == 0) const Note('No story: the next mission follows at once.'),
            for (var i = 0; i < count; i++)
              BothLanguages(
                'Page ${i + 1}',
                onFocus: (en) => _look(i, en),
                german: _text(context, story, 'pages', german, i, 'DE'),
                english: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _text(context, story, 'pages_en', english, i, 'EN'),
                  AddButton('Delete page ${i + 1}', icon: Icons.close, onPressed: () => _drop(story, i)),
                ]),
              ),
          ]),
    ]);
    final preview = SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Segments(options: [(null, 'Briefing'), for (var i = 0; i < count; i++) (i, 'Page ${i + 1}')], value: page, onChanged: (v) => setState(() => _page = v as int?)),
        ),
        WindowPreview((en, scale) => page == null
            ? _briefing(context.project, m, briefing, en, scale)
            : GameWindow.story(
                text: en && page < english.length && '${english[page]}'.isNotEmpty ? '${english[page]}' : (page < german.length ? '${german[page]}' : ''),
                background: '${story['picture'] ?? 'skelett'}',
                english: en,
                scale: scale), sizes: true),
      ]),
    );
    return ListenableBuilder(
      listenable: context.workspace,
      builder: (context, _) => LayoutBuilder(
        builder: (context, room) => room.maxWidth < 640
            ? Column(children: [Align(alignment: Alignment.topLeft, heightFactor: 1, child: SizedBox(width: 320, child: preview)), const Divider(), Expanded(child: form)])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: form), const VerticalDivider(), SizedBox(width: _roomOf(context.workspace, room.maxWidth), child: preview)]),
      ),
    );
  }

  /// The preview has what a window at twice its size takes when enough is left for the form or the user wants it so,
  /// otherwise two fifths of the view.
  static double _roomOf(Workspace w, double all) {
    const twice = WindowPreview.wide + 28;
    final form = all - twice;
    return w.previewSize == 2 && form >= 420 || w.previewSize == null && form >= 640 ? twice : (all * 0.42).clamp(300, twice);
  }

  Widget _text(BuildContext context, Rec story, String key, List<dynamic> list, int i, String tag) {
    final text = i < list.length ? '${list[i]}' : '';
    return BoundText(
      id: 'story/${widget.state.level}/$key/$i',
      label: 'Page',
      tag: tag,
      value: text,
      lines: 6,
      hint: key == 'pages_en' ? 'As in German' : null,
      problem: textProblem(context, text, room: TextRoom.story),
      onChanged: (v) => story.change((s) {
        final list = s.putIfAbsent(key, () => <dynamic>[]) as List;
        while (list.length <= i) {
          list.add('');
        }
        list[i] = v;
      }, merge: 'story/$key/$i', name: 'Edit story'),
    );
  }

  void _drop(Rec story, int i) => story.change((s) {
        for (final key in ['pages', 'pages_en']) {
          if (s[key] is List && i < (s[key] as List).length) (s[key] as List).removeAt(i);
          if (listOf(s[key]).isEmpty) s.remove(key);
        }
      }, rebuild: true, name: 'Delete page');

  static GameWindow _briefing(StudioProject p, Rec m, Rec briefing, bool english, double scale) {
    String text(String key) => WindowLayout.briefingText(p, m.json, key, english: english);
    final background = '${briefing['picture'] ?? 'rab'}';
    return GameWindow(
      background: background,
      portrait: '${briefing['portrait'] ?? mapOf(listOf(m['army']).nonNulls.firstOrNull)['portrait'] ?? 'ghorl'}',
      english: english,
      scale: scale,
      layout: (font) => WindowLayout.briefing(font, background, taunt: text('taunt'), goal: text('goal'), defeat: text('defeat'), english: english),
    );
  }
}
