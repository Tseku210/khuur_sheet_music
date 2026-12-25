## 0.10.0
* A chord can have grace notes after it as well as before it. `AddGrace` takes a `side`, `GraceSide.before` by default or `GraceSide.after`, and `RemoveGraces` takes one too, and without one it still removes every grace. `ChordEvent.gracesAfter` holds them, and the JSON format writes them as `"gracesAfter"` with no change of its version. An app on 0.9 reads such a file, and drops them when it saves the score again. From `khuur_score_model` 0.9.0.
* `SheetView` draws the graces after a chord right of it, with the beams, slashes and slur of those before it in mirror image, from `khuur_score_layout` 0.10.0.
* `ScorePlayer` and `scoreToMidi` play them at the end of the chord, a 64th each and together at most half of it, and the next chord starts on time. On a trilled chord they end the trill. From `khuur_score_model` 0.9.0.
* `SheetHit` gains `side`, the side of the note's head that the tap is on, which `AddGrace` can take, from `khuur_score_layout` 0.10.0.
* `scoreToMusicXml` writes the graces after a chord with a slur from the chord to the last of them, and `scoreFromMusicXml` reads them back. It also gives graces with a rest or the end of the bar after them to the chord before them, where it dropped them. From `khuur_score_model` 0.9.0.
* Depends on `khuur_score_model` 0.9.0 and `khuur_score_layout` 0.10.0.

## 0.9.0
* `SheetView` beams grace notes of an eighth or shorter that stand next to each other, as MuseScore 4 does, and a quarter or longer grace breaks the beam. A grace outside a group keeps its flag. In a beamed group only the first grace can have a slash, and only when it is an acciaccatura. From `khuur_score_layout` 0.9.0.
* `SheetView` draws a slur below a chord's grace notes, as LilyPond engraves an acciaccatura's: a short, shallow arc from under the first grace that ends against the left of the chord's head and never runs under it. The score stores nothing for it. It is left out when the only grace is tied to the chord, and a written slur that starts on the chord is drawn as well. On a staff with two voices the graces of the lower voice have their stems down and their slur above. A grace more than a fourth from its chord stands further left, up to two spaces, so its slur slants to the chord's head and does not stand upright beside the grace. A tie that lands on a chord with grace notes stops before the graces. A tap on a grace's beam or slur selects the chord, as a tap on its head does. From `khuur_score_layout` 0.9.0.
* Depends on `khuur_score_layout` 0.9.0. `khuur_score_model` stays at 0.8.0.

## 0.8.0
* `SheetView` draws a slur in voice one, or in no voice, on the side its stems leave free, as MuseScore 4 does: below, at the heads, when every stem under it points up, and above when one points down or when two or more voices have a chord under it in one bar. Before, it was above whatever its stems did, so a slur over stems-up notes in a staff's only voice moves under them. A slur that crosses a barline has one side in all its bars. From `khuur_score_layout` 0.8.0.
* `Slur` gains `above`, the side the slur is drawn on. `Slur(above: false)` is below its notes whatever its voice and its stems, and `Slur()` leaves the side to layout. Two slurs that differ only in `above` are not equal. From `khuur_score_model` 0.8.0 and `khuur_score_layout` 0.8.0.
* The JSON format writes a slur's side as `"above"` only when the slur has one, and its version does not change. An app on 0.7.0 reads such a file, and drops the side when it saves the score again. From `khuur_score_model` 0.8.0.
* `scoreFromMusicXml` reads the `orientation` of a slur's start into `Slur.above`, and `scoreToMusicXml` writes the side back as `placement` and `orientation`. A `placement` without an `orientation` sets no side, because MuseScore before 4.2 writes one on every slur. From `khuur_score_model` 0.8.0.
* A slur under its notes keeps inside its system in a font with a very thick slur, from `khuur_score_layout` 0.8.0.
* `flutter analyze` reports no deprecated `XmlName.qualified` with `xml` 7.2, from `khuur_score_model` 0.8.0.
* Depends on `khuur_score_model` 0.8.0 and `khuur_score_layout` 0.8.0.

