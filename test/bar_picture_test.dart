import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:khuur_score_layout/khuur_score_layout.dart';
import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:khuur_sheet_music/src/painting.dart';
import 'package:khuur_sheet_music/src/paragraph_measurer.dart';

import '../packages/khuur_score_layout/test/support/bars.dart';
import 'support/draw.dart';
import 'support/glyph_gate.dart';

const double spacePx = 24;
const double margin = 1;

/// Wide enough that one system holds two of the bars below and that a
/// system of one of them stays ragged.
const double sheetWidth = 100;

const NoteValue dottedQuarter = NoteValue(DurationBase.quarter, dots: 1);
const NoteValue dottedEighth = NoteValue(DurationBase.eighth, dots: 1);

/// A one-bar, one-staff score.
Score oneBar(
  List<VoiceItem> one, {
  List<VoiceItem> two = const [],
  Clef clef = Clef.treble,
  int lines = 5,
  Instrument instrument = piano,
}) => scoreOf([
  [staffOf(one, two: two, clef: clef, lines: lines, instrument: instrument)],
]);

/// [score] with a slur over each span of its first bar in [spans].
Score slurredFrom(Score score, List<(Moment, Moment)> spans) => after(score, [
  for (final (first, last) in spans)
    AddSpanner(
      kind: const Slur(),
      staff: score.staves.first.id,
      first: ScorePoint(barId(0), first),
      last: ScorePoint(barId(0), last),
    ),
]);

