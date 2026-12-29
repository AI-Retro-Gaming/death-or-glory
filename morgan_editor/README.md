# Morgan Studio

Editor for campaigns and missions of the Death or Glory remake, for the desktop and in the
browser (next to the web game, in its folder `studio/`). An own
campaign is one file with its missions, maps, armies, events, texts and value tables;
every mechanic of the original campaign can be used in it.

The original campaign is open to read, play and copy, and locked. "Create editable copy"
copies all of it; "Copy this mission into" copies the open mission into an own campaign.

## The window

- **Project** (left): the campaign, its missions, books, items & loot, dialogues, texts,
  pictures, sounds and the database. Below it stands what the open document holds: who and
  what is on the map, the rules of the mission, the chapters of a book. Both halves can be
  folded away and are remembered for each kind of document.
- **Documents** (middle): tabs, each with its own selection and view; the arrow at their
  right lists all of them.
- **Properties** (right): the values of what is chosen.
- **Below**: *Problems*, what would not work in the game and what is worth a look (a click
  or `F4` leads to the very field; several of one cause are one row that opens; filters for
  gameplay, pictures and sounds, texts; findings the original campaign has as well are listed only
  on request); *History*, the steps that can be undone; *Compare*; *Test events*; on the
  desktop the log of the scripts.
- Everything has a command: menus, keys (F1 lists them), `Ctrl+Shift+P` finds a command,
  `Ctrl+P` goes to any mission, leader, event, record, dialogue or picture by name,
  `Ctrl+Shift+F` finds and replaces in all texts.

## Documents

- **Campaign**: missions in their order with who takes part, opening and ending, name,
  gold, music and sounds.
- **Mission**
  - *Map*: tiles are painted, filled and stamped, the pointer shows them before; leaders, chests and the waypoint are
    chosen, dragged, copied and pasted. Closed cells and the waves of floods have tools of
    their own. "Show" adds reinforcements, areas of events, targets, sight and blocked cells.
    A leader who is chosen or placed shows the cells his units get, in the order the game
    places them, and how many of them find no room. With "Everybody gets a place" (new missions
    have it) the game looks for the nearest free cell instead, and the map shows the figures
    there (`models/muster.dart` follows `DogArmies.gd`); the check offers it as "Make room".
    The game shows one column and one row behind the last cells: "Fill the edge" gives them
    the tiles before them.
  - *Events*: each rule as sentences, when ... then ..., with templates for the usual ones;
    victory and defeat. "Keep as a template" keeps an event, those that wait for it, and the
    leaders, places and texts they name, for every mission of every campaign. It is put down
    on the map, where all its cells are shown first; cells outside the map are cut off only on
    request.
  - *Briefing & story*: the texts beside the window of the game, laid out as the game does it
    (`models/window_layout.dart` follows `StoryWindows.gd`), at 1x, 2x or enlarged.
  - *Settings*: who must survive, reward, order of moves, light and weather, music, fog, ground.
  - *3D* (in the browser): the map as it is now, with everybody who stands on it at the start, as "Modern (3D)" shows it.
    It opens at what is chosen on the map. Beside it stand time of day, weather, haze and mood; a change is seen at once.
- **Items & loot**: what every leader, chest and event of a mission gives, and a summary of
  all missions: gold and points before each, what armies of that size cost, and what is left
  after recruiting them, for a player who gets only what is certain, who gets everything, or as
  the last test plays went. It counts the cheapest full squads in every mission; a + marks what
  an event can bring again and again. Of events that exclude each other
  (`models/event_order.dart`) the more valuable counts.
- **Books**: chapters with texts and illustrations as pages of the game. The text goes out
  as a manuscript with marks; a translated one shows what each English text is matched with
  before it is taken over; what is not certain is not ticked, and what can belong to several places can be sent to another.
- **Database**: heroes, classes, units, items, spells, terrain and equipment of enemies as
  tables. A click edits a cell, Tab and Enter go on, Escape drops what is typed, a block from a
  spreadsheet can be pasted. A green corner marks a value that is not the original one.
  The campaign takes a copy of a table with the first change to it; "Reset table" gives it back,
  except records the campaign has added and uses, when the user wants to keep those.
- **Dialogues & texts**: dialogues with a preview, texts about leaders, English names.
- **Find & translate**: all texts of the campaign, German and English side by side: what has
  no English, whose German has changed since, what is too long for its place; find and
  replace with a list to choose from. A name that is the same in English is settled with one
  click. "Export for a translator" writes a table (CSV); a translated one shows every change
  before it is taken over.