## 0.7.0
* `ScorePlayer.play` takes `paused`. With `paused: true` the player loads the SoundFonts, sets the programs and compiles the score, and then waits at `startAt` with `status` at `PlayerStatus.paused`. Nothing sounds until `resume`, and playback then runs at once from the start point. An app starts a score this way in step with something else, such as a count-in on another player, with no load or compile between the two.
* `SynthOutput` refuses a 17th SoundFont with the same `StateError` whether the loads come one by one or at once, as the loads of one `play` do. Before, loads asked for at once all passed the count, and the 17th SoundFont got channels the synth lacks.
* `SheetView` frees the cached text of a glyph painter it replaces, for a new style or a font that loads late, and of its last one when the view goes. Before, each replaced painter left up to 2048 paragraphs to the garbage collector, which does not see their native size.
* A playback frame repaints only the tiles whose playing events or drawn playhead it changes. With the theme's palette, whose playhead has no width, a tile repaints only when a note starts or ends on it. On a 200-bar tune at 60 frames a second, the tiles painted a frame fell from 3.98 to 0.03.
* A tile with many tints or selected items paints faster, because it finds their ink in one walk of its drawables.
* A tie whose next event in its own voice has no head of its tone lands on that tone in another voice of its staff. `SheetView` draws the tie into that voice, `ScorePlayer` and `scoreToMidi` play the two notes as one, and `scoreFromMusicXml` keeps such a tie, from `khuur_score_model` 0.7.0 and `khuur_score_layout` 0.7.0. A saved tie that had no head in its own voice may now show and play into another voice.
* After every edit, a tie in the music the edit wrote keeps its mark only while it lands where it did, from `khuur_score_model` 0.7.0. So a tie into another voice goes when the head it lands on is removed or given another tone, and a tie to no note goes when an edit would make it land on a head.
* `scoreToMidi` exports a score whose play order holds no bar, where it threw a `RangeError`, from `khuur_score_model` 0.7.0.
* `scoreToMidi` writes a file that MIDI readers take at any tempo, from `khuur_score_model` 0.7.0.
* One chord's trill plays at most 1024 notes, from `khuur_score_model` 0.7.0.
* `scoreFromMusicXml` refuses a file of more than 200000 bars over its staves, from `khuur_score_model` 0.7.0.
* One `EnterNote` on a long score costs less, from `khuur_score_model` 0.7.0.
* Depends on `khuur_score_model` 0.7.0 and `khuur_score_layout` 0.7.0.

## 0.6.0
* **Breaking:** `Edit` gains `SetTremolo` and `RemoveGraces`, so an app that switches over every edit adds cases for them, from `khuur_score_model` 0.6.0.
* `SetTremolo(event, strokes)` sets the tremolo strokes through a chord's stem, and `RemoveGraces(event)` takes the grace notes off a chord, from `khuur_score_model` 0.6.0.
* `SheetView` prints "×3" over an end repeat that plays three times, and so on for more, from `khuur_score_layout` 0.6.0.
* Depends on `khuur_score_model` 0.6.0 and `khuur_score_layout` 0.6.0.

