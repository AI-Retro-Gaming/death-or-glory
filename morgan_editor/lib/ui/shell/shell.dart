import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/test_party.dart';
import '../../services/campaign_shelf.dart';
import '../../services/studio_storage.dart';
import '../books/book_files.dart';
import '../campaign/mission_dialogs.dart';
import '../database/database_page.dart';
import '../fields.dart';
import '../rows.dart';
import '../texts/texts_page.dart';
import '../theme.dart';
import 'bottom_panel.dart';
import 'command_palette.dart';
import 'compare_panel.dart';
import 'documents.dart';
import 'file_actions.dart';
import 'left_panel.dart';
import 'splitter.dart';
import 'tabs.dart';

/// The window: menus and the campaign above, the project at the left, the open documents in the middle, properties at
/// the right, problems below. Menus, keyboard and the list of commands all come from [Command]s.
class StudioShell extends StatefulWidget {
  final FileActions files;
  final String api;

  /// Null where there are no settings.
  final void Function(BuildContext context)? onSettings;
  const StudioShell({super.key, required this.files, required this.api, this.onSettings});

  @override
  State<StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<StudioShell> {
  Workspace get w => widget.files.workspace;
  StudioProject get p => w.project;
  FileActions get _files => widget.files;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(StudioShell old) {
    super.didUpdateWidget(old);
    _listen();
  }

  void _listen() {
    w.goTo = w.showSpot;
    p.onOwnVersion = _tellOwnVersion;
  }

  // -------------------------------------------------------------- commands

  void _select(CampaignFile f) {
    w.flush();
    p.select(p.files.indexOf(f));
  }

  /// Goes on in the list of the findings as its panel shows it.
  void _stepProblem(int step) => say(context, w.stepProblem(step)?.text ?? 'No problems');

  void _findTexts(TextFilter filter) {
    w.open(DocRef.texts);
    w.texts.find(filter: filter);
  }

  void _newMission() => newMission(context);

  /// The change that made it is still going on.
  void _tellOwnVersion(CampaignFile made) => scheduleMicrotask(() {
        if (mounted) say(context, 'Your own version, "${made.name}", is open now. The original stays as it is.');
      });

  List<Command> _commands() {
    const ctrl = SingleActivator.new;
    final state = w.stateOf(w.active);
    final own = !p.locked;
    final web = StudioStorage.inBrowser;
    final played = w.playMission;
    return [
      Command('File', 'New campaign', () => _files.create(context), icon: Icons.add),
      Command('File', 'Open campaign file...', () => _files.open(context), icon: Icons.file_open_outlined, key: ctrl(LogicalKeyboardKey.keyO, control: true)),
      Command('File', 'Create editable copy...', () => _files.create(context, from: p.file), icon: Icons.copy),
      Command('File', web ? 'Save in this browser' : 'Save', web || p.dirty ? () => _files.save(context) : null,
          icon: Icons.save_outlined, key: ctrl(LogicalKeyboardKey.keyS, control: true), group: 1),
      Command('File', web ? 'Save to file' : 'Save a copy to pass on...', own ? () => _files.toFile(context) : null,
          icon: Icons.save_alt, key: ctrl(LogicalKeyboardKey.keyS, control: true, shift: true), group: 1),
      if (web) Command('File', 'Save to another file...', own && p.file.savedAs.isNotEmpty ? () => _files.toFile(context, other: true) : null, group: 1),
      Command('File', web ? 'Export separate files (ZIP)...' : 'Export separate files...', own ? () => _files.toParts(context) : null, icon: Icons.folder_zip_outlined, group: 1),
      Command('File', 'Keep this version...', own ? () => keepVersion(context) : null, icon: Icons.bookmark_add_outlined, group: 1),
      Command('File', 'Delete campaign...', own ? () => _files.delete(context) : null, icon: Icons.delete_outline, group: 2),
      if (widget.onSettings != null) Command('File', 'Settings...', () => widget.onSettings!(context), icon: Icons.settings_outlined, group: 3),
      Command('Edit', 'Undo', state.canUndo ? state.undo : null, icon: Icons.undo, key: ctrl(LogicalKeyboardKey.keyZ, control: true)),
      Command('Edit', 'Redo', state.canRedo ? state.redo : null, icon: Icons.redo, key: ctrl(LogicalKeyboardKey.keyY, control: true)),
      Command('', 'Redo', state.canRedo ? state.redo : null, key: ctrl(LogicalKeyboardKey.keyZ, control: true, shift: true)),
      ...state.commands(context),
      Command('Edit', 'Find in all texts...', () => _findTexts(TextFilter.all), icon: Icons.manage_search, key: ctrl(LogicalKeyboardKey.keyF, control: true, shift: true), group: 3),
      Command('Edit', 'Texts without English...', () => _findTexts(TextFilter.german), icon: Icons.translate, group: 3),
      Command('View', 'Go to...', () => searchFor(context, placeHits(w), 'Go to a mission, leader, event, record, dialogue, book or picture'),
          icon: Icons.search, key: ctrl(LogicalKeyboardKey.keyP, control: true)),
      Command('View', 'Back', w.canGoBack ? w.back : null, icon: Icons.arrow_back, key: ctrl(LogicalKeyboardKey.arrowLeft, alt: true)),
      Command('View', 'Forward', w.canGoForward ? w.forward : null, icon: Icons.arrow_forward, key: ctrl(LogicalKeyboardKey.arrowRight, alt: true)),
      Command('View', 'Next tab', w.tabs.length > 1 ? w.nextTab : null, key: ctrl(LogicalKeyboardKey.pageDown, alt: true)),
      Command('View', 'Previous tab', w.tabs.length > 1 ? () => w.nextTab(-1) : null, key: ctrl(LogicalKeyboardKey.pageUp, alt: true)),
      Command('View', 'Close tab', () => w.close(w.active), key: ctrl(LogicalKeyboardKey.keyW, alt: true)),
      Command('View', 'Project', () => w.arrange(() => w.showLeft = !w.showLeft), checked: w.showLeft, key: ctrl(LogicalKeyboardKey.keyB, control: true), group: 1),
      Command('View', 'Properties', () => w.arrange(() => w.showRight = !w.showRight), checked: w.showRight, key: ctrl(LogicalKeyboardKey.keyB, control: true, alt: true), group: 1),
      Command('View', 'Problems', w.showProblems, checked: w.showBottom && w.bottomTab == BottomTab.problems, key: ctrl(LogicalKeyboardKey.keyM, control: true, shift: true), group: 1),
      Command('View', 'History', () => w.showPanel(BottomTab.history), checked: w.showBottom && w.bottomTab == BottomTab.history, group: 1),
      Command('View', 'Compare versions', () => w.showPanel(BottomTab.compare), checked: w.showBottom && w.bottomTab == BottomTab.compare, group: 1),
      Command('View', 'Test events', () => w.showPanel(BottomTab.events), checked: w.showBottom && w.bottomTab == BottomTab.events, group: 1),
      if (!web) Command('View', 'Script log', () => w.showPanel(BottomTab.log), checked: w.showBottom && w.bottomTab == BottomTab.log, group: 1),
      Command('View', 'Modern pictures in previews', () => w.update(() => w.assets.modern = !w.assets.modern), checked: w.assets.modern, group: 2),
      for (final f in p.files) Command('Campaign', f.name, () => _select(f), checked: identical(f, p.file)),
      Command('Campaign', 'Missions and settings', () => w.open(DocRef.campaign), icon: Documents.iconOf(DocRef.campaign), group: 1),
      for (final t in kTables) Command('Campaign', t.label, () => w.open(DocRef.table(t.key)), icon: t.icon, group: 2),
      Command('Campaign', 'Items & loot', () => w.open(DocRef.loot), icon: Documents.iconOf(DocRef.loot), group: 3),
      Command('Campaign', 'Dialogues & texts', () => w.open(DocRef.dialogues), icon: Documents.iconOf(DocRef.dialogues), group: 3),
      Command('Campaign', 'Pictures', () => w.open(DocRef.pictures), icon: Documents.iconOf(DocRef.pictures), group: 3),
      Command('Campaign', 'Sounds & music', () => w.open(DocRef.audio), icon: Documents.iconOf(DocRef.audio), group: 3),
      Command('Campaign', '3D models', () => w.open(DocRef.models), icon: Documents.iconOf(DocRef.models), group: 3),
      for (final key in mapOf(p.doc['books']).keys)
        Command('Campaign', w.titleOf(DocRef.book(key)), () => w.open(DocRef.book(key)), icon: Documents.iconOf(DocRef.book(key)), group: 4),
      Command('Campaign', 'New book...', own ? () => newBook(context) : null, icon: Icons.add, group: 4),
      Command('Campaign', 'Book from a text file...', own ? () => bookFromFile(context) : null, icon: Icons.note_add_outlined, group: 4),
      Command('Campaign', 'Next problem', w.problems.isEmpty ? null : () => _stepProblem(1), icon: Icons.report_outlined, key: ctrl(LogicalKeyboardKey.f4), group: 5),
      Command('Campaign', 'Previous problem', w.problems.isEmpty ? null : () => _stepProblem(-1), key: ctrl(LogicalKeyboardKey.f4, shift: true), group: 5),
      Command('Mission', played == null ? 'Play' : 'Play mission ${p.numberOf(played)}', played == null ? null : () => _files.play(context), icon: Icons.play_arrow, key: ctrl(LogicalKeyboardKey.f5), group: 8),
      Command('Mission', 'Parties for the test play...', played == null ? null : () => _files.play(context, ask: true),
          key: ctrl(LogicalKeyboardKey.f5, shift: true), group: 8),
      Command('Mission', 'New mission...', own ? _newMission : null, icon: Icons.add, group: 9),
      Command('Help', 'All commands...', () => searchFor(context, commandHits(_commands()), 'Find a command'),
          icon: Icons.terminal, key: ctrl(LogicalKeyboardKey.keyP, control: true, shift: true)),
      Command('Help', 'Keyboard', () => _keyboard(context), icon: Icons.keyboard_outlined, key: ctrl(LogicalKeyboardKey.f1)),
    ];
  }

  static final Set<LogicalKeyboardKey> _editing = {
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyC,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.keyX,
    LogicalKeyboardKey.keyB,
  };

  /// While a text field has the keyboard, plain keys and those for its text are its own.
  bool _isForText(KeyEvent e) {
    final field = FocusManager.instance.primaryFocus?.context;
    if (field == null || (field.widget is! EditableText && field.findAncestorWidgetOfExactType<EditableText>() == null)) return false;
    final keys = HardwareKeyboard.instance;
    if (e.logicalKey.keyId >= LogicalKeyboardKey.f1.keyId && e.logicalKey.keyId <= LogicalKeyboardKey.f12.keyId) return false;
    if (keys.isAltPressed && !keys.isControlPressed) return false;
    return !keys.isControlPressed || _editing.contains(e.logicalKey) || e.logicalKey == LogicalKeyboardKey.arrowLeft || e.logicalKey == LogicalKeyboardKey.arrowRight;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (_isForText(e)) {
      if (e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      FocusManager.instance.primaryFocus?.unfocus();
      return KeyEventResult.handled;
    }
    for (final c in _commands()) {
      if (c.key == null || !c.key!.accepts(e, HardwareKeyboard.instance)) continue;
      if (c.run == null) return KeyEventResult.handled;
      c.run!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _keyboard(BuildContext context) {
    final commands = _commands().where((c) => c.key != null && c.menu.isNotEmpty).toList();
    final menus = {for (final c in commands) c.menu};
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keyboard'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Note('Keys of the open document come with those of the window. On maps and pictures the wheel zooms; the middle or right button, or Space, moves the view.'),
              Wrap(spacing: 24, runSpacing: 12, children: [
                for (final menu in menus)
                  SizedBox(
                    width: 230,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(menu, style: Type.strong)),
                      for (final c in commands.where((c) => c.menu == menu))
                        Row(children: [Expanded(child: Text(c.label, style: Type.label)), Text(keyLabel(c.key!), style: Type.small.copyWith(color: Tone.sky))]),
                    ]),
                  ),
              ]),
            ]),
          ),
        ),
        actions: [FilledButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  // ---------------------------------------------------------------- window

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([w, p]),
        builder: (context, _) {
          final state = w.stateOf(w.active);
          return Scaffold(
            body: FocusScope(
              node: w.focus,
              autofocus: true,
              onKeyEvent: _key,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ListenableBuilder(listenable: state, builder: (context, _) => _bar(context, state)),
                const HorizonLine(),
                const _KeepingProblem(),
                if (p.locked) _LockedNotice(onCopy: () => _files.create(context, from: p.file)),
                Expanded(child: ListenableBuilder(listenable: state, builder: (context, _) => _middle(context, w.partsOf(w.active)))),
                _StatusBar(api: widget.api),
              ]),
            ),
          );
        },
      );

  Widget _bar(BuildContext context, DocState state) {
    final commands = _commands();
    final web = StudioStorage.inBrowser;
    final played = w.playMission;
    // In a narrow window the name of the campaign needs the room of what the menus have as well.
    final wide = MediaQuery.sizeOf(context).width >= 1180;
    return Container(
      height: 38,
      color: Tone.bar,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        MenuBar(children: [
          for (final menu in const ['File', 'Edit', 'View', 'Campaign', 'Mission', 'Book', 'Picture', 'Tool', 'Help'])
            if (commands.where((c) => c.menu == menu).toList() case final entries when entries.isNotEmpty) _menu(menu, entries),
        ]),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: MenuButton(_named(p.file),
              icon: p.locked ? Icons.lock_outline : Icons.flag_outlined,
              tip: 'The open campaign${!web && p.file.dirty ? '; * marks changes that are not saved yet' : ''}',
              entries: () => [
                    for (final f in p.files)
                      MenuItemButton(
                        leadingIcon: Icon(f.locked ? Icons.lock_outline : Icons.flag_outlined, size: 16, color: identical(f, p.file) ? Tone.sky : Tone.quiet),
                        onPressed: () => _select(f),
                        child: Text(_named(f)),
                      ),
                    const Divider(),
                    for (final c in commands.where((c) => c.menu == 'File' && c.group == 0))
                      MenuItemButton(leadingIcon: Icon(c.icon, size: 16), onPressed: c.run, child: Text(c.label)),
                  ]),
          ),
        ),
        if (wide) ...[
          IconAction(Icons.undo, 'Undo (Ctrl+Z)', state.canUndo ? state.undo : null),
          IconAction(Icons.redo, 'Redo (Ctrl+Y)', state.canRedo ? state.redo : null),
          const SizedBox(width: 10),
        ],
        Tooltip(
          message: played == null ? 'There is no mission to play' : 'Play "${played['title'] ?? ''}" as it is now (F5), with the party "${w.partiesOf(played).active.name}"',
          child: OutlinedButton.icon(
            onPressed: played == null ? null : () => _files.play(context),
            icon: const Icon(Icons.play_arrow, color: Tone.leafText),
            label: Text(played == null ? 'Play' : 'Play ${p.numberOf(played)}'),
          ),
        ),
        if (played != null) _party(context, played, wide),
        const SizedBox(width: 10),
        if (web)
          Tooltip(
            message: p.file.savedAs.isEmpty ? 'Write the campaign to a file, to back it up or pass it on (Ctrl+Shift+S)' : 'Write the campaign to ${p.file.savedAs} (Ctrl+Shift+S)',
            child: FilledButton(onPressed: !p.locked && p.file.dirty ? () => _files.toFile(context) : null, child: const Text('Save to file')),
          )
        else
          Tooltip(
            message: 'Save all campaigns with changes (Ctrl+S)',
            child: FilledButton(onPressed: p.dirty ? () => _files.save(context) : null, child: const Text('Save')),
          ),
      ]),
    );
  }

  /// The party Play takes, and the list to choose another one.
  Widget _party(BuildContext context, Json played, bool wide) {
    final parties = w.partiesOf(played);
    final active = parties.active;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 190),
      child: MenuButton(
        wide && active.name != TestParties.atStart ? active.name : '',
        tip: 'The party for the test play (Shift+F5 changes it)',
        entries: () => [
          for (final x in parties.all)
            MenuItemButton(
              leadingIcon: Icon(x.name == active.name ? Icons.check : null, size: 16, color: Tone.sky),
              onPressed: () => w.keepParties(w.partiesOf(played)..active = x),
              child: Text(x.name),
            ),
          const Divider(height: 7),
          MenuItemButton(leadingIcon: const Icon(Icons.tune, size: 16), onPressed: () => _files.play(context, ask: true), child: const Text('Change the parties...')),
        ],
      ),
    );
  }

  /// The browser keeps every change by itself: there a mark would say nothing.
  static String _named(CampaignFile f) => '${f.name}${f.dirty && !StudioStorage.inBrowser ? ' *' : ''}';

  Widget _menu(String name, List<Command> commands) {
    final entries = [for (final (i, c) in commands.indexed) (i, c)]..sort((a, b) => a.$2.group == b.$2.group ? a.$1 - b.$1 : a.$2.group - b.$2.group);
    return SubmenuButton(
      menuChildren: [
        for (final (k, (_, c)) in entries.indexed) ...[
          if (k > 0 && entries[k - 1].$2.group != c.group) const Divider(height: 7),
          MenuItemButton(
            leadingIcon: c.checked != null
                ? Icon(c.checked! ? Icons.check : null, size: 16, color: Tone.sky)
                : Icon(c.icon, size: 16, color: c.run == null ? Tone.faint : Tone.quiet),
            onPressed: c.run,
            trailingIcon: c.key == null ? null : Padding(padding: const EdgeInsets.only(left: 24), child: Text(keyLabel(c.key!), style: Type.small)),
            child: Text(c.label),
          ),
        ],
      ],
      child: Text(name),
    );
  }

  Widget _middle(BuildContext context, DocParts parts) {
    final id = ValueKey((identityHashCode(p.file), w.active));
    final inspector = w.showRight ? parts.inspector : null;
    return LayoutBuilder(builder: (context, room) {
      // The document keeps its room in a small window, however wide the sides were drawn.
      final left = w.showLeft ? math.min(w.leftWidth, math.max(170.0, room.maxWidth - 710)) : 0.0;
      final right = math.min(w.rightWidth, math.max(280.0, room.maxWidth - left - 430));
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (w.showLeft) ...[
          SizedBox(width: left, child: LeftPanel(parts)),
          Splitter(onMove: (d) => w.arrange(() => w.leftWidth = (w.leftWidth + d).clamp(170, 420))),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // ignore: prefer_const_constructors, a const one would not follow the open documents
            DocTabs(),
            ToolRow(parts.toolbar(context)),
            Expanded(child: KeyedSubtree(key: id, child: parts.body)),
            if (w.showBottom) ...[
              Splitter(upright: false, onMove: (d) => w.arrange(() => w.bottomHeight = (w.bottomHeight - d).clamp(90, room.maxHeight - 260))),
              SizedBox(height: w.bottomHeight.clamp(90, room.maxHeight - 200), child: ColoredBox(color: Tone.card, child: BottomPanel(api: widget.api))),
            ],
          ]),
        ),
        if (inspector != null) ...[
          Splitter(onMove: (d) => w.arrange(() => w.rightWidth = (w.rightWidth - d).clamp(280, 520))),
          SizedBox(width: right, child: ColoredBox(color: Tone.card, child: KeyedSubtree(key: id, child: inspector))),
        ],
      ]);
    });
  }
}