- **Pictures**: tiles, figures, portraits, items, spells and backgrounds by kind; single
  pictures or whole sheets go out as PNG and come in as PNG or WebP. "Windows" are the parts
  of the game's windows, with the frame and the digits of a battle.
- **Sounds & music**: those of the original and own recordings.
- **3D models** (in the browser; a desktop build opens the browser): the figures, weapons, spells, buildings and lands of
  "Modern (3D)", with their movements. "Show in 3D" leads there from heroes, classes, units, leaders, figures and spells.
  Pictures a campaign has drawn itself have no 3D form: there the figure is shown whose number they have.

## Pictures

A picture of the campaign takes the place of an original one, or is added under a number or
name of its own. Screens and windows can have an English
version for players in English. The game has two looks, and so have pictures:

- **Pixel**, in the pixels of the original, for "Original";
- **Modern**, four times as fine, for "Modern (3D)". It counts for portraits, screens, items,
  parts of windows and the figures shown in windows: battles are models there, so tiles,
  spells, fallen figures and the pictures of the battle screen are drawn as pixels only.
  Where a picture has no modern version, its pixel version is shown. "Game preview: Pixel |
  Modern" in the status bar switches the whole editor.

Tools: pencil with clean lines, eraser, fill, line, rectangle, ellipse, lighten and darken
along the palette, dither, mirrored and wrapped drawing, selections by rectangle, lasso and
colour, layers, palettes of the picture, of its sheet, of the campaign or from a file (GIMP,
JASC, HEX), reducing colours, hue and contrast. Figures and spells show their frames with
onion skin; every tool works on the frame that is shown, never on another one. Tiles show their neighbours on a real map. The preview at the right is the
picture as the game shows it.

Undo in a picture takes back strokes; undo in any other document takes back the whole
drawing. A drawing undone to the original leaves no picture in the campaign.

## Copying between campaigns

A copied mission or leader brings what it names: dialogues, books, texts, English names,
pictures, sounds, added heroes, and items, units, terrain and equipment the other campaign has
changed. What would replace something of the open campaign gets a number of its own. The heroes
of the original, classes and spells stay as the open campaign has them; what theirs has
otherwise is listed with both values. An added hero with the name of one that is there can be
that one or come separately, and every promotion that does not fit is asked for. Nothing is put in the
place of something else unasked: where there is no room for something, a dialog lists it and
what can be done about it before anything is changed.

## Earlier versions

*Compare* lists what differs from an earlier version of the campaign, or from another one, by
document, with what has only been moved; a click leads there. Long texts open with the changed
words marked, changed cells are shown on the map, now and before. One change or one document can
be taken back alone. The editor keeps the state before each hour of work (the last
20, 100 MB in all), "Keep this version" keeps one with a name. A version can be opened as a campaign of its own, or taken
back in one step that can be undone. On the desktop they are in
`data/campaigns/.backup/versions/<id>/`, in the browser in its database.

## Data folder

The editor works on `morgan_godot/data`. The folder is taken from, in order:

1. the settings (`%APPDATA%\MorganStudio\settings.json` on Windows);
2. the `MORGAN_DATA_ROOT` environment variable;
3. a `morgan_godot/data` folder above the working directory or the executable.

## Saving and passing on

Save writes every changed campaign to `morgan_godot/data/campaigns/<id>.json`, through
a temporary file that is renamed over the target. `data/campaigns/.backup/` keeps the version
before the first write of a session, the last one of a deleted campaign, and any version
something else has written in the meantime. A file that cannot be opened is named at the
start and left as it is.

Campaigns in this folder become part of the next build of the game. To pass one on
without a build, use "Save a copy to pass on": it writes `<id>.dogcampaign`, the compact
form (a name ending in `.json` writes JSON text). Players load the file on the title
screen of the game (load, row "DATEI"). "Open campaign file" reads both forms. Fields
the format does not know, which the game passes over, are left out then and named; the check
has a hint for those of a campaign already in the folder.

## Campaign files

`morgan_godot/data/campaign_schema.json` holds the fields of a campaign and what they may be;
the game and the editor check files against it. `.dogcampaign` is the same in the compact binary form of the game's `CompactCodec.gd` and `CampaignCodec.gd`, here `lib/models/compact_codec.dart`:
"DOGC", version 1, zlib; texts start with the words of `data/campaign_words.json`, maps are
kept as bytes. A whole campaign is about a sixth of its JSON text, a small one a fifth.