## 0.5.0
* **Breaking:** `Transposition.apply` takes an `Alterations` in place of a `KeySignature`, and `Transposition.diatonic` steps a note onto the accidental in force at its new line, so seven steps no longer keep an accidental, from `khuur_score_model` 0.5.0.
* `Transpose(selection, by, keys: true)` moves the key signatures of a transposed range with its notes.
* `ScorePlayer` and `scoreToMidi` sound a note that has no staccato, staccatissimo or tenuto and is not slurred for 0.99 of its length, as MuseScore 4 does, where they let it go after 0.9. Trills, mordents, turns and tremolos play without a gap between their notes, and a trill plays about 13 notes a second at any tempo, from `khuur_score_model` 0.5.0.
* A hairpin arrives at the next dynamic only when that dynamic lies the way it moves, as in MuseScore 4.
* `ScorePlayer.play` starts sooner on a score with many slurs, because the compile no longer scans every slur for every chord.
* `ScorePlayer.play` starts sooner on a long score with runs of measure repeats, from `khuur_score_model` 0.5.0.
* `SheetView` squeezes a bar that is wider than the view into the view, unless one mark, or one note with the part names and the heads before it, is wider than the view. Before, the bar ran past the right edge and its last notes and barline were cut off. Narrow views cut off bars in many scores. A slur keeps clear of a high note, a stem or a beam near its ends, from `khuur_score_layout` 0.5.0.
* The sheet spaces notes by MuseScore 4's ratio of 1.5, so short notes take less room, from `khuur_score_layout` 0.5.0.
* `ScorePlayer` and `scoreToMidi` play a glissando as chromatic steps, and MusicXML import reads a slide as a glissando, from `khuur_score_model` 0.5.0. Only the note a line starts on glides.
* **Breaking:** `Glissando` names the notes it joins, from `khuur_score_model` 0.5.0. `SheetView` draws the line from the head it starts on to the head it ends on, where it ran between the middles of the two chords, from `khuur_score_layout` 0.5.0. Two lines from one chord no longer draw on top of each other.
* **Breaking:** `MidiOutput` gains `expression`, which sets a channel's MIDI controller 11. The player sends it for each channel before its first note and wherever that channel's value changes, and again after a seek, a pause, a loop or a new score. A class that implements `MidiOutput` adds it.
* `SynthOutput` sends `expression` to FluidSynth as controller 11, so a held note swells and fades while it sounds. It needs `khuur_synth` 0.2.0.
* `scoreToMidi` writes the expression of a part that swells as controller 11, from `khuur_score_model` 0.5.0.
* `SetLetRing` sets or clears a let-ring tie on a note, from `khuur_score_model` 0.5.0.
* Depends on `khuur_score_model` 0.5.0, `khuur_score_layout` 0.5.0 and `khuur_synth` 0.2.0.

## 0.4.0
* **Breaking:** `Edit` is sealed and gains `SetMeasureRepeat`, so an app that switches over every edit adds a case for it.
* A bar can repeat the bar before it, or two bars can repeat the two before them, under a measure-repeat sign. `SetMeasureRepeat(measure, bars: 1)` puts a bar under the one-bar sign, `bars: 2` puts it and the bar after under the two-bar sign, and `bars: null` clears either, as one undo step. Its `staff` names one staff, and without it the sign goes on every staff. The covered bar's notes give way to a whole-bar rest. Writing a note into the bar clears its sign. `SetMeter` with `MeterContent.keepBars` keeps a sign that still stands. Where a meter change would break a sign, it first writes the repeated notes into the sign's bar, with their slurs and trill lines, so they go on sounding. The written-out notes play at the dynamic in force where they stand. The edit is refused where there are not enough bars before, where the bars differ in length, and over a layout break between the two bars of a two-bar sign.
* The sheet draws the one-bar sign centred in its bar and the two-bar sign over the barline between its bars with a 2 above it, in Bravura, and never breaks a system between those two bars. A bar under a sign is not folded into a multi-measure rest.
* Playback and MIDI export play a bar under a sign as the bars it repeats, on every pass through a repeat or an ending, each note as loud as the note it repeats and under its slur and trill line. A dynamic or hairpin written in the bars under signs takes over from where it stands, and a hairpin that ends on the barline before them does not. While a bar under a sign plays, the sheet highlights the whole bar, on both bars of a two-bar sign.
* JSON stores the sign as `measureRepeat` on a staff of a bar, and MusicXML reads and writes `<measure-style><measure-repeat>`. A file without them reads as before.
* MusicXML export writes, in each bar under a sign, the notes of the bar it repeats, as MusicXML asks, so another app that ignores the sign shows and plays them. They keep the beams and tuplets of that bar and the ties inside it, and leave its lyrics and slurs to it.
* Playback trills the notes a trill line is drawn over, so a score sounds the same after a MusicXML export and import. A trilled note trills on through its tie.
* A meter change keeps a slur, glissando or trill line on the note it starts and ends on. A split note no longer starts to trill halfway through.
* Tied notes sound as long as the one note they stand for, so a note that a meter change splits sounds as before. A staccato or tenuto on a split note keeps its length too.
* Inserting, deleting or changing the length of a note with ripple on, and changing a bar's length, keep a slur, glissando or trill line on the note it starts and ends on.

