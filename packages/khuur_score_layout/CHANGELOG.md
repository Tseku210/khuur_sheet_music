## 0.10.0
* The graces after a chord (`ChordEvent.gracesAfter`) are drawn right of it, past its dots and flag, with the beams, slashes and accidentals of those before it. Their slur is the mirror image of the one before: it starts just right of the chord's head and ends under the last grace. Spacing makes room for them, and a beam over the chord and the next one stays clear of them. `ChordPlan.gracesAfter` gives them.
* `SheetHit` gains `side`, the side of the note at its time that the tap is on: `GraceSide.after` right of the middle of the head, else `GraceSide.before`. The time alone cannot tell, because a tap near a note has the note's onset. `AddGrace` can take it.
* Depends on `khuur_score_model` 0.9.0.

## 0.9.0
* Grace notes of an eighth or shorter that stand next to each other share one beam, as MuseScore 4 beams them. The beam has as many lines as the graces have flags, joined and hooked by the rule of a normal beam, and is drawn at the grace scale, never snapped to the staff lines. A quarter or longer grace breaks the group. A grace outside a group keeps its flag. Before, every grace had its own flag.
* In a beamed group only the first grace can have a slash, and only when it is an acciaccatura. The slash crosses its stem and the beam near the stem's tip, slanted from MuseScore 4's 40 degrees by half the beam's slant. It reaches from under the beam to over it and stops short of the next stem, so it is steeper where the graces stand close. A lone acciaccatura keeps its slash through the stem and flag, and an appoggiatura has none.
* A chord with grace notes has a slur below, as an engraver adds one, shaped as LilyPond engraves an acciaccatura's. It starts under the first grace's head, a little right of its middle, and ends just left of the chord's lowest head, a little below the head's middle, or just left of the chord's down stem, accidentals or ledger lines. It never runs under the head. It is a shallow arc bent along the line between its ends, at most 0.35 of a space off it, and kept between them. Where it would touch the graces between, its end goes lower until it passes under them. Before three graces or more its arc gets deeper instead, by up to two and a half spaces, when that lets its end stay higher, so it dips under a low grace in the middle of the group and still ends beside the chord's head. To a chord higher than its first grace it rises no more than the pitch does. It stays a fifth of a space clear of the graces' stems, flags, slashes and beams, so from a grace under its chord it passes under the grace's flag and does not climb through it. Where it would start on a ledger line under its grace, it starts under that line. The score stores nothing for it. It is left out when the only grace is tied to the chord, where the tie joins them already. A written slur that starts on the chord is drawn as well, and starts where it did.
* On a staff with two or more voices the graces of a voice that stems down have their stems down, with the flag, the slash and the beam under the heads, and their slur and their ties curve above. `ChordPlan.graceStem` gives the side. The graces of a voice that stems up keep their stems up and their slur below, as do all graces on a staff with one voice. Before, every grace stemmed up, so the graces of a lower voice stood in those of the upper voice.
* A tie that lands on a chord with grace notes stops before the graces, at the height of the head it is tied to, and the grace slur then leads from the graces into the chord. Spacing keeps a tie inside one bar at least a let-ring tie long, and a tie that arrives at a system start keeps its stub of that length. Before, the tie ran on to the chord's head, through the grace's head or along its slur.
* A beam stays a tenth of a space clear of the grace notes under it, which are those of every chord of its group after the first, with their slur. The stems beside such a grace get longer for it: a beam under its chords goes lower for a low grace, and a beam over them higher for a high one. A beam whose graces are already clear stays where it was. Before, a grace far from its chord stood in the beam.
* Grace notes stand half a space clear of each other, where they stood three tenths of one. They stay half a space clear of their chord, about as far as LilyPond and MuseScore 4 place them, when the first grace is within a fourth of the chord. Graces whose first is further from the chord in pitch stand further left: a space for each space of pitch past the fourth, at most two spaces, which an octave reaches. Their slur then has about as much room across as it climbs or falls, so it slants at about 45 degrees and ends against the chord's head, where in half a space it would stand upright beside the grace's flag. Under graces that stem down, in a lower voice, the slur is shorter and so steeper, at most about 60 degrees. Graces after the first count toward that room, so a group that is already wide enough stays where it was. From a grace more than an octave under its chord the slur keeps that slant and ends under the chord.
* A grace's beam, slash and slur are owned by the chord's `EventRef` like the rest of the grace, so a tap on them gives the chord. The chord's reach covers them, so spacing leaves room for them.

## 0.8.0
* A slur in voice one, or in no voice, follows the stems under it, as MuseScore 4 places it. It is below, at the heads, when the stem of every chord under it points up. It is above when one points down, and when two or more voices have a chord under it in one bar. Before, it was above whatever its stems did, so a slur over stems-up notes in a staff's only voice moves under them. A slur in voice two or four stays below, and one in voice three stays above.
* A slur that crosses a barline takes one side from the stems of all its bars. An edit that turns a stem in one bar moves the slur in every bar it crosses, and an updated `SheetLayout` equals a fresh one.
* A slur that names its side in `Slur.above`, from `khuur_score_model` 0.8.0, is drawn on that side whatever its voice and its stems.
* A bar reserves room for the ink of a slur's ends. Before, a slur under its notes in a font whose slur is over three staff spaces thick drew outside its system.
* Depends on `khuur_score_model` 0.8.0.

## 0.7.0
* A tie into another voice of its staff is drawn as one curve to that voice's head, as `khuur_score_model` 0.7.0 lands it there. A saved tie that had no head in its own voice drew as a short tie, and may now draw into another voice.
* Depends on `khuur_score_model` 0.7.0.