/// Below everything: problems, what the pointer is on, and how things are shown.
class _StatusBar extends StatelessWidget {
  final String api;
  const _StatusBar({required this.api});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final w = context.workspace;
    final (errors, warnings, causes) = (w.errors, w.warnings, w.causes);
    return Container(
      height: 24,
      decoration: const BoxDecoration(color: Tone.bar, border: Border(top: BorderSide(color: Tone.line))),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        InkWell(
          canRequestFocus: false,
          onTap: w.showProblems,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Icon(errors > 0 ? Icons.error : (warnings > 0 ? Icons.warning_amber : Icons.check_circle_outline),
                  size: 13, color: errors > 0 ? Tone.bad : (warnings > 0 ? Tone.warn : Tone.leafText)),
              const SizedBox(width: 5),
              Text('$errors ${errors == 1 ? 'error' : 'errors'} · $warnings ${warnings == 1 ? 'warning' : 'warnings'}${causes < errors + warnings ? ' · $causes ${causes == 1 ? 'cause' : 'causes'}' : ''}', style: Type.small),
            ]),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: ValueListenableBuilder(valueListenable: w.pointer, builder: (context, text, _) => Text(text, style: Type.small, overflow: TextOverflow.ellipsis)),
        ),
        if (api.startsWith('http')) Tooltip(message: 'Scripts can work on the open campaign: $api', child: const Text('API on    ', style: Type.small)),
        if (StudioStorage.inBrowser && !p.locked) const _Kept() else _saved(p),
        const SizedBox(width: 14),
        _Switch('Game preview:', const ['Pixel', 'Modern'], w.assets.modern ? 1 : 0, (i) => w.update(() => w.assets.modern = i == 1),
            'Modern shows the pictures drawn for the modern look, and the pixel one where there is none'),
      ]),
    );
  }

  static Widget _saved(StudioProject p) {
    final (text, why) = p.locked
        ? ('The original', 'Your first change makes a version of your own')
        : p.file.dirty
            ? ('Unsaved changes', 'Save writes them to data/campaigns')
            : (p.file.savedAs.isEmpty ? 'Unchanged' : p.file.savedAs, 'All changes are in the file');
    return Tooltip(message: why, child: Text(text, style: Type.small.copyWith(color: p.file.dirty ? Tone.warn : null)));
  }
}