## 0.3.4
* An app opens a compressed `.mxl` file, the default export of MuseScore, Dorico, Sibelius and Finale, by passing its bytes to `scoreFromMusicXmlBytes`. The same call reads an uncompressed `.musicxml` file in UTF-8 or UTF-16. `scoreToMxl` writes `.mxl`. Both come from `khuur_score_model`.
* `SheetController.signatureAt` tells which clef, key signature, time signature or tempo mark a tap is on, as a `SignatureHit` that names the staff, the kind (`SignatureKind.clef`, `key`, `meter` or `tempo`) and the `ScorePoint` the sign takes effect from. So an app opens a chooser on a tap and runs `SetClef`, `SetKey`, `SetMeter` or `SetTempoMarks` there. A sign at the start of a system names that system's first bar, a courtesy sign at its end names the next system's first bar, a clef that changes inside a bar names its offset, and a tempo mark names its bar and `TempoMark.offset`, on its words, its note or its number. A tempo mark names the system's top staff, which it is drawn above. A note, a rest or a line drawn as near as the sign keeps the tap, the words of a tempo line are the line's, and `hitTest` answers as before.
* `keySignatureSteps(KeySignature, Clef)` gives the staff steps the sheet draws a key's sharps or flats on, counted as `Score.toneForStaffStep` counts them, so an app draws a key in its own widget as the sheet does.
* `timeSignatureRows(Meter)` gives the rows of glyphs the sheet draws a time signature in, each with the staff step it stands on: the common or cut time symbol on the middle line, else the numerator's `timeSig` digits over the unit's. So an app draws a meter in its own widget as the sheet does.

## 0.3.3
* An ornament can carry an accidental above and below its sign, and a turn, mordent or trill plays the upper and lower notes those accidentals give, where before it took both from the key. MusicXML import reads the `<accidental-mark>` that follows a sign, export writes it back, and the sheet draws it small over or under the sign. So the turn in bar 2 of Chopin's Nocturne Op. 9 No. 2 plays D♭ and B♮ in E♭ major.

## 0.3.2
* The playback highlight of a `SheetView` covers only the chord on the beat: its heads, accidentals and dots. It reached left over the chord's grace notes and right along its ties, so a note tied into the next bar lit a column across the barline.
* A `SheetView` lays out a score in about 12% less time, from the faster first layout of `khuur_score_layout` 0.3.2 and `khuur_score_model` 0.3.2. What it draws does not change.

## 0.3.1
* The playback highlight of a `SheetView` covers only the notes that are sounding when another staff holds a bar rest. On the bar's first beat it reached the middle of the bar and covered notes that had not started.
* MusicXML import reads a note that ends nested tuplets whatever order it lists their stops in, and gives a chord the duration of its first note. Debussy's String Quartet from OpenScore and a Sibelius export of Schubert's *Der Lindenbaum* were refused before.

## 0.3.0
* **Breaking:** The two pure-Dart packages are renamed `khuur_score_model` and `khuur_score_layout`, the names they get on pub.dev. An app that imports only `package:khuur_sheet_music/khuur_sheet_music.dart` changes nothing. An app or package that imports them directly changes its imports:

  | Before | Now |
  |---|---|
  | `package:score_model/score_model.dart` | `package:khuur_score_model/khuur_score_model.dart` |
  | `package:score_layout/score_layout.dart` | `package:khuur_score_layout/khuur_score_layout.dart` |