## 0.6.0
* An end repeat that plays more than twice prints its count, "×3" for three times, above the top staff at the end of its bar, in the navigation text style. A repeat that plays twice prints nothing, as before.
* Depends on `khuur_score_model` 0.6.0.

## 0.5.0
* A slur is fitted over everything under it along its whole length, as MuseScore 4 does, where it was lifted only until the middle half of its curve cleared the notes. A high note, a stem or a beam near either end no longer cuts through it.
* A system whose bars are wider than the sheet is squeezed to the sheet's width, as MuseScore 4 squeezes a system to fit. It first gives up the clear space between notes, and then scales its bars down until notes may collide. A bar runs past the sheet's right edge only when its widest mark, or its widest note with the part names and brace, the clef, signatures and barlines before it, is wider than the sheet. Every gap shrinks by one factor, so the notes stay in time order. Systems that fit are laid out as before.
* A mark that would pass the end of a squeezed bar moves left to end there, and so do a tuplet number and the start of a line. A beam hook between stems closer than the hook is long stops at the stem it points to.
* `SpacingPolicy.ratio` defaults to 1.5, MuseScore 4's spacing ratio, where it was 1.41. A note twice as long gets 1.5 times the space, so a bar of sixteenths is about 3 staff spaces narrower and a half note 0.3 wider. Most layouts change. An app that wants the old spacing passes `SpacingPolicy(ratio: 1.41)`.
* A glissando is drawn from the head it starts on to the head it ends on, in any voice of its staff, where it ran between the middles of the two chords. Two lines from one chord no longer draw on top of each other.
* A slur, or a glissando that names no note there, whose last end lies in a gap of its voice, under an event that voice one has held through any ties and barlines since before its first event, is drawn to the chord another voice starts there, when there is one. A glissando is also drawn there when voice one's event starts with its first event. It ran back to voice one's event. A slur whose `Slur.endVoice` is set is drawn to that voice's chord when that voice has a chord there.
* A glissando that `AddSpanner` adds from a note and that would end on a rest is drawn to the first chord a voice of its staff starts there, in voice order from voice one, as `AddSpanner` names that note. A line into a chord is drawn to the note chosen by staff line.
* A let-ring grace tie draws as a short tie even when a head of its tone follows.
* Depends on `khuur_score_model` 0.5.0, whose `Transposition` and `Glissando` changed.

## 0.4.0
* A bar under a measure-repeat sign draws `Glyph.repeat1Bar` centred in it, or `Glyph.repeat2Bars` over the barline between the two bars of a two-bar sign with a 2 above it in `timeSig` digits at a rest run's count height, in place of its whole-bar rest. The bar reaches the sign's width, so a pressed bar still holds it.
* `SheetLayout.playingIn` gives the width of the whole bar while a staff under a sign plays, on both bars of a two-bar sign, where the second bar had no column.
* Line breaking never ends a system between the two bars of a two-bar sign. A bar under a sign does not fold into a multi-measure rest.
* Depends on `khuur_score_model` 0.4.0, which holds the signs.

## 0.3.4
* `SheetLayout.signatureAt` and `SystemLayout.signatureAt` give the clef, key signature, time signature or tempo mark drawn nearest a point within a reach, as a `SignatureHit` of its staff, its `SignatureKind` and the `ScorePoint` it takes effect from. A tempo mark is `SignatureKind.tempo` at its bar and offset, as one box over its words, note and number, on the system's top staff. A note, an event or a spanner drawn at least as near wins, a tempo line's words stay the line's, and `hitTest` does not change. `SystemLayout.signatures` holds each sign's box as a `PlacedSignature`. What the sheet draws does not change.
* `keySignatureSteps` is exported. It gives the staff steps of a key's accidentals under a clef, in printing order.
* `timeSignatureRows` gives the rows of glyphs a meter is drawn in, each on its staff step, which the sheet's own time signatures now draw from.

## 0.3.3
* `ChordEvent.ornamentAbove` and `ornamentBelow` draw as small accidentals over and under the ornament's sign, centred on it. Above the staff the one below sits between the sign and the note. Below the staff the order flips.
* Depends on `khuur_score_model` 0.3.3, which holds those accidentals.

## 0.3.2
* `SheetLayout.playingIn` builds the column from the playing chords' heads, accidentals and dots, and from rests. It took the whole of what each event draws, so a grace note widened it to the left, and a tie or a mark widened it to the right, past the barline when the tie crossed it. Ledger lines, stems and flags are left out too.
* A first layout takes about 12% less time on the layout benchmark's 500-bar and 2000-bar scores, and an update after an edit about 4 to 9% less. Lyric rows and system plans no longer store records that hold records or lists, which compiled code checks with a slow type test on each store. The layout does not change.

## 0.3.1
* `SheetLayout.playingIn` takes the column's width from the playing events other than a `MeasureRest`, which is centred in its bar and not drawn at its onset. On a downbeat where one staff plays a note and another holds a bar rest, the column reached the bar's middle and covered notes that had not started. A bar rest still gives the column its width when nothing else started with it.

## 0.3.0
* First release on pub.dev. Earlier versions were part of [`khuur_sheet_music`](https://github.com/Tseku210/khuur_sheet_music), as `score_layout`. Its CHANGELOG lists their changes.
* Every public member has a doc comment, so the API reference covers the whole package. The `public_member_api_docs` lint keeps it that way.