/// Browser: that the campaign is kept, and how its file stands.
class _Kept extends StatelessWidget {
  const _Kept();

  @override
  Widget build(BuildContext context) {
    final f = context.project.file;
    return ValueListenableBuilder(
      valueListenable: StudioStorage.keeping,
      builder: (context, now, _) => Row(children: [
        Tooltip(
          message: 'This browser keeps every change by itself, and the game on this site lists the campaign.\n'
              'It is only on this computer, and gone if the data of the site is cleared: a file is the way to back it up or pass it on.',
          child: Row(children: [
            Icon(now.safe ? Icons.check : (now.pending ? Icons.more_horiz : Icons.warning_amber), size: 13, color: now.safe ? Tone.leafText : (now.pending ? Tone.quiet : Tone.warn)),
            const SizedBox(width: 4),
            Text(now.safe ? 'Saved in this browser' : (now.pending ? 'Saving' : 'Not saved'), style: Type.small),
          ]),
        ),
        const SizedBox(width: 12),
        Text(f.savedAs.isEmpty ? 'No file backup' : (f.dirty ? '${f.savedAs} is older' : f.savedAs), style: Type.small),
      ]),
    );
  }
}

/// Two small words of which one is chosen.
class _Switch extends StatelessWidget {
  final String label;
  final List<String> options;
  final int value;
  final ValueChanged<int> onChanged;
  final String help;
  const _Switch(this.label, this.options, this.value, this.onChanged, this.help);