* The library depends on `khuur_score_model` and `khuur_score_layout` by version, and all three packages are on pub.dev. An app adds the library with `flutter pub add`, where before it depended on the repository through git.
* Every public member of the three packages has a doc comment, and the `public_member_api_docs` lint is on in each. Some existing comments were wrong and are corrected, among them `Jump.text`, `ScoreContext.octaveShift` and `EditSession.select`.
* The documentation moves to a site, https://tseku210.github.io/khuur_sheet_music/, with a tutorial, how-to guides, explanations of the design, and reference pages. The README is now a short front page.
* The library compiles and runs on the web, with dart2js and dart2wasm, where before `flutter build web` failed with "Dart library 'dart:ffi' is not available on this platform". It needs `khuur_synth` 0.1.1, which no longer imports `dart:ffi` on the web. There, as on macOS, `ScorePlayer.play` with the default output fails with `SynthUnavailable`, and a `MidiOutput` of the app's own plays.
* The README, the docs site and the pub.dev page show pictures of sheets that the library drew. `example/tool/render_docs_images.dart` draws them from the code on each page, in the light and the dark theme.

## 0.2.1
* `SheetController.ensureVisible` takes a `staff`. In a system taller than the view it scrolls until that staff is in view, with the room up to halfway to the staves next to it, where it showed the top of the system. A view too short for that room gets the lines of the staff at its middle. A system that fits the view is shown whole, as before.
* `SheetView.playbackStaff` names the staff a view that follows playback keeps in view the same way.
* `SystemLayout.bandOf` in `score_layout` gives the share of a system's height that is a staff's.

## 0.2.0
* **Breaking:** `ScorePlayer` plays through FluidSynth from `khuur_synth` on Android and iOS, in place of `flutter_midi_pro`, which played through Apple's sampler on iOS. The package no longer depends on `flutter_midi_pro`. On macOS, Linux, Windows and the web the future of `play` fails with `SynthUnavailable`, and the example app runs on Android and iOS only.
* **Breaking:** `SynthOutput` replaces `FlutterMidiOutput`, and `khuur_synth`'s `Reverb` replaces `MidiReverb`. `Reverb` takes FluidSynth's numbers on both platforms. `SynthOutput.gain` runs from 0 to 10 and is `SynthOutput.defaultGain`, 0.8, unless given, at which the GeneralUser GS piano measures about -24 LUFS. `SynthOutput.reverb` can change between plays.

  | Before | Now |
  |---|---|
  | `FlutterMidiOutput(reverb: ..., gain: ...)` | `SynthOutput(reverb: ..., gain: ...)` |
  | `MidiReverb(roomSize: 0.5, level: 0.3)` | `Reverb(roomSize: 0.5, level: 0.3)`, in FluidSynth's numbers |
  | `gain` from 0 to 4, 1 unless given | `gain` from 0 to 10, 0.8 unless given |

* **Breaking:** The SoundFont types are `khuur_synth`'s, which the package exports. `AssetSoundFont.path` is now `AssetSoundFont.key`.
* **Breaking:** `MidiOutput` has a new `rest`. The player calls it when no note comes before the next `program`, which is when the score ends, the player stops or a play fails, and not on a pause. An output of your own implements it, and may do nothing there.
* Each `SynthOutput` is a synthesizer of its own, so two outputs no longer share a reverb or a gain. An output opens the device's audio as each play starts and closes it once the notes have rung out after `rest`.
* The package exports `khuur_synth`'s `AudioSessionPolicy`, so an app sets how a `SynthOutput`'s synth sets the iOS audio session, `playAndRecord` among them, without depending on `khuur_synth` itself.
* A note's cents sound through the key's own tuning, so two notes on one channel bend apart. A preset that a SoundFont lacks leaves its part silent and the other parts play.

