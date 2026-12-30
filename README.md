# Death or Glory: Das Erbe von Morgan

A free remake of the 1994 DOS tactical RPG *Death or Glory: Das Erbe von Morgan* (First Byte / Software 2000), made by fans. Rules, missions, enemies and story follow the original down to the details.

**[Play in the browser](https://pub-8f298a83c5c54cf889ff524304f61b83.r2.dev/index.html)** · **[Download for Windows](#download-for-windows)** · **[Morgan Studio, the campaign editor](https://pub-8f298a83c5c54cf889ff524304f61b83.r2.dev/studio/index.html)** · **[All 3D models](https://pub-8f298a83c5c54cf889ff524304f61b83.r2.dev/3d/gallery.html)**

| "Modern (3D)" | "Original" |
| :---: | :---: |
| ![A battle in the modern look](images/modern.webp) | ![The same battle in the original look](images/original.webp) |

- Two looks, switched with `G`: "Original" with the pixels, sounds and music of 1994, and "Modern (3D)" with the battles as a landscape, painted pictures, new recordings of the music, new sounds and voices.
- German and English.
- Watch mode: the computer plays, or a language model of your own, and you look over its shoulder.
- Campaigns of your own with Morgan Studio.
- Recruited riders and flyers move as such; in 1994 they walked. More saved games, saving to a file and other comforts change nothing about the rules.

## Download for Windows

[**death-or-glory-windows.zip**](https://github.com/AI-Retro-Gaming/death-or-glory/releases/latest/download/death-or-glory-windows.zip) (about 430 MB) holds the whole game for Windows 10 and 11: both looks, music, sounds and voices. It needs no connection to the internet, and nothing is installed.

1. Unpack the archive anywhere.
2. Start `Death or Glory.exe` in the folder it makes. The program is not signed, so Windows may say that it protected your PC: choose "More info" and then "Run anyway".

`F11` switches full screen on and off. Saved games stay in your user folder, where a newer version finds them. Those of the browser come over as files: save them there, load them here.

## Play on your ChatGPT plan

In the watch mode a language model can play on the usage included in your ChatGPT plan (Plus, Pro), without an API key. OpenAI allows this only to programs that run on your own computer, not to a page on the internet.

The [program for Windows](#download-for-windows) can do it as it is: begin with step 3. On other systems a small helper runs beside the browser. It needs [Python](https://www.python.org/downloads/) 3.9 or newer and nothing else.

1. Download `play-on-your-computer.zip` from the [latest release](https://github.com/AI-Retro-Gaming/death-or-glory/releases/latest) and unpack it. (With the sources at hand: `python tools/play_server.py --open`.)
2. In the folder it makes, run

   ```
   python play_server.py --open
   ```

   The browser opens the game at `http://127.0.0.1:7780/index.html`. Saved games of the public page are not there: save them as a file and load them. `Ctrl+C` ends the helper.
3. On the title screen press `L` ("Your model"), choose the service "ChatGPT plan" and then "Continue with ChatGPT". You sign in on OpenAI's own page.
4. Choose a model and let it play.

The permission stays in a file on your computer that only you can read; the game itself never sees it. "Sign out" in the same window withdraws it.

The same window takes a key for OpenAI, Anthropic, Google and other services, or the address of a model that runs on your computer.

## Let a program play

An assistant program can play with a tool of its own over the Model Context Protocol. Start `python tools/play_server.py`, open `http://127.0.0.1:7780/index.html?agent`, and enter this in the settings of the assistant:

```
{"mcpServers": {"death-or-glory": {"command": "python", "args": ["PATH/tools/mcp_server.py"]}}}
```

Other programs use HTTP: `http://127.0.0.1:7780/api/schema` describes every call. Both answer this computer only.

## What is here

| Folder | Content |
| :--- | :--- |
| [morgan_godot/](morgan_godot/) | The game, in Godot 4.7.2: the rules, all 17 maps, the screens, the computer player |
| [morgan_3d/](morgan_3d/) | The 3D view of the battles for the web version, in JavaScript with three.js |
| [morgan_editor/](morgan_editor/) | *Morgan Studio*, a Flutter editor for own campaigns, for the desktop and the browser ([README](morgan_editor/README.md)) |
| [tools/](tools/) | The web build, the program for Windows, the local server, the server for assistant programs |

## Run it from the sources

The game with [Godot](https://godotengine.org/) 4.7.2. Started like this it has the look "Original"; "Modern (3D)" needs the browser.

```
godot --headless --path morgan_godot --import
godot --path morgan_godot
godot --path morgan_godot -- --start-level=7
```

The web version, with the export templates of the same Godot version and Python 3.10 or newer:

```
python tools/build_web.py --godot GODOT --view-assets morgan_3d/assets
python tools/play_server.py --open
```

`--studio` adds Morgan Studio (needs [Flutter](https://flutter.dev/)). On its own it starts with `flutter run -d windows` (or `macos`, `linux`) in `morgan_editor/`.

The program for Windows, on Windows, from that web version:

```
python -m pip install -r tools/windows_requirements.txt
python tools/build_windows.py
```

### The 3D models

Figures, buildings and textures of the 3D view are about 300 MB and not in the repository. Download `3d-models.zip` from the [latest release](https://github.com/AI-Retro-Gaming/death-or-glory/releases/latest) and unpack it into `morgan_3d/assets`. Without them the game can be built and played, but the 3D battles stay almost empty.

### Tests

```
godot --headless --path morgan_godot --script res://tests/test_dog_engine.gd    (and every other suite there)
cd morgan_3d && node --test test/*.test.mjs
cd morgan_editor && flutter analyze && flutter test
python tools/test_play_server.py    (and tools/test_chatgpt_plan.py, tools/test_mcp_server.py)
```

## Licence

What was made for this project is released under [CC0 1.0](LICENSE): the program, the editor, the pictures, the 3D models and the sounds. Use it, change it, pass it on. This does not cover what belongs to others:

- the game of 1994, its name, story, texts, maps, pictures and melodies, which belong to its rights holders. This project is not connected with them;
- the harp and choir recordings in the new music (CC BY 4.0, [credits](morgan_godot/assets/modern/music/CREDITS.md)), the typefaces (Almendra, EB Garamond and the others under the licences beside them), three.js and the Godot Engine (MIT).

The game names them in its window "About".