  @override
  Widget build(BuildContext context) => Tooltip(
        message: help,
        child: Row(children: [
          Text('$label ', style: Type.small),
          for (final (i, o) in options.indexed)
            InkWell(
              canRequestFocus: false,
              onTap: () => onChanged(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Text(o, style: Type.small.copyWith(color: i == value ? Tone.sky : Tone.quiet, fontWeight: i == value ? FontWeight.w500 : null)),
              ),
            ),
        ]),
      );
}

/// Says that the original campaign is shown, and what a change does.
class _LockedNotice extends StatelessWidget {
  final VoidCallback onCopy;
  const _LockedNotice({required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final own = [for (final f in p.files) if (!f.locked) f];
    final main = context.workspace.active.kind == DocKind.mission ? p.armyMission : null;
    return Container(
      color: Tone.skyBox,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(spacing: 8, children: [
        const Icon(Icons.lock_outline, size: 14, color: Tone.sky),
        const Expanded(child: Text('This is the original campaign. The first thing you change makes a version of your own; the original stays as it is.', style: Type.body, overflow: TextOverflow.ellipsis)),
        if (main != null && own.isNotEmpty)
          MenuButton('Copy this mission into', entries: () => [
                for (final f in own)
                  MenuItemButton(
                    onPressed: () {
                      final from = p.file;
                      p.select(p.files.indexOf(f));
                      takeMission(context, from, main);
                    },
                    child: Text(f.name),
                  ),
              ]),
        FilledButton(onPressed: onCopy, child: const Text('Make my own version')),
      ]),
    );
  }
}

/// Browser: why the campaigns are not kept at the moment, and what can be done, campaign by campaign.
class _KeepingProblem extends StatelessWidget {
  const _KeepingProblem();