## 0.1.0
* `ScorePlayer.instrumentSoundFonts` can change between plays, so an app can play from a SoundFont it downloaded once the download ends. A new map holds from the next `play`.
* **Breaking:** The package uses `package:material_ui` in place of `package:flutter/material.dart`, which Flutter 3.50 deprecates. `SheetPalette.of` reads the `Theme` of `material_ui`. An app that still builds its `MaterialApp` from `flutter/material.dart` gives the sheet no theme, and the sheet draws in the light default colours. Move the app to `material_ui` to keep the sheet in its colours and in dark mode.
* **Breaking:** The package is renamed `khuur_sheet_music`. Name it so in `pubspec.yaml` and import `package:khuur_sheet_music/khuur_sheet_music.dart`. Its assets are under `packages/khuur_sheet_music/`.
* **Breaking:** The library is rewritten on an immutable score model. `SheetView` shows a `Score` and replaces `SimpleSheetMusic`. `ScorePlayer` replaces `MidiPlayer` and the playback methods of `SimpleSheetMusicState`. The old engine and every type it exported are deleted. The README shows the new API, and this table names what replaces each old name.

  | Before | Now |
  |---|---|
  | `SimpleSheetMusic(measures, width, height, ...)` | `SheetView(score: ...)`, sized by constraints, scrolling |
  | `Measure([...], isNewLine:)` | A `Score` built with `Score.blank` and edits, or loaded with `scoreFromJson`. `isNewLine` becomes `SetBreak(id, LayoutBreak.system)` |
  | `Clef.treble()`, `KeySignature.dMajor()`, `TimeSignature.fourFour()` | `SetClef`, `SetKey`, `SetMeter`, or `Score.blank(key:, meter:)` |
  | `initialClefType` | `PartTemplate.clefs`, or the `clef` of the part's `Instrument` |
  | `initialKeySignatureType`, `initialTimeSignatureType` | `Score.blank(key:, meter:)`. The meter is 4/4 unless given, where it was 2/4 |
  | `ClefType` | `Clef`, as in `Clef.treble`. `Clef` is now the enum of clefs |
  | `KeySignature.dMajor()` and the other keys by name | `KeySignature(2, KeyMode.major)`. The number counts sharps, and flats below zero. Only `KeySignature.cMajor` has a name |
  | `TimeSignatureType` | `Meter`, as in `Meter.fourFour` or `Meter.simple(5, 4)` |
  | `Note(Pitch.a4, ...)`, `ChordNote`, `Rest` | `EnterNote`, `AddToChord`, `EnterRest` |
  | `Pitch.a4`, a value of an enum | `Pitch(Step.a, 4)` or `Pitch.parse('A4')`. `Pitch` is now a class, and it holds the pitch that sounds |
  | `Accidental` | `Alter`, the third argument of `Pitch`, as in `Pitch(Step.f, 4, Alter.sharp)`. Write it also for a note that the key signature sharpens or flattens. The sheet prints the sign where the key and the bar call for one, and `SetAccidental` overrides that for a note |
  | `NoteDuration`, `RestType` | `NoteValue`, as in `NoteValue.quarter` or `NoteValue(DurationBase.sixtyFourth)` |
  | `ChordNotePart` | Nothing by that name. `EnterNote` writes the first note of a chord, and `AddToChord(event:, tone:)` adds each further `Pitch` |
  | `GlobalKey<SimpleSheetMusicState>` with `playMidi`, `pauseMidi`, `stopMidi`, `setTempo(int)` | `ScorePlayer.play`, `pause`, `resume`, `stop`, `tempoScale`, `status` |
  | `setTempo(bpm)`, in beats per minute | `tempoScale`, a ratio of the written tempo, where 1 plays as written. Divide the beats per minute by the tempo the score is marked with, as in `tempoScale = 90 / 120` |
  | `tempo` | The score holds its tempo. Pass `Score.blank(tempo: Tempo(120))`, or change the marks of a bar with `SetTempoMarks`. The tempo is 100 unless given, where it was 120 |
  | `highlightColor` | `SheetPalette.playback`, a `SheetHighlight` whose `ink` is that colour |
  | `lineColor` | `SheetPalette.staffLines` for the staff lines. `SheetPalette.inks` colours the barlines and the ledger lines, under `InkRole.barline` and `InkRole.ledgerLine` |
  | `onTap(symbol, offset)` | `onTap(SheetHit)` |
  | `FontType` | `EngravingStyle.font` (`SmuflFont`) |
  | `MidiPlayer`, `MidiPlayerStatus` | `ScorePlayer`, `PlayerStatus` |
  | `MidiPlayerStatus.stopped` | `PlayerStatus.idle`. `PlayerStatus.loading` is new |
  | `MidiPlayer.isPlaying` | `status.value == PlayerStatus.playing`. `status` is now a `ValueListenable` |
  | `MidiPlayer.highlightedSymbolId` | `position.value?.playing`, the `EventRef`s that play now, rests too. `SheetView(playback: player.position)` marks them with one column down the system |
  | `MidiPlayer.loadMeasures` | Nothing. `play(score)` takes the score each time |
  | `MidiPlayer.jumpToMeasure(index)` | Nothing that seeks. `play(score, startAt: ScorePoint(score.measures[index].id, Moment.zero))` starts at that bar |
  | `SoundFont`, `AssetSoundFont`, `FileSoundFont` | Unchanged |
  | Per-symbol `color` | `SheetView.tints` |
  | Per-symbol `margin` | Nothing for one symbol. `EngravingStyle.spacing`, a `SpacingPolicy`, sets the spacing of the whole score |
  | The `debug` parameter, and the `GlyphMetadata`, `GlyphPaths` and `MeasureMetrics` exports | Deleted with nothing in their place |

