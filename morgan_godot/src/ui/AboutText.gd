## What the "About" window (AboutWindow.gd) says: what this project is, what may be done with it, and whose work it
## builds on.
extends RefCounted

enum Kind { TITLE, HEAD, TEXT, ITEM, LINK }

const SOURCES := "https://github.com/AI-Retro-Gaming/death-or-glory"
const CC0 := "https://creativecommons.org/publicdomain/zero/1.0/"
const CC_BY := "https://creativecommons.org/licenses/by/4.0/"

## [kind, German, English], a link with its address in the place of both.
const LINES := [
	[Kind.TITLE, "Über dieses Projekt", "About this project"],
	[Kind.TEXT, "\"Death or Glory: Das Erbe von Morgan\" erschien 1994 für DOS, entwickelt von First Byte, veröffentlicht von Software 2000. Wir sind eine Gruppe von Fans, die dieses Spiel nie losgelassen hat. Damit es weiterhin jeder spielen kann, haben wir es für heutige Rechner und für den Browser neu gebaut.",
		"\"Death or Glory: Das Erbe von Morgan\" came out for DOS in 1994, developed by First Byte and published by Software 2000. We are a group of fans whom this game has never let go. To keep it playable for everyone, we have rebuilt it for today's computers and for the browser."],

	[Kind.HEAD, "Was geblieben ist", "What has stayed"],
	[Kind.TEXT, "Regeln, Missionen, Gegner und Geschichte folgen dem Original bis in die Einzelheiten. Mit der Grafik \"Original\" sieht das Spiel aus wie damals und klingt auch so.",
		"Rules, missions, enemies and story follow the original down to the details. With the graphics \"Original\" the game looks as it did then, and sounds like it, too."],

	[Kind.HEAD, "Was neu ist", "What is new"],
	[Kind.ITEM, "eine moderne Ansicht: die Schlachten als Landschaft in 3D, dazu neu gemalte Bilder", "a modern look: the battles as a landscape in 3D, and newly painted pictures"],
	[Kind.ITEM, "neue Aufnahmen der Musik und neue Klänge", "new recordings of the music, and new sounds"],
	[Kind.ITEM, "alles auf Deutsch und auf Englisch", "everything in German and in English"],
	[Kind.ITEM, "Zusehen: der Computer spielt, und man schaut ihm über die Schulter", "Watch: the computer plays, and you look over its shoulder"],
	[Kind.ITEM, "oder ein eigenes Sprachmodell spielt, mit dem Schlüssel für einen Dienst oder auf dem eigenen Rechner; man kann mit ihm reden, und es lernt dazu", "or a language model of your own plays, with your key for a service or on your computer; you can talk to it, and it learns"],
	[Kind.ITEM, "mehr Spielstände, auch als Datei", "more saved games, also as files"],
	[Kind.ITEM, "Morgan Studio, ein Editor für eigene Feldzüge", "Morgan Studio, an editor for campaigns of your own"],

	[Kind.HEAD, "Kostenlos und frei", "Free of charge, and free"],
	[Kind.TEXT, "Das Projekt kostet nichts und verdient nichts. Was wir selbst dafür gemacht haben, geben wir samt den Quellen als Creative Commons Zero (CC Zero 1.0) frei: das Programm, den Editor, die Bilder, die 3D-Modelle und die Klänge. Jeder darf es benutzen, verändern und weitergeben, ohne zu fragen und ohne uns zu nennen.",
		"The project costs nothing and earns nothing. What we have made for it ourselves we release as Creative Commons Zero (CC Zero 1.0), together with its sources: the program, the editor, the pictures, the 3D models and the sounds. Everyone may use it, change it and pass it on, without asking and without naming us."],
	[Kind.LINK, CC0],
	[Kind.TEXT, "Was anderen gehört, können wir nicht freigeben. Das Spiel von 1994 mit seinem Namen, seiner Geschichte, seinen Texten, Karten, Bildern und Melodien gehört weiterhin seinen Rechteinhabern; mit ihnen ist dieses Projekt nicht verbunden. Für die Werke, die unten genannt sind, gelten deren eigene Lizenzen.",
		"What belongs to others is not ours to release. The game of 1994 with its name, its story, its texts, maps, pictures and melodies still belongs to its rights holders; this project is not connected with them. The works named below stay under their own licences."],
	[Kind.HEAD, "Die Quellen", "The sources"],
	[Kind.LINK, SOURCES],

	[Kind.HEAD, "Mitwirkende", "Whose work this builds on"],
	[Kind.TEXT, "Das Spiel von 1994: First Byte und Software 2000.", "The game of 1994: First Byte and Software 2000."],
	[Kind.TEXT, "Harfe in den neuen Aufnahmen der Musik: \"Etherealwinds Harp II Community Edition\" von Versilian Studios, Lizenz CC BY 4.0.",
		"Harp in the new recordings of the music: \"Etherealwinds Harp II Community Edition\" by Versilian Studios, licensed under CC BY 4.0."],
	[Kind.LINK, "https://versilian-studios.com/etherealwinds-harp"],
	[Kind.TEXT, "Chor: \"VocalSet: A Singing Voice Dataset\" von Julia Wilkins, Prem Seetharaman, Alison Wahl und Bryan Pardo, Lizenz CC BY 4.0. Die Aufnahmen wurden geschnitten, in der Tonhöhe verändert und zu einem Chor geschichtet.",
		"Choir: \"VocalSet: A Singing Voice Dataset\" by Julia Wilkins, Prem Seetharaman, Alison Wahl and Bryan Pardo, licensed under CC BY 4.0. The recordings were cut, re-pitched and layered into a choir."],
	[Kind.LINK, "https://doi.org/10.5281/zenodo.1442513"],
	[Kind.LINK, CC_BY],
	[Kind.TEXT, "Weitere Instrumente: Versilian Studios, Meta Open Sound, Pianobook, University of Iowa.",
		"Further instruments: Versilian Studios, Meta Open Sound, Pianobook, University of Iowa."],
	[Kind.TEXT, "Klänge: aus Aufnahmen, die auf Freesound als CC Zero freigegeben sind.", "Sounds: made from recordings released as CC Zero on Freesound."],
	[Kind.LINK, "https://freesound.org"],
	[Kind.TEXT, "3D-Ansicht: Oberflächen von Poly Haven und Bewegungen aus der Universal Animation Library von Quaternius, beide CC Zero; three.js, MIT-Lizenz.",
		"3D view: surfaces by Poly Haven and movements from the Universal Animation Library by Quaternius, both CC Zero; three.js, MIT licence."],
	[Kind.TEXT, "Schrift: Almendra von Ana Sanfelippo, SIL Open Font License 1.1.", "Font: Almendra by Ana Sanfelippo, SIL Open Font License 1.1."],
	[Kind.TEXT, "Spiel-Engine: Godot Engine, MIT-Lizenz.", "Game engine: Godot Engine, MIT licence."],
	[Kind.LINK, "https://godotengine.org/license"],
]


## The lines in one language: [kind, text].
static func lines(english: bool) -> Array:
	return LINES.map(func(line: Array) -> Array: return [line[0], line[1] if line[0] == Kind.LINK else line[2 if english else 1]])