  static const Color _color = Color(0xFF4A2521);

  Widget _line(String text, List<Widget> actions) => Container(
        color: _color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(spacing: 8, children: [
          const Icon(Icons.warning_amber, size: 14, color: Tone.warn),
          Expanded(child: Text(text, style: Type.body)),
          ...actions,
        ]),
      );

  static String _where(OtherState o) => ['in another tab${o.tab.isEmpty ? '' : ', ${o.tab}'}', if (o.time != null) 'last change at ${clockOf(o.time!)}'].join(', ');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: StudioStorage.keeping,
        builder: (context, now, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (now.problem.isNotEmpty) _line('This browser cannot keep the campaigns: ${now.problem}. Save them to files.', const [
            OutlinedButton(onPressed: StudioStorage.retry, child: Text('Try again')),
          ]),
          for (final text in now.refused.values) _line('$text. It is not kept: this browser has the last state that could be read.', const []),
          for (final MapEntry(key: id, value: other) in now.elsewhere.entries)
            if (other.deletedHere)
              _line('"${other.name}" was deleted here, but changed ${_where(other)}.', [
                OutlinedButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.mine), child: const Text('Delete it anyway')),
                FilledButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.other), child: const Text('Open the other version')),
              ])
            else if (other.deletedThere)
              _line('"${other.name}" was deleted in another tab.', [
                OutlinedButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.other), child: const Text('Delete it here, too')),
                FilledButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.mine), child: const Text('Keep it')),
              ])
            else
              _line('"${other.name}" was changed here and ${_where(other)}.', [
                Tooltip(message: 'The other version is lost', child: OutlinedButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.mine), child: const Text('Keep mine'))),
                Tooltip(
                    message: 'This version is one Undo away', child: OutlinedButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.other), child: const Text('Use the other version'))),
                Tooltip(
                    message: 'The version of this tab becomes a campaign of its own beside the other one',
                    child: FilledButton(onPressed: () => StudioStorage.resolve(id, other, WhichState.both), child: const Text('Keep both'))),
              ]),
        ]),
      );
}