* The library exports `Glyph` and the functions that pick the glyph of a model value, `noteGlyph`, `restGlyph`, `accidentalGlyph`, `dynamicGlyph`, `bowingGlyph` and `fingeringGlyphs`, so an app's own widgets draw a value with the sheet's glyph. `SmuflFont.flutterFamily` is the family to draw them in.
* A rippled edit no longer leaves two clef changes at one time or directions out of time order. `scoreFromJson` refused such a score, so an app that saved it could not load it again. Directions keep their order. One that stays on rests a push takes up never falls behind a direction before it, and takes that one's time instead, so the dynamic in force after the edit is the one that was. Of the clef changes a pull brings to one time, the last stays. A clef change that stays on rests a push takes up is dropped when a note or a clef change the push moves lands at or after it, so moved notes keep the clef they were written in. A clef change that repeats the clef already in force is dropped.
* A tempo mark prints its note for a breve and for a value shorter than a sixteenth, where it printed its words and number alone.
* A rippled edit that moves a rest by whole bars onto another rest of its length no longer leaves two rests with one id. `scoreFromJson` refused such a score, so an app that saved it could not load it again.
* `Ripple.staff` is a ripple that moves only the staff that holds the edit, all its voices together. `EnterNote`, `EnterRest`, `SetValue` and `Erase` take it where they take `Ripple.part`, so one hand of a piano part is edited like a line of text and the other hand stays as it was. When a push adds bars, the other staves rest in them.
* **Breaking:** The package no longer bundles a SoundFont. The 261 MB `touhou.sf2` added that much to every app using the package, even with MIDI off. Pass `AssetSoundFont(...)` or `FileSoundFont(...)` to `ScorePlayer` instead. This replaces `enableMidi`, `soundFontType` and `customSoundFontPath`. `SoundFontType` is removed.
* `ScorePlayer` takes `instrumentSoundFonts`, a map from `Instrument.key` to a `SoundFont`, so that each part can play from a SoundFont of its own. A part whose instrument is not in the map plays from `soundFont`, as before. The player loads each SoundFont once, when the first `play` that needs it starts.
* **Breaking:** A `MidiOutput` holds several SoundFonts at once. `program`, `noteOn` and `noteOff` take the `soundFont` they play from, and each SoundFont has its own 16 channels. `allNotesOff` and `dispose` act on every SoundFont the output loaded. An app with its own `MidiOutput` adds the `soundFont` parameter to these three methods.
* `AssetSoundFont` and `FileSoundFont` are equal when their paths are.
* **Breaking:** The package no longer bundles Petaluma, or any font as SVG. It draws music with `fonts/Bravura.otf`.
* Replace the unmaintained `flutter_midi` with `flutter_midi_pro` 4.x. `flutter_midi` used the removed v1 Android plugin API and no longer builds on current Flutter.
* Require Dart 3.13 and Flutter 3.47 or later. The floors were Dart 3.6 and Flutter 3.27.
* Remove the `svg_path_parser` and `uuid` dependencies, the unused `async` and the discontinued `golden_toolkit`. `xml` stays. The `score_model` package depends on it to read and write MusicXML. It now needs `xml` 7.1 or later, where 6.5 was enough.