## In the browser

The browser build reads the game's data from `game/` next to its page: `game/data/`
(`campaign_schema.json`, `campaign_words.json`, `templates/original_missions.json`,
`dog_extracted/<table>.json`), `game/assets/` (the paths of `morgan_godot/assets`) and
`game/manifest.json` (`{"portraits": [...]}`). It has no settings and no API.

The browser's database (IndexedDB, `morgan-studio`) keeps every own campaign a moment after
each change, and brings it back after a reload. Browsers delete such data now and then: "Save
to file" writes the open campaign to its `.dogcampaign` (the file chooser of the browser where
it has one, else a download), and the status bar says when that has not been done. When two tabs
have changed the same campaign, a bar asks for this campaign which state counts, or keeps both.
A campaign the game could not read (more than 64 MB, or conditions too deep in one another) is not
kept: the bar says why, and the last good state stays.

The web game on the same address reads the database; its title screen lists the campaigns
and follows their changes. What is in it: `morgan_godot/src/app/BrowserStore.gd`.

## Play mission

`F5` starts the game on the open mission as it is in the editor, saved or not. `Shift+F5` shows
the party it is played with: as the campaign starts, with all loot of the missions before, as it
came out of the last test play of the mission before, or parties of your own with gold, classes, points,
equipment and the items in the bag. They are kept for each mission, not in the campaign. On the desktop Godot comes from the
settings, the `GODOT_BIN` environment variable, or `godot` on the PATH; in the browser the
web game opens in another tab.

While the game runs, *Test events* lists what it does with the events: when it looked at each one,
which of its conditions were met, and what was carried out; checks with the same result are
counted. The rules stand there as they were tested, with a mark when they have changed since.

## Editor API

A local HTTP API on `127.0.0.1:7790` lets scripts build campaigns
(`GET /api/schema` describes every call). It runs in debug builds, or in release builds
when enabled in the settings. It accepts only requests whose Host is `127.0.0.1` or
`localhost` on that port and that do not come from a page in a browser, with JSON bodies up to 32 MiB.

- Every call names its campaign (`/api/campaigns/{id}/…`) and opens it in the editor
  window; changes can be undone there and are written by `POST /api/save`.
- Each campaign has a revision; a change sent with `If-Match` or `?revision=` on an
  older one is refused (409). A change answers with the new revision and the errors
  the check now finds, each with its place, condition and field.
- Copying a mission that needs a decision, or resetting a table whose added records are still
  used, is refused (409) with what stands in the way; the editor asks the user about it.
- `GET /api/campaigns/{id}/playtest` returns what the events did in the last test play a
  script has started.
- Values outside the format and fields it does not know are refused with the place;
  only missing parts are taken. The original campaign is locked.
- `GET /api/names` lists portraits, pictures, sounds, music and figures;
  `GET /api/tiles/{set}` (and `.png`) tells what each tile number is.

## Development

```sh
flutter analyze
flutter test
flutter build windows
flutter build web --release --base-href /studio/ --no-web-resources-cdn
```

| Folder | Contents |
| :--- | :--- |
| `lib/models/` | The open project with undo, changes of a campaign, the check, names and limits shared with the game. No widgets |
| `lib/graphics/` | Drawing on pixels: rasters, layers, strokes, selections, palettes, PNG. No campaign |
| `lib/services/` | Files (desktop: `*_io.dart`, browser: `*_web.dart`), earlier versions, what the editor remembers, pictures, HTTP API |
| `lib/ui/shell/` | The window: menus and commands, project tree, tabs, panels, search |
| `lib/ui/workspace.dart` | Open documents and what each remembers; the check |
| `lib/ui/campaign/`, `mission/`, `loot/`, `books/`, `database/`, `dialogue/`, `texts/`, `pictures/`, `audio/` | One folder per kind of document |
| `lib/ui/` | What they share: fields, lists, canvas, pickers, theme |

A new kind of document needs an entry in `lib/ui/shell/documents.dart` (title, icon, toolbar,
body, outline, properties) and a `DocState`; its commands reach menus, keys and search from there.

The tests read the data of the repository and write to a temporary directory, except
`test/codec_test.dart`: it writes `morgan_godot/tests/data/*_studio.dogcampaign`, which the
game's tests read.