/// One bar per concern the engine lays out, each a one-bar score that
/// fits one ragged system at stretch 1.
final Map<String, Score> bars = {
  'scale': oneBar([
    chordOf(1, 'C4', value: eighth),
    chordOf(2, 'D4', value: eighth),
    chordOf(3, 'E4', value: eighth),
    chordOf(4, 'F#4', value: eighth),
    chordOf(5, 'G4', value: eighth),
    chordOf(6, 'A4', value: eighth),
    chordOf(7, 'Bb4', value: eighth),
    chordOf(8, 'C5', value: eighth),
  ]),
  'chords': oneBar([
    chordOf(1, 'C#4 D#4 F#4', value: half),
    chordOf(2, 'Eb5 F5 Ab5', value: dottedQuarter),
    chordOf(3, 'G3 B3 D4', value: eighth, tremolo: 2),
  ]),
  'beams': oneBar([
    chordOf(1, 'G4', value: sixteenth, tremolo: 2),
    chordOf(2, 'A4', value: sixteenth),
    chordOf(3, 'B4', value: sixteenth),
    chordOf(4, 'C5', value: sixteenth),
    chordOf(5, 'D5', value: sixteenth),
    chordOf(6, 'E5', value: eighth),
    chordOf(7, 'F5', value: sixteenth),
    chordOf(8, 'E5', value: eighth),
    chordOf(9, 'D5', value: eighth),
    chordOf(10, 'C5', value: eighth),
    chordOf(11, 'B4', value: eighth),
  ]),
  'voices': oneBar(
    [
      chordOf(1, 'C5'),
      chordOf(2, 'D5', value: eighth),
      chordOf(3, 'E5', value: eighth),
      chordOf(4, 'F5', value: half),
    ],
    two: [
      chordOf(5, 'A4', value: half),
      chordOf(6, 'G4'),
      restOf(7, NoteValue.quarter),
    ],
  ),
  'graces': oneBar([
    chordOf(1, 'C5', graces: [graceOf(2, 'B4')]),
    chordOf(
      3,
      'D5',
      graces: [
        graceOf(4, 'C5', value: sixteenth),
        graceOf(5, 'B4'),
      ],
    ),
    chordOf(
      6,
      'E5',
      value: half,
      graces: [graceOf(7, 'D5', kind: GraceKind.appoggiatura)],
    ),
  ]),
  'grace_groups': oneBar([
    chordOf(1, 'G4', graces: [graceOf(2, 'F4')]),
    chordOf(
      3,
      'F4',
      graces: [
        graceOf(4, 'A4', kind: GraceKind.appoggiatura, value: sixteenth),
        graceOf(5, 'G4', kind: GraceKind.appoggiatura, value: sixteenth),
      ],
    ),
    chordOf(6, 'C5', graces: [graceOf(7, 'E5'), graceOf(8, 'D5')]),
    chordOf(
      9,
      'C#5',
      graces: [
        graceOf(10, 'B4'),
        graceOf(11, 'A4', value: NoteValue.quarter),
        graceOf(12, 'G4'),
        graceOf(13, 'A4'),
      ],
    ),
  ]),
  'grace_slurs': slurredFrom(
    oneBar([
      chordOf(1, 'E4', graces: [graceOf(2, 'D4')]),
      chordOf(3, 'F4'),
      chordOf(4, 'D5', graces: [graceOf(5, 'C5'), graceOf(6, 'B4')]),
      chordOf(7, 'C5'),
    ]),
    [(Moment.zero, at(1, 4)), (at(2, 4), at(3, 4))],
  ),
  // A piece as a player entered it: a lone acciaccatura before a stem-up
  // principal, then two beamed appoggiaturas before a stem-down one.
  'grace_entered': scoreOf([
    [
      staffOf([
        restOf(1, half),
        chordOf(2, 'A4', value: half, graces: [graceOf(3, 'D5')]),
      ]),
    ],
    [
      staffOf([
        restOf(4, half),
        chordOf(
          5,
          'B4',
          value: half,
          graces: [
            graceOf(6, 'F5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(7, 'C5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
      ]),
    ],
  ]),
  // The first line of LilyPond's grace note example: \acciaccatura d''8 c''4,
  // \appoggiatura e''8 d''4, \acciaccatura {g''16 f''} e''2.
  'grace_lilypond': oneBar([
    chordOf(1, 'C5', graces: [graceOf(2, 'D5')]),
    chordOf(3, 'D5', graces: [graceOf(4, 'E5', kind: GraceKind.appoggiatura)]),
    chordOf(
      5,
      'E5',
      value: half,
      graces: [
        graceOf(6, 'G5', value: sixteenth),
        graceOf(7, 'F5', value: sixteenth),
      ],
    ),
  ]),
  // Graces and principals above the staff and below it, so the slur meets
  // ledger lines.
  'grace_ledgers': oneBar([
    chordOf(1, 'B5', graces: [graceOf(2, 'D6')]),
    chordOf(
      3,
      'D6',
      graces: [
        graceOf(4, 'F6', value: sixteenth),
        graceOf(5, 'E6', value: sixteenth),
      ],
    ),
    chordOf(6, 'C6', stem: StemDirection.up, graces: [graceOf(7, 'E6')]),
    chordOf(8, 'A3', graces: [graceOf(9, 'C4')]),
  ]),
  'grace_ties': oneBar([
    chordOf(1, 'E4', graces: [graceOf(2, 'G4', letRing: true)]),
    chordOf(3, 'F4', graces: [graceOf(4, 'D4', tie: true), graceOf(5, 'D4')]),
    chordOf(6, 'C5', graces: [graceOf(7, 'C5', tie: true)]),
    chordOf(8, 'A4', graces: [graceOf(9, 'B4', tie: true), graceOf(10, 'A4')]),
  ]),
  'clusters': oneBar([
    chordOf(1, 'Cb4 C4 C#4', value: half),
    chordOf(2, 'C5 C#5 D5'),
    chordOf(3, 'Cb5 C5 C#5'),
  ]),
  'drums': oneBar(
    [
      hitOf(1, [snare]),
      hitOf(2, [bassDrum], value: eighth),
      hitOf(3, [sideStick], value: eighth),
      hitOf(4, [snare, bassDrum]),
      restOf(5, NoteValue.quarter),
    ],
    clef: Clef.percussion,
    lines: 1,
    instrument: drumKit,
  ),
  'rests': oneBar([
    restOf(1, dottedQuarter),
    restOf(2, eighth),
    chordOf(3, 'C5', value: eighth),
    restOf(4, eighth),
    restOf(5, NoteValue.quarter),
  ]),
  'dots': oneBar([
    chordOf(1, 'G4', value: dottedEighth),
    restOf(2, sixteenth),
    chordOf(3, 'F4', value: dottedEighth),
    restOf(4, sixteenth),
    chordOf(5, 'A4 C5', value: dottedQuarter),
    restOf(6, eighth),
  ]),
  'tremolo': oneBar([chordOf(1, 'C5', value: whole, tremolo: 3)]),
  'clef_change': after(
    scoreOf([
      [
        staffOf([
          chordOf(1, 'G4', value: half),
          chordOf(2, 'F#4'),
          chordOf(3, 'A4'),
        ]),
      ],
    ]),
    [
      SetClef(
        staff: staffId(0),
        at: ScorePoint(barId(0), at(1, 2)),
        clef: Clef.alto,
      ),
      SetClef(
        staff: staffId(0),
        at: ScorePoint(barId(0), at(3, 4)),
        clef: Clef.bass,
      ),
    ],
  ),
};

/// A one-staff score of [bars], each the voice-one items of one bar.
Score barsOf(
  List<List<VoiceItem>> bars, {
  KeySignature key = KeySignature.cMajor,
}) => scoreOf([
  for (final bar in bars) [staffOf(bar)],
], key: key);

/// [chord] with [marks].
ChordEvent marked(ChordEvent chord, Set<Articulation> marks) =>
    chord.copyWith(articulations: marks);

/// [score] with a slur over each span of [spans], each in one bar.
Score slurredIn(Score score, List<(int, Moment, Moment)> spans) =>
    after(score, [
      for (final (bar, first, last) in spans)
        AddSpanner(
          kind: const Slur(),
          staff: staffId(0),
          first: ScorePoint(barId(bar), first),
          last: ScorePoint(barId(bar), last),
        ),
    ]);

/// [score] with the first note of each event of [events], a bar and an id,
/// tied to the next.
Score tiedIn(Score score, List<(int, int)> events) => after(score, [
  for (final (bar, id) in events)
    SetTie(NoteRef(eventRef(id, bar: bar), NoteId(id * 10)), tied: true),
]);

/// [score] with the dynamics of [marks], a bar each.
Score withDynamics(Score score, Map<int, List<DynamicMark>> marks) =>
    after(score, [
      for (final MapEntry(key: bar, value: directions) in marks.entries)
        SetDirections(
          staff: staffId(0),
          measure: barId(bar),
          directions: Seq(directions),
        ),
    ]);

/// [score] with a system break before each bar of [bars].
Score brokenBefore(Score score, List<int> bars) => after(score, [
  for (final bar in bars) SetBreak(barId(bar), LayoutBreak.system),
]);

/// Sixteen sixteenths, each after an acciaccatura, A5 before the even ones
/// and F4 before the odd ones, with ids from [id].
List<VoiceItem> gracedSixteenths(int id) => [
  for (final (i, name) in [
    'C5', 'D5', 'E5', 'F5', 'G5', 'F5', 'E5', 'D5', //
    'C5', 'B4', 'A4', 'G4', 'A4', 'B4', 'C5', 'D5',
  ].indexed)
    chordOf(
      id + 2 * i,
      name,
      value: sixteenth,
      graces: [graceOf(id + 2 * i + 1, i.isEven ? 'A5' : 'F4')],
    ),
];

/// Eight eighths, each after a grace a step above, with ids from [id].
List<VoiceItem> gracedEighths(int id) => [
  for (final (i, (name, grace)) in [
    ('G4', 'A4'), ('A4', 'B4'), ('B4', 'C5'), ('C5', 'D5'), //
    ('D5', 'E5'), ('C5', 'D5'), ('B4', 'C5'), ('A4', 'B4'),
  ].indexed)
    chordOf(
      id + 2 * i,
      name,
      value: eighth,
      graces: [graceOf(id + 2 * i + 1, grace)],
    ),
];

/// Edge cases of grace notes, each laid out at its width and drawn as all of
/// its systems. Each bar's comment says what it tries.
final Map<String, ({Score score, double width})> graceStress = {
  'grace_stress_1_intervals': (
    width: sheetWidth,
    score: barsOf([
      // Stem-up principal G4: unison, a step above, a step below, an octave
      // above.
      [
        chordOf(1, 'G4', graces: [graceOf(2, 'G4')]),
        chordOf(3, 'G4', graces: [graceOf(4, 'A4')]),
        chordOf(5, 'G4', graces: [graceOf(6, 'F4')]),
        chordOf(7, 'G4', graces: [graceOf(8, 'G5')]),
      ],
      // Stem-up principal G4: an octave below, two octaves below.
      [
        chordOf(9, 'G4', graces: [graceOf(10, 'G3')]),
        chordOf(11, 'G4', graces: [graceOf(12, 'G2')]),
        restOf(13, half),
      ],
      // Stem-down principal D5: unison, a step above, a step below, an
      // octave above.
      [
        chordOf(21, 'D5', graces: [graceOf(22, 'D5')]),
        chordOf(23, 'D5', graces: [graceOf(24, 'E5')]),
        chordOf(25, 'D5', graces: [graceOf(26, 'C5')]),
        chordOf(27, 'D5', graces: [graceOf(28, 'D6')]),
      ],
      // Stem-down principal D5: an octave below, two octaves below.
      [
        chordOf(29, 'D5', graces: [graceOf(30, 'D4')]),
        chordOf(31, 'D5', graces: [graceOf(32, 'D3')]),
        restOf(33, half),
      ],
      // Stem-up principal G4: a third, a fourth, a fifth and a sixth below,
      // where the slur starts to meet the grace's flag.
      [
        chordOf(41, 'G4', graces: [graceOf(42, 'E4')]),
        chordOf(43, 'G4', graces: [graceOf(44, 'D4')]),
        chordOf(45, 'G4', graces: [graceOf(46, 'C4')]),
        chordOf(47, 'G4', graces: [graceOf(48, 'B3')]),
      ],
      // Stem-down principal D5: the same intervals below.
      [
        chordOf(49, 'D5', graces: [graceOf(50, 'B4')]),
        chordOf(51, 'D5', graces: [graceOf(52, 'A4')]),
        chordOf(53, 'D5', graces: [graceOf(54, 'G4')]),
        chordOf(55, 'D5', graces: [graceOf(56, 'F4')]),
      ],
    ]),
  ),
  'grace_stress_2_kinds': (
    width: sheetWidth,
    score: barsOf([
      // Eighth graces: acciaccatura then appoggiatura, before a stem-down
      // principal and before a stem-up one.
      [
        chordOf(1, 'C5', graces: [graceOf(2, 'D5')]),
        chordOf(
          3,
          'C5',
          graces: [graceOf(4, 'D5', kind: GraceKind.appoggiatura)],
        ),
        chordOf(5, 'A4', graces: [graceOf(6, 'B4')]),
        chordOf(
          7,
          'A4',
          graces: [graceOf(8, 'B4', kind: GraceKind.appoggiatura)],
        ),
      ],
      // A quarter appoggiatura, a sixteenth acciaccatura, a sixteenth
      // appoggiatura and a quarter acciaccatura.
      [
        chordOf(
          9,
          'C5',
          graces: [
            graceOf(
              10,
              'D5',
              kind: GraceKind.appoggiatura,
              value: NoteValue.quarter,
            ),
          ],
        ),
        chordOf(11, 'C5', graces: [graceOf(12, 'D5', value: sixteenth)]),
        chordOf(
          13,
          'A4',
          graces: [
            graceOf(14, 'B4', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
        chordOf(
          15,
          'A4',
          graces: [graceOf(16, 'B4', value: NoteValue.quarter)],
        ),
      ],
    ]),
  ),
  'grace_stress_3_groups': (
    width: sheetWidth,
    score: barsOf([
      [
        // Two sixteenth appoggiaturas, ascending.
        chordOf(
          1,
          'G5',
          graces: [
            graceOf(2, 'E5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(3, 'F5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
        // Three, descending.
        chordOf(
          4,
          'E5',
          graces: [
            graceOf(5, 'A5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(6, 'G5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(7, 'F5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
        // Four, zigzag.
        chordOf(
          8,
          'E5',
          graces: [
            graceOf(9, 'C5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(10, 'E5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(11, 'D5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(12, 'F5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
        // A low grace in the middle (known limit: the slur drops).
        chordOf(
          13,
          'C5',
          graces: [
            graceOf(14, 'D5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(15, 'G4', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(16, 'D5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
      ],
      [
        // Four thirty-second acciaccaturas.
        chordOf(
          17,
          'F5',
          graces: [
            graceOf(18, 'B4', value: NoteValue.thirtySecond),
            graceOf(19, 'C5', value: NoteValue.thirtySecond),
            graceOf(20, 'D5', value: NoteValue.thirtySecond),
            graceOf(21, 'E5', value: NoteValue.thirtySecond),
          ],
        ),
        // An eighth then a sixteenth, one group.
        chordOf(
          22,
          'B4',
          graces: [
            graceOf(23, 'D5'),
            graceOf(24, 'C5', value: sixteenth),
          ],
        ),
        // A quarter grace breaks the group: sixteenth, quarter, sixteenth,
        // sixteenth.
        chordOf(
          25,
          'B4',
          graces: [
            graceOf(26, 'D5', value: sixteenth),
            graceOf(27, 'C5', value: NoteValue.quarter),
            graceOf(28, 'D5', value: sixteenth),
            graceOf(29, 'C5', value: sixteenth),
          ],
        ),
        // A sixteenth acciaccatura group below a stem-up principal.
        chordOf(
          30,
          'G4',
          graces: [
            graceOf(31, 'E4', value: sixteenth),
            graceOf(32, 'F4', value: sixteenth),
          ],
        ),
      ],
      [
        // Acciaccatura groups before a stem-down and a stem-up principal.
        chordOf(
          33,
          'C5',
          graces: [
            graceOf(34, 'A4', value: sixteenth),
            graceOf(35, 'B4', value: sixteenth),
          ],
        ),
        chordOf(
          36,
          'A4',
          graces: [
            graceOf(37, 'C5', value: sixteenth),
            graceOf(38, 'B4', value: sixteenth),
          ],
        ),
        // Two eighth appoggiaturas, one beam.
        chordOf(
          39,
          'E4',
          graces: [
            graceOf(40, 'F4', kind: GraceKind.appoggiatura),
            graceOf(41, 'G4', kind: GraceKind.appoggiatura),
          ],
        ),
        // A run of five sixteenths.
        chordOf(
          42,
          'F4',
          graces: [
            for (final (i, name) in ['G4', 'A4', 'B4', 'C5', 'D5'].indexed)
              graceOf(43 + i, name, value: sixteenth),
          ],
        ),
      ],
    ]),
  ),
  'grace_stress_4_accidentals': (
    width: sheetWidth,
    score: barsOf([
      [
        // A sharp on the grace.
        chordOf(1, 'G5', graces: [graceOf(2, 'F#5')]),
        // A flat on the principal.
        chordOf(3, 'Bb4', graces: [graceOf(4, 'C5')]),
        // Both.
        chordOf(5, 'Bb4', graces: [graceOf(6, 'C#5')]),
        // A natural on a grace inside a beamed group.
        chordOf(
          7,
          'D5',
          graces: [
            graceOf(8, 'F#5', value: sixteenth),
            graceOf(9, 'F5', value: sixteenth),
            graceOf(10, 'E5', value: sixteenth),
          ],
        ),
      ],
      [
        // Sharps on both, stem down.
        chordOf(11, 'C#5', graces: [graceOf(12, 'D#5')]),
        // A flat on a stem-up principal.
        chordOf(13, 'Eb4', graces: [graceOf(14, 'F4')]),
        // Sharps inside a group before a sharp principal.
        chordOf(
          15,
          'F#4',
          graces: [
            graceOf(16, 'G#4', value: sixteenth),
            graceOf(17, 'A#4', value: sixteenth),
          ],
        ),
        // Flats inside a group.
        chordOf(
          18,
          'G4',
          graces: [
            graceOf(19, 'Ab4', value: sixteenth),
            graceOf(20, 'Gb4', value: sixteenth),
          ],
        ),
      ],
    ]),
  ),
  'grace_stress_4_bflat': (
    width: sheetWidth,
    score: barsOf(key: const KeySignature(-2), [
      [
        // B flat major, as the Mongolian score: a grace before the first
        // note, right after the key and the meter.
        chordOf(1, 'Bb4', graces: [graceOf(2, 'C5')]),
        // A natural on the grace.
        chordOf(3, 'C5', graces: [graceOf(4, 'B4')]),
        // Two appoggiaturas from the key, no accidentals.
        chordOf(
          5,
          'Eb5',
          graces: [
            graceOf(6, 'F5', kind: GraceKind.appoggiatura, value: sixteenth),
            graceOf(7, 'D5', kind: GraceKind.appoggiatura, value: sixteenth),
          ],
        ),
        chordOf(8, 'D5', graces: [graceOf(9, 'Eb5')]),
      ],
      [
        // A turn of three acciaccaturas.
        chordOf(
          10,
          'A4',
          graces: [
            graceOf(11, 'Bb4', value: sixteenth),
            graceOf(12, 'C5', value: sixteenth),
            graceOf(13, 'Bb4', value: sixteenth),
          ],
        ),
        chordOf(14, 'F4', graces: [graceOf(15, 'G4')]),
        // A natural on the grace before a half.
        chordOf(16, 'F4', value: half, graces: [graceOf(17, 'E4')]),
      ],
    ]),
  ),
  'grace_stress_5_ledgers': (
    width: sheetWidth,
    score: barsOf([
      // Graces above the staff before notes in it.
      [
        chordOf(1, 'D5', graces: [graceOf(2, 'A5')]),
        chordOf(3, 'B4', graces: [graceOf(4, 'C6')]),
        chordOf(5, 'G4', graces: [graceOf(6, 'E6')]),
        chordOf(
          7,
          'F5',
          graces: [
            graceOf(8, 'C6', value: sixteenth),
            graceOf(9, 'A5', value: sixteenth),
          ],
        ),
      ],
      // Graces in the staff before principals above it and below it.
      [
        chordOf(10, 'C6', graces: [graceOf(11, 'B4')]),
        chordOf(12, 'A5', graces: [graceOf(13, 'D5')]),
        chordOf(14, 'C4', graces: [graceOf(15, 'F4')]),
        chordOf(16, 'A3', graces: [graceOf(17, 'E4')]),
      ],
      // Graces and principals both below the staff.
      [
        chordOf(18, 'A3', graces: [graceOf(19, 'C4')]),
        chordOf(20, 'C4', graces: [graceOf(21, 'A3')]),
        chordOf(
          22,
          'A3',
          graces: [
            graceOf(23, 'B3', value: sixteenth),
            graceOf(24, 'G3', value: sixteenth),
          ],
        ),
        chordOf(
          25,
          'B3',
          graces: [
            graceOf(26, 'G3', value: sixteenth),
            graceOf(27, 'A3', value: sixteenth),
          ],
        ),
      ],
    ]),
  ),
  'grace_stress_6_principals': (
    width: sheetWidth,
    score: tiedIn(
      slurredIn(
        barsOf([
          // A whole principal, which has no stem.
          [
            chordOf(1, 'C5', value: whole, graces: [graceOf(2, 'D5')]),
          ],
          // A whole principal after a group.
          [
            chordOf(
              3,
              'G4',
              value: whole,
              graces: [
                graceOf(
                  4,
                  'A4',
                  kind: GraceKind.appoggiatura,
                  value: sixteenth,
                ),
                graceOf(
                  5,
                  'B4',
                  kind: GraceKind.appoggiatura,
                  value: sixteenth,
                ),
              ],
            ),
          ],
          // A dotted half, then a quarter.
          [
            chordOf(6, 'E5', value: dottedHalf, graces: [graceOf(7, 'F5')]),
            chordOf(8, 'C5', graces: [graceOf(9, 'D5')]),
          ],
          // Beamed eighths with graces on the second, fourth, fifth and
          // seventh.
          [
            chordOf(10, 'G4', value: eighth),
            chordOf(11, 'A4', value: eighth, graces: [graceOf(12, 'B4')]),
            chordOf(13, 'B4', value: eighth),
            chordOf(14, 'C5', value: eighth, graces: [graceOf(15, 'D5')]),
            chordOf(
              16,
              'D5',
              value: eighth,
              graces: [
                graceOf(17, 'E5', value: sixteenth),
                graceOf(18, 'F5', value: sixteenth),
              ],
            ),
            chordOf(19, 'C5', value: eighth),
            chordOf(20, 'B4', value: eighth, graces: [graceOf(21, 'C5')]),
            chordOf(22, 'A4', value: eighth),
          ],
          // Chord principals: a third stem up, a third stem down, a triad,
          // and a grace chord.
          [
            chordOf(23, 'E4 G4', graces: [graceOf(24, 'F4')]),
            chordOf(25, 'C5 E5', graces: [graceOf(26, 'D5')]),
            chordOf(27, 'A4 C5 E5', graces: [graceOf(28, 'B4')]),
            chordOf(29, 'G4 B4', graces: [graceOf(30, 'A4 C5')]),
          ],
          // A written slur that starts on a graced principal, then one that
          // ends on one, stem up.
          [
            chordOf(31, 'G4', graces: [graceOf(32, 'A4')]),
            chordOf(33, 'A4'),
            chordOf(34, 'B4'),
            chordOf(35, 'A4', graces: [graceOf(36, 'B4')]),
          ],
          // The same, stem down.
          [
            chordOf(37, 'D5', graces: [graceOf(38, 'E5')]),
            chordOf(39, 'E5'),
            chordOf(40, 'C5'),
            chordOf(41, 'B4', graces: [graceOf(42, 'C5')]),
          ],
          // A principal tied from the note before, stem up and stem down.
          [
            chordOf(43, 'G4'),
            chordOf(44, 'G4', graces: [graceOf(45, 'A4')]),
            chordOf(46, 'D5'),
            chordOf(47, 'D5', graces: [graceOf(48, 'E5')]),
          ],
        ]),
        [
          (5, Moment.zero, at(1, 4)),
          (5, at(2, 4), at(3, 4)),
          (6, Moment.zero, at(1, 4)),
          (6, at(2, 4), at(3, 4)),
        ],
      ),
      [(7, 43), (7, 46)],
    ),
  ),
  'grace_stress_7_context': (
    width: sheetWidth,
    score: barsOf([
      [
        // A run of sixteenths, then a group right after it.
        for (final (i, name) in [
          'C5', 'D5', 'E5', 'F5', 'G5', 'F5', 'E5', 'D5', //
        ].indexed)
          chordOf(1 + i, name, value: sixteenth),
        chordOf(
          9,
          'E5',
          graces: [
            graceOf(10, 'F5', value: sixteenth),
            graceOf(11, 'E5', value: sixteenth),
            graceOf(12, 'D5', value: sixteenth),
          ],
        ),
        chordOf(13, 'C5', graces: [graceOf(14, 'D5')]),
      ],
      // A group right after the barline.
      [
        chordOf(
          15,
          'G4',
          graces: [
            graceOf(16, 'A4', value: sixteenth),
            graceOf(17, 'B4', value: sixteenth),
            graceOf(18, 'C5', value: sixteenth),
          ],
        ),
        restOf(19, NoteValue.quarter),
        restOf(20, half),
      ],
    ]),
  ),
  'grace_stress_7_system_start': (
    width: sheetWidth,
    score: brokenBefore(
      barsOf(key: const KeySignature(-2), [
        // A group before the first note, right after clef, key and meter.
        [
          chordOf(
            1,
            'D5',
            graces: [
              graceOf(2, 'Eb5', value: sixteenth),
              graceOf(3, 'F5', value: sixteenth),
              graceOf(4, 'Eb5', value: sixteenth),
            ],
          ),
          chordOf(5, 'C5'),
          chordOf(6, 'Bb4', value: half),
        ],
        // A lone grace on an accidental before the first note of a new
        // system, after its clef and key.
        [
          chordOf(7, 'G4', graces: [graceOf(8, 'Ab4')]),
          chordOf(9, 'F4'),
          chordOf(10, 'Bb4', value: half),
        ],
      ]),
      [1],
    ),
  ),
  'grace_stress_7_dense': (
    width: sheetWidth,
    score: barsOf([gracedSixteenths(1), gracedEighths(101)]),
  ),
  'grace_stress_7_narrow': (
    width: 40,
    score: barsOf([gracedSixteenths(1), gracedEighths(101)]),
  ),
  'grace_stress_8_marks': (
    width: sheetWidth,
    score: withDynamics(
      barsOf([
        // Stem-up principals with a staccato, an accent, a tenuto and a
        // fermata, over p and f.
        [
          marked(chordOf(1, 'G4', graces: [graceOf(2, 'A4')]), {
            Articulation.staccato,
          }),
          marked(chordOf(3, 'G4', graces: [graceOf(4, 'A4')]), {
            Articulation.accent,
          }),
          marked(chordOf(5, 'G4', graces: [graceOf(6, 'A4')]), {
            Articulation.tenuto,
          }),
          marked(chordOf(7, 'G4', graces: [graceOf(8, 'A4')]), {
            Articulation.fermata,
          }),
        ],
        // Stem-down principals with the same, over mf and sfz.
        [
          marked(chordOf(9, 'C5', graces: [graceOf(10, 'D5')]), {
            Articulation.staccato,
          }),
          marked(chordOf(11, 'C5', graces: [graceOf(12, 'D5')]), {
            Articulation.accent,
          }),
          marked(chordOf(13, 'C5', graces: [graceOf(14, 'D5')]), {
            Articulation.tenuto,
          }),
          marked(chordOf(15, 'C5', graces: [graceOf(16, 'D5')]), {
            Articulation.fermata,
          }),
        ],
        // Low principals: a staccato on E4 after a group, an accent on A3
        // among ledger lines, over p and ff.
        [
          marked(
            chordOf(
              17,
              'E4',
              graces: [
                graceOf(18, 'F4', value: sixteenth),
                graceOf(19, 'G4', value: sixteenth),
              ],
            ),
            {Articulation.staccato, Articulation.accent},
          ),
          marked(chordOf(20, 'A3', graces: [graceOf(21, 'C4')]), {
            Articulation.accent,
          }),
          restOf(22, half),
        ],
      ]),
      {
        0: [
          const DynamicMark(Moment.zero, Dynamic.p),
          DynamicMark(at(1, 2), Dynamic.mp),
        ],
        1: [
          const DynamicMark(Moment.zero, Dynamic.mf),
          DynamicMark(at(3, 4), Dynamic.sfz),
        ],
        2: [
          const DynamicMark(Moment.zero, Dynamic.p),
          DynamicMark(at(1, 4), Dynamic.ff),
        ],
      },
    ),
  ),
  'grace_stress_9_voices': (
    width: sheetWidth,
    score: scoreOf([
      // Graces in both voices.
      [
        staffOf(
          [
            chordOf(1, 'E5', graces: [graceOf(2, 'F5')]),
            chordOf(
              3,
              'D5',
              graces: [
                graceOf(4, 'E5', value: sixteenth),
                graceOf(5, 'F5', value: sixteenth),
              ],
            ),
            chordOf(6, 'C5', value: half, graces: [graceOf(7, 'D5')]),
          ],
          two: [
            chordOf(8, 'G4', graces: [graceOf(9, 'A4')]),
            chordOf(
              10,
              'F4',
              value: half,
              graces: [
                graceOf(11, 'G4', value: sixteenth),
                graceOf(12, 'A4', value: sixteenth),
              ],
            ),
            chordOf(13, 'E4', graces: [graceOf(14, 'F4')]),
          ],
        ),
      ],
      // Graces only in voice one, then only in voice two.
      [
        staffOf(
          [
            chordOf(15, 'B4', graces: [graceOf(16, 'C5')]),
            chordOf(17, 'C5'),
            chordOf(18, 'D5', value: half),
          ],
          two: [
            chordOf(19, 'G4'),
            chordOf(20, 'E4', graces: [graceOf(21, 'F4')]),
            chordOf(22, 'B3', value: half, graces: [graceOf(23, 'D4')]),
          ],
        ),
      ],
    ]),
  ),
};

/// A two-bar score whose second bar changes what the first bar had to
/// [key], [meter] or [clef], so that all three of its heads print.
Score changedScore({
  Clef from = Clef.treble,
  Clef? clef,
  String pitch = 'B4',
  KeySignature fromKey = KeySignature.cMajor,
  KeySignature? key,
  Meter fromMeter = Meter.fourFour,
  Meter? meter,
  bool repeat = false,
}) => after(
  beatsScore(
    2,
    clefs: [from],
    key: fromKey,
    meter: fromMeter,
    pitch: pitch,
  ),
  [
    if (key != null) SetKey(from: barId(1), key: key),
    if (meter != null) SetMeter(from: barId(1), meter: meter),
    if (clef != null)
      SetClef(
        staff: staffId(0),
        at: ScorePoint(barId(1), Moment.zero),
        clef: clef,
      ),
    if (repeat) SetRepeatStart(barId(1), start: true),
  ],
);

const KeySignature fourSharps = KeySignature(4);
const KeySignature fourFlats = KeySignature(-4);

/// One two-bar score per signature concern. The change in its second bar
/// is drawn three times, as an inline head, as a courtesy head and as a
/// system head.
final Map<String, Score> headBars = {
  'treble_sharps': changedScore(key: fourSharps),
  'treble_flats': changedScore(key: fourFlats),
  'bass_sharps': changedScore(from: Clef.bass, pitch: 'D3', key: fourSharps),
  'bass_flats': changedScore(from: Clef.bass, pitch: 'D3', key: fourFlats),
  'alto_sharps': changedScore(from: Clef.alto, pitch: 'C4', key: fourSharps),
  'alto_flats': changedScore(from: Clef.alto, pitch: 'C4', key: fourFlats),
  'tenor_sharps': changedScore(
    from: Clef.tenor,
    pitch: 'A3',
    key: const KeySignature(7),
  ),
  'naturals_then_flats': changedScore(
    fromKey: fourSharps,
    key: const KeySignature(-2),
  ),
  'naturals_then_fewer_sharps': changedScore(
    fromKey: fourSharps,
    key: const KeySignature(1),
  ),
  'naturals_alone': changedScore(fromKey: fourFlats, key: KeySignature.cMajor),
  'meter_four_four': changedScore(
    fromMeter: Meter.threeFour,
    meter: Meter.fourFour,
  ),
  'meter_six_eight': changedScore(meter: Meter.sixEight),
  'meter_twelve_eight': changedScore(meter: Meter.simple(12, 8)),
  'meter_common': changedScore(fromMeter: Meter.threeFour, meter: Meter.common),
  'meter_cut': changedScore(meter: Meter.cut),
  'clef_key_meter_repeat': changedScore(
    clef: Clef.bass,
    pitch: 'D4',
    key: const KeySignature(-3),
    meter: Meter.threeFour,
    repeat: true,
  ),
};

/// [score] laid out by the engine at [sheetWidth], with text measured as
/// the painter draws it.
SheetLayout layoutOf(Score score, {double width = sheetWidth}) => SheetLayout(
  score,
  width: width,
  text: ParagraphMeasurer(),
  style: pictureStyle,
);

/// What a system prints in its heads rather than in its bars.
const Set<InkRole> headInk = {
  InkRole.clef,
  InkRole.keySignature,
  InkRole.timeSignature,
};

/// The head drawables of [system] that stand right of where its first bar's
/// content ends with [right] true, and left of it otherwise. On a system of
/// two bars the right ones are the second bar's inline head, and on a system
/// that ends with a courtesy they are that courtesy.
List<Drawable> headOf(SystemLayout system, {required bool right}) => [
  for (final drawable in system.drawables)
    if (headInk.contains(drawable.ink) &&
        (drawable.bounds.left + drawable.bounds.right) / 2 >
                system.bars.first.right ==
            right)
      drawable,
];

/// [systems] drawn one under another, with the scale that places each and
/// the size of the image that holds them.
///
/// The painter puts glyph ink on whole pixels vertically, so each system is
/// placed with its first staff on a whole pixel, which keeps every glyph
/// where its box says.
({List<SheetScale> scales, int width, int height}) stackOf(
  List<SystemLayout> systems,
) {
  final scales = <SheetScale>[];
  var right = 0.0;
  var top = margin;
  for (final system in systems) {
    final staffTop = system.staves.first.top * spacePx;
    final y = (top * spacePx + staffTop).ceilToDouble() - staffTop;
    scales.add(
      SheetScale(spacePx: spacePx, origin: ui.Offset(margin * spacePx, y)),
    );
    for (final drawable in system.drawables) {
      right = math.max(right, drawable.bounds.right);
    }
    top = y / spacePx + system.height + margin;
  }
  return (
    scales: scales,
    width: ((right + 2 * margin) * spacePx).ceil(),
    height: (top * spacePx).ceil(),
  );
}

/// Checks that [drawable], painted alone at [scale] on an image [width] by
/// [height] pixels, leaves ink and leaves it inside its bounds.
Future<void> expectInkInBounds(
  GlyphPainter painter,
  Drawable drawable,
  SheetScale scale, {
  required int width,
  required int height,
  required String reason,
}) async {
  final alone = await render(
    width,
    height,
    (canvas) => paintDrawables(canvas, painter, [drawable], scale),
    background: null,
  );
  final ink = inkIn(
    alone.rgba,
    width,
    left: 0,
    top: 0,
    right: width,
    bottom: height,
  );
  final rect = scale.rectOf(drawable.bounds);
  expect(ink, isNotNull, reason: reason);
  expect(ink!.left, greaterThanOrEqualTo(rect.left - 1), reason: reason);
  expect(ink.top, greaterThanOrEqualTo(rect.top - 1), reason: reason);
  expect(ink.right, lessThanOrEqualTo(rect.right + 1), reason: reason);
  expect(ink.bottom, lessThanOrEqualTo(rect.bottom + 1), reason: reason);
}

void main() {
  testWidgets('every drawable of a laid-out bar leaves ink where it says', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final painter = bravuraPainter();
      await loadBravura(painter);
      await loadTextFont();

      for (final MapEntry(key: name, value: score) in bars.entries) {
        final layout = layoutOf(score);
        expect(layout.systemCount, 1, reason: name);
        final system = layout.systemAt(0);
        final stack = stackOf([system]);
        final scale = stack.scales.single;

        expect(system.drawables, isNotEmpty, reason: name);
        for (final drawable in system.drawables) {
          await expectInkInBounds(
            painter,
            drawable,
            scale,
            width: stack.width,
            height: stack.height,
            reason: '$name: $drawable',
          );
        }
        final image = await render(
          stack.width,
          stack.height,
          (canvas) => paintDrawables(canvas, painter, system.drawables, scale),
        );
        writeSnapshot('bar_$name', image.png);
      }
    });
  });

  testWidgets('each head of a bar leaves ink where it says, in front of the '
      'notes', (tester) async {
    await tester.runAsync(() async {
      final painter = bravuraPainter();
      await loadBravura(painter);
      await loadTextFont();

      for (final MapEntry(key: name, value: score) in headBars.entries) {
        final joined = layoutOf(score);
        final broken = layoutOf(
          after(score, [SetBreak(barId(1), LayoutBreak.system)]),
        );
        expect(joined.systemCount, 1, reason: name);
        expect(broken.systemCount, 2, reason: name);
        final systems = [
          joined.systemAt(0),
          broken.systemAt(0),
          broken.systemAt(1),
        ];
        final stack = stackOf(systems);
        final heads = [
          (kind: 'inline', of: headOf(systems[0], right: true)),
          (kind: 'courtesy', of: headOf(systems[1], right: true)),
          (kind: 'system', of: headOf(systems[2], right: false)),
        ];

        for (final (index, (:kind, of: head)) in heads.indexed) {
          expect(head, isNotEmpty, reason: '$name, $kind head');
          for (final drawable in head) {
            await expectInkInBounds(
              painter,
              drawable,
              stack.scales[index],
              width: stack.width,
              height: stack.height,
              reason: '$name, $kind head: $drawable',
            );
          }
        }
        final image = await render(stack.width, stack.height, (canvas) {
          for (final (index, system) in systems.indexed) {
            paintDrawables(
              canvas,
              painter,
              system.drawables,
              stack.scales[index],
            );
          }
        });
        writeSnapshot('heads_$name', image.png);
      }
    });
  });

  testWidgets('every drawable of a grace edge case leaves ink where it says', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final painter = bravuraPainter();
      await loadBravura(painter);
      await loadTextFont();

      for (final MapEntry(key: name, value: (:score, :width))
          in graceStress.entries) {
        final layout = layoutOf(score, width: width);
        final systems = [
          for (var i = 0; i < layout.systemCount; i++) layout.systemAt(i),
        ];
        final stack = stackOf(systems);

        for (final (index, system) in systems.indexed) {
          for (final drawable in system.drawables) {
            await expectInkInBounds(
              painter,
              drawable,
              stack.scales[index],
              width: stack.width,
              height: stack.height,
              reason: '$name, system $index: $drawable',
            );
          }
        }
        final image = await render(stack.width, stack.height, (canvas) {
          for (final (index, system) in systems.indexed) {
            paintDrawables(
              canvas,
              painter,
              system.drawables,
              stack.scales[index],
            );
          }
        });
        writeSnapshot(name, image.png);
      }
    });
  });
}
