import 'dart:math';

import 'package:khuur_score_layout/src/drawable.dart';
import 'package:khuur_score_layout/src/geometry.dart';
import 'package:khuur_score_layout/src/glyphs.dart';
import 'package:khuur_score_layout/src/sheet_layout.dart';
import 'package:khuur_score_layout/src/smufl_font.dart';
import 'package:khuur_score_layout/src/spanners.dart';
import 'package:khuur_score_layout/src/style.dart';
import 'package:khuur_score_layout/src/system_layout.dart';
import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:test/test.dart';

import '../../khuur_score_model/test/random_edits.dart';
import '../../khuur_score_model/test/support.dart';
import 'support/bars.dart' show graceOf, restOf;
import 'support/bars.dart' as bars show scoreOf, staffOf;
import 'support/fake_measurer.dart';
import 'support/sheets.dart';

const EngravingStyle style = EngravingStyle.standard;
const FakeMeasurer text = FakeMeasurer();

/// Wide enough for two bars of quarters on one system.
const double wide = 120;

/// Room for one bar of quarters after the first system's part name, not
/// two, so the second bar starts a system.
const double narrow = 45;

/// The narrowest sheet the random walk lays out. A clef and seven sharps
/// leave a continuation system less room than a restated octave row.
const double tiny = 12;

SheetLayout sheetOf(
  Score score, {
  double width = wide,
  EngravingStyle style = style,
}) => SheetLayout(score, width: width, text: text, style: style);

/// A one-staff clarinet score with one bar per entry of [bars], each filled
/// with its items in voice one. An empty entry keeps the blank bar's rest.
Score scoreOf(List<List<VoiceItem>> bars) {
  var score = blankScore(parts: const [clarinet], bars: bars.length);
  for (final (index, items) in bars.indexed) {
    if (items.isNotEmpty) {
      score = fill(score, index, items);
    }
  }
  return score;
}

List<VoiceItem> quartersOf(int first, String pitch) => [
  for (var beat = 0; beat < 4; beat++) chordOf(first + beat, pitch),
];

EventRef eventRef(Score score, int bar, int event) => EventRef(
  measure: score.measures[bar].id,
  staff: score.staves.first.id,
  id: EventId(event),
);

/// The first note of [event], as `chordOf` numbers it.
NoteRef noteRef(Score score, int bar, int event) =>
    NoteRef(eventRef(score, bar, event), NoteId(event * 10));

const SpannerOwner spanner = SpannerOwner(SpannerId(900));

Iterable<CurveDraw> curvesOf(SystemLayout system) =>
    system.drawables.whereType<CurveDraw>();

Iterable<LineDraw> linesOf(SystemLayout system, {Owner? owner}) =>
    system.drawables.whereType<LineDraw>().where((line) => line.owner == owner);

Iterable<GlyphDraw> glyphsOf(SystemLayout system, {Owner? owner}) => system
    .drawables
    .whereType<GlyphDraw>()
    .where((glyph) => glyph.owner == owner);

Iterable<TextDraw> textsOf(SystemLayout system, String text) =>
    system.drawables.whereType<TextDraw>().where((draw) => draw.text == text);

Box headOf(SystemLayout system, NoteRef note) =>
    glyphsOf(system, owner: ElementOwner(note)).single.bounds;

double clefRightOf(SystemLayout system) => glyphsOf(
  system,
).firstWhere((glyph) => glyph.glyph == Glyph.gClef).bounds.right;

bool isVertical(LineDraw line) => line.from.x == line.to.x;

bool isHorizontal(LineDraw line) => line.from.y == line.to.y;

double topOf(SystemLayout system) => system.staves.single.top;

double bottomOf(SystemLayout system) => topOf(system) + staffHeight;

Iterable<double> ysOf(CurveDraw curve) => [
  for (var i = 0; i <= 20; i++) curve.pointAt(i / 20).y,
];

bool isBelow(CurveDraw slur, Box first, Box last) =>
    slur.start.y > first.bottom &&
    slur.end.y > last.bottom &&
    slur.control1.y > slur.start.y &&
    slur.control2.y > slur.end.y;

bool isAbove(CurveDraw slur, Box first, Box last) =>
    slur.start.y < first.top &&
    slur.end.y < last.top &&
    slur.control1.y < slur.start.y &&
    slur.control2.y < slur.end.y;

/// A one-staff MusicXML file from another app with one bar per entry of
/// [bars], each of quarters at its pitches, as `Step` and octave. The
/// first note of all has [first] after its duration and the last of all
/// has [last].
String quartersXml(
  List<List<String>> bars, {
  required String first,
  required String last,
}) {
  final count = bars.fold(0, (sum, bar) => sum + bar.length);
  var index = 0;
  String note(String pitch) {
    final more = index == 0
        ? first
        : index == count - 1
        ? last
        : '';
    index++;
    return '<note><pitch><step>${pitch[0]}</step><octave>${pitch[1]}</octave>'
        '</pitch><duration>1</duration>$more</note>';
  }

  return [
    '<?xml version="1.0" encoding="UTF-8"?><score-partwise version="4.0">',
    '<part-list><score-part id="P1"><part-name>Flute</part-name>',
    '</score-part></part-list><part id="P1">',
    for (final (number, bar) in bars.indexed) ...[
      '<measure number="${number + 1}">',
      if (number == 0) ...[
        '<attributes><divisions>1</divisions><key><fifths>0</fifths></key>',
        '<time><beats>${bar.length}</beats><beat-type>4</beat-type></time>',
        '<clef><sign>G</sign><line>2</line></clef></attributes>',
      ],
      ...bar.map(note),
      '</measure>',
    ],
    '</part></score-partwise>',
  ].join();
}

/// A score read from [quartersXml] with a slur from its first note to its
/// last whose start carries [attributes], such as ` orientation="under"`.
Score slurredXml(List<List<String>> bars, String attributes) =>
    scoreFromMusicXml(
      quartersXml(
        bars,
        first: '<notations><slur type="start"$attributes/></notations>',
        last: '<notations><slur type="stop"/></notations>',
      ),
    );

/// The boxes of the black noteheads of [system], from left to right.
List<Box> headsOf(SystemLayout system) => [
  for (final glyph in system.drawables.whereType<GlyphDraw>())
    if (glyph.glyph == Glyph.noteheadBlack) glyph.bounds,
]..sort((a, b) => a.left.compareTo(b.left));

void main() {
  group('ties', () {
    test('a tie within a bar is one curve from the first head to the second, '
        'away from the stems and at most tieRise outside its ends', () {
      final score = scoreOf([
        [
          chordOf(1, 'C5', value: NoteValue.half, tie: true),
          chordOf(2, 'C5', value: NoteValue.half),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(system).single;
      final from = headOf(system, noteRef(score, 0, 1));
      final to = headOf(system, noteRef(score, 0, 2));

      expect(tie.owner, ElementOwner(noteRef(score, 0, 1)));
      expect(tie.start.x, greaterThanOrEqualTo(from.right));
      expect(tie.end.x, lessThanOrEqualTo(to.left));
      expect(tie.start.y, tie.end.y);
      expect(
        tie.start.y - tie.pointAt(0.5).y,
        inInclusiveRange(tieRise / 2, tieRise + 1e-9),
      );
      for (final y in ysOf(tie)) {
        expect((y - tie.start.y).abs(), lessThanOrEqualTo(tieRise + 1e-9));
      }
    });

    test('in a chord the lower ties curve down, the upper ties up, and the '
        'middle one away from the stem', () {
      // The first chord lies under the middle line and has its stem up. The
      // second lies over it and has its stem down.
      final score = scoreOf([
        [
          chordOf(1, 'C4 E4 G4', value: NoteValue.half, tie: true),
          chordOf(2, 'C4 E4 G4', value: NoteValue.half),
        ],
        [
          chordOf(3, 'C5 E5 G5', value: NoteValue.half, tie: true),
          chordOf(4, 'C5 E5 G5', value: NoteValue.half),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      bool curvesDown(int bar, int event, int note) {
        final tie = curvesOf(system).singleWhere(
          (curve) =>
              curve.owner ==
              ElementOwner(
                NoteRef(eventRef(score, bar, event), NoteId(event * 10 + note)),
              ),
        );
        return tie.pointAt(0.5).y > tie.start.y;
      }

      expect(
        [for (var note = 0; note < 3; note++) curvesDown(0, 1, note)],
        [true, true, false],
      );
      expect(
        [for (var note = 0; note < 3; note++) curvesDown(1, 3, note)],
        [true, false, false],
      );
    });

    test('a tie over a barline on one system joins the two heads', () {
      final score = scoreOf([
        [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
        quartersOf(5, 'C5'),
      ]);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(system).single;
      final barline = system.bars[0].right;

      expect(tie.owner, ElementOwner(noteRef(score, 0, 4)));
      expect(
        tie.start.x,
        greaterThanOrEqualTo(headOf(system, noteRef(score, 0, 4)).right),
      );
      expect(
        tie.end.x,
        lessThanOrEqualTo(headOf(system, noteRef(score, 1, 5)).left),
      );
      expect(tie.start.x, lessThan(barline));
      expect(tie.end.x, greaterThan(barline));
    });

    test('a tie over a system break is a half tie on each system', () {
      final score = scoreOf([
        [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
        quartersOf(5, 'C5'),
      ]);
      final sheet = sheetOf(score, width: narrow);
      expect(sheet.systemCount, 2);

      final first = sheet.systemAt(0);
      final leaving = curvesOf(first).single;
      expect(leaving.owner, ElementOwner(noteRef(score, 0, 4)));
      expect(
        leaving.start.x,
        greaterThanOrEqualTo(headOf(first, noteRef(score, 0, 4)).right),
      );
      expect(leaving.end.x, greaterThanOrEqualTo(first.bars.single.right));
      expect(leaving.bounds.right, lessThanOrEqualTo(first.width + 1e-9));

      final second = sheet.systemAt(1);
      final arriving = curvesOf(second).single;
      final head = headOf(second, noteRef(score, 1, 5));
      expect(arriving.owner, ElementOwner(noteRef(score, 1, 5)));
      expect(arriving.start.x, greaterThanOrEqualTo(clefRightOf(second)));
      expect(arriving.start.x, lessThan(head.left));
      expect(arriving.end.x, lessThanOrEqualTo(head.left));
      expect(
        arriving.end.x - arriving.start.x,
        greaterThanOrEqualTo(letRingLength - 1e-9),
        reason: 'the arriving half is at least a let-ring tie long',
      );
    });

    group('a tie to a chord with grace notes', () {
      // The tie that lands on [event] of [bar] and the ink of that chord's
      // graces, which the chord's event owns and which stands left of its
      // head.
      ({CurveDraw tie, List<Drawable> graces, Box head}) landing(
        Score score,
        SystemLayout system, {
        required int bar,
        required int event,
      }) {
        final head = headOf(system, noteRef(score, bar, event));
        final graces = [
          for (final drawable in system.drawables)
            if (drawable.owner == ElementOwner(eventRef(score, bar, event)) &&
                drawable.bounds.right <= head.left)
              drawable,
        ];
        final left = graces.map((d) => d.bounds.left).reduce(min);
        final tie = curvesOf(system).singleWhere(
          (curve) => curve.ink == InkRole.tie && curve.end.x <= left,
        );
        return (tie: tie, graces: graces, head: head);
      }

      void stopsBefore(
        ({CurveDraw tie, List<Drawable> graces, Box head}) found,
        String reason,
      ) {
        final (:tie, :graces, :head) = found;
        expect(graces.whereType<CurveDraw>(), hasLength(1), reason: reason);
        for (final grace in graces) {
          expect(
            tie.bounds.right,
            lessThan(grace.bounds.left),
            reason: '$reason: the tie ends left of $grace',
          );
        }
        expect(
          tie.end.x - tie.start.x,
          greaterThanOrEqualTo(letRingLength - 1e-9),
          reason: '$reason: the tie is a let-ring tie long or longer',
        );
        expect(
          tie.end.y,
          closeTo((head.top + head.bottom) / 2, 1e-9),
          reason: '$reason: at the height of the head it is tied to',
        );
      }

      for (final (pitch, grace, stem) in [
        ('F4', 'G4', 'up'),
        ('C5', 'D5', 'down'),
        ('C5', 'G4', 'down'),
      ]) {
        test('in its bar stops before a grace on $grace of a $pitch with '
            'its stem $stem, where spacing keeps room for it', () {
          final score = scoreOf([
            [
              chordOf(1, pitch, tie: true),
              chordOf(2, pitch, graces: [graceOf(90, grace)]),
              for (var i = 0; i < 8; i++)
                chordOf(3 + i, pitch, value: NoteValue.sixteenth),
            ],
          ]);
          final system = sheetOf(score).systemAt(0);
          final found = landing(score, system, bar: 0, event: 2);

          stopsBefore(found, '$grace before $pitch');
          expect(
            found.tie.start.x,
            greaterThanOrEqualTo(headOf(system, noteRef(score, 0, 1)).right),
          );
        });
      }

      test('over a barline stops before the graces', () {
        final score = scoreOf([
          [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
          [
            chordOf(5, 'C5', graces: [graceOf(90, 'D5')]),
            ...quartersOf(6, 'C5').take(3),
          ],
        ]);
        final system = sheetOf(score).systemAt(0);
        final found = landing(score, system, bar: 1, event: 5);

        stopsBefore(found, 'over the barline');
        expect(found.tie.start.x, lessThan(system.bars[0].right));
      });

      test('over a system break has its arriving half before the graces', () {
        final score = scoreOf([
          [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
          [
            chordOf(5, 'C5', graces: [graceOf(90, 'D5')]),
            ...quartersOf(6, 'C5').take(3),
          ],
        ]);
        final sheet = sheetOf(score, width: narrow);
        expect(sheet.systemCount, 2);
        final system = sheet.systemAt(1);
        final found = landing(score, system, bar: 1, event: 5);

        stopsBefore(found, 'after the break');
        expect(
          found.tie.start.x,
          greaterThanOrEqualTo(clefRightOf(system)),
        );
      });

      test('in a system squeezed below its rods never runs back over the '
          'head it comes from', () {
        final score = scoreOf([
          [
            chordOf(1, 'F4', tie: true),
            chordOf(2, 'F4', graces: [graceOf(90, 'G4')]),
            for (var i = 0; i < 8; i++)
              chordOf(3 + i, 'F4', value: NoteValue.sixteenth),
          ],
        ]);
        final system = sheetOf(score, width: 36).systemAt(0);
        final tie = curvesOf(
          system,
        ).firstWhere((curve) => curve.ink == InkRole.tie);
        final from = headOf(system, noteRef(score, 0, 1));

        expect(
          system.width,
          greaterThan(36),
          reason: 'the bar is wider than the sheet, so it is squeezed',
        );
        expect(tie.start.x, greaterThanOrEqualTo(from.right));
        expect(tie.end.x, greaterThanOrEqualTo(tie.start.x));
        expect(tie.bounds.left, greaterThanOrEqualTo(from.right));
        expect(tie.bounds.height.isFinite, isTrue);
      });

      test('a tie to a chord without graces still ends at its head', () {
        final score = scoreOf([
          [chordOf(1, 'C5', tie: true), ...quartersOf(2, 'C5').take(3)],
        ]);
        final system = sheetOf(score).systemAt(0);
        final head = headOf(system, noteRef(score, 0, 2));

        expect(curvesOf(system).single.end.x, closeTo(head.left - 0.2, 1e-9));
      });
    });

    test('a tie into another voice of its staff is one curve from its head '
        'to the head of that voice', () {
      final score = scoreFromMusicXml(tieIntoVoiceTwo);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(system).single;
      final [from, to] = [
        for (final voice in score.measures.first.staves.first.voices)
          for (final item in voice.items)
            if (item case ChordEvent(:final id, :final notes)
                when notes.single.tone == Pitch.parse('C5'))
              headOf(
                system,
                NoteRef(eventRef(score, 0, id.value), notes.single.id),
              ),
      ];

      expect(tie.start.x, greaterThanOrEqualTo(from.right));
      expect(tie.end.x, lessThanOrEqualTo(to.left));
      expect(
        tie.end.x - tie.start.x,
        greaterThan(letRingLength),
        reason: 'the tie reaches the other head, not a let-ring stub',
      );
    });

    test(
      'a let-ring tie is letRingLength long and fits before the barline',
      () {
        final score = scoreOf([
          [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
          quartersOf(5, 'D5'),
        ]);
        final system = sheetOf(score).systemAt(0);
        final tie = curvesOf(system).single;

        expect(tie.owner, ElementOwner(noteRef(score, 0, 4)));
        expect(
          tie.start.x,
          greaterThanOrEqualTo(headOf(system, noteRef(score, 0, 4)).right),
        );
        expect(tie.end.x - tie.start.x, closeTo(letRingLength, 1e-9));
        expect(tie.bounds.right, lessThanOrEqualTo(system.bars[0].right));
      },
    );

    test('graces and their slur stand clear of the rest before their '
        'principal', () {
      final score = scoreOf([
        [
          restOf(1, NoteValue.half),
          chordOf(
            2,
            'B4',
            value: NoteValue.half,
            graces: [
              graceOf(
                90,
                'F5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
              graceOf(
                91,
                'C5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
            ],
          ),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      final rest = glyphsOf(
        system,
        owner: ElementOwner(eventRef(score, 0, 1)),
      ).single.bounds;
      final grace = system.drawables
          .where((d) => d.owner == ElementOwner(eventRef(score, 0, 2)))
          .map((d) => d.bounds.left)
          .reduce(min);

      expect(grace, greaterThan(rest.right));
    });

    test('a grace tie runs from the grace head to the principal head of its '
        'tone and belongs to the principal', () {
      final score = scoreOf([
        [
          chordOf(1, 'C5', graces: [graceOf(90, 'C5', tie: true)]),
          ...quartersOf(2, 'C5').take(3),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(system).single;
      final principal = ElementOwner(eventRef(score, 0, 1));
      final graceHead = glyphsOf(
        system,
        owner: principal,
      ).where((glyph) => glyph.glyph == Glyph.noteheadBlack).single;

      final principalHead = headOf(system, noteRef(score, 0, 1));

      expect(tie.owner, principal);
      expect(graceHead.scale, style.graceScale);
      expect(tie.start.x, greaterThanOrEqualTo(graceHead.bounds.right));
      expect(
        principalHead.left - tie.end.x,
        closeTo(tie.start.x - graceHead.bounds.right, 1e-9),
        reason: 'the tie clears both heads by the same gap',
      );
    });
    test('a let-ring grace note rings before a principal of its tone', () {
      final score = scoreOf([
        [
          chordOf(1, 'C5', graces: [graceOf(90, 'C5', letRing: true)]),
          ...quartersOf(2, 'C5').take(3),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(
        system,
      ).singleWhere((curve) => curve.ink == InkRole.tie);
      final graceHead = glyphsOf(
        system,
        owner: ElementOwner(eventRef(score, 0, 1)),
      ).where((glyph) => glyph.glyph == Glyph.noteheadBlack).single;

      expect(tie.start.x, greaterThanOrEqualTo(graceHead.bounds.right));
      expect(
        tie.end.x - tie.start.x,
        closeTo(letRingLength * style.graceScale, 1e-9),
      );
    });

    test('a tied grace note joins the head of its tone in the next grace '
        'chord', () {
      final score = scoreOf([
        [
          chordOf(
            1,
            'D5',
            graces: [graceOf(90, 'C5', tie: true), graceOf(91, 'C5')],
          ),
          ...quartersOf(2, 'C5').take(3),
        ],
      ]);
      final system = sheetOf(score).systemAt(0);
      final tie = curvesOf(
        system,
      ).singleWhere((curve) => curve.ink == InkRole.tie);
      final [first, second] =
          glyphsOf(
              system,
              owner: ElementOwner(eventRef(score, 0, 1)),
            ).where((glyph) => glyph.glyph == Glyph.noteheadBlack).toList()
            ..sort((a, b) => a.origin.x.compareTo(b.origin.x));

      expect(tie.start.x, greaterThanOrEqualTo(first.bounds.right));
      expect(
        second.bounds.left - tie.end.x,
        closeTo(tie.start.x - first.bounds.right, 1e-9),
        reason: 'the tie clears both grace heads by the same gap',
      );
    });

    test('a tie under the lowest note of a system has its room in the band '
        'on both sides of a system break', () {
      final score = scoreOf([
        [...quartersOf(1, 'A3').take(3), chordOf(4, 'A3', tie: true)],
        quartersOf(5, 'A3'),
      ]);
      final sheet = sheetOf(score, width: narrow);
      expect(sheet.systemCount, 2);

      for (var index = 0; index < 2; index++) {
        final system = sheet.systemAt(index);
        final tie = curvesOf(system).single;
        final lowest = system.drawables
            .whereType<GlyphDraw>()
            .where((glyph) => glyph.glyph == Glyph.noteheadBlack)
            .map((glyph) => glyph.bounds.bottom)
            .reduce(max);
        expect(tie.bounds.bottom, greaterThan(lowest));
        expect(tie.bounds.bottom, lessThanOrEqualTo(system.height + 1e-9));
      }
    });
  });

  group('slurs', () {
    test('a slur belongs to its spanner and arches over every head it '
        'covers', () {
      final score = withSlur(
        scoreOf([
          [
            chordOf(1, 'C5'),
            chordOf(2, 'A5'),
            chordOf(3, 'C5'),
            restOf(4, NoteValue.quarter),
          ],
        ]),
        pointAt(blankScore(parts: const [clarinet]), 0, Moment.zero),
        pointAt(blankScore(parts: const [clarinet]), 0, at(2, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final slur = curvesOf(system).single;
      final first = headOf(system, noteRef(score, 0, 1));
      final high = headOf(system, noteRef(score, 0, 2));
      final last = headOf(system, noteRef(score, 0, 3));

      expect(slur.owner, spanner);
      expect(slur.start.x, closeTo((first.left + first.right) / 2, 1e-9));
      expect(slur.end.x, closeTo((last.left + last.right) / 2, 1e-9));
      expect(slur.start.y, lessThan(first.top));
      expect(slur.end.y, lessThan(last.top));
      for (var t = 0.25; t <= 0.75 + 1e-9; t += 0.05) {
        expect(slur.pointAt(t).y, lessThan(high.top), reason: 'at $t');
      }
    });

    test('a slur from a principal with a grace starts as it would without '
        'one, below its heads, and the grace keeps its own slur', () {
      for (final pitch in ['G4', 'C5']) {
        ({CurveDraw slur, Box head, CurveDraw? grace}) laidOut(
          List<GraceChord> graces,
        ) {
          final score = withSlur(
            scoreOf([
              [
                chordOf(1, pitch, graces: graces),
                chordOf(2, pitch),
                chordOf(3, pitch),
                restOf(4, NoteValue.quarter),
              ],
            ]),
            pointAt(blankScore(parts: const [clarinet]), 0, Moment.zero),
            pointAt(blankScore(parts: const [clarinet]), 0, at(2, 4)),
          );
          final system = sheetOf(score).systemAt(0);
          return (
            slur: curvesOf(system).singleWhere((c) => c.owner == spanner),
            head: headOf(system, noteRef(score, 0, 1)),
            grace: curvesOf(
              system,
            ).where((c) => c.owner != spanner).singleOrNull,
          );
        }

        final plain = laidOut(const []);
        final graced = laidOut([graceOf(90, 'F4')]);

        expect(plain.grace, isNull, reason: pitch);
        expect(graced.grace!.ink, InkRole.slur, reason: pitch);
        expect(
          graced.grace!.bounds.right,
          lessThan(graced.head.left),
          reason: '$pitch: left of the head and of a down stem',
        );
        expect(
          graced.slur.start.x - graced.head.left,
          closeTo(plain.slur.start.x - plain.head.left, 1e-9),
          reason: pitch,
        );
        expect(
          graced.slur.start.y,
          closeTo(plain.slur.start.y, 1e-9),
          reason: pitch,
        );
      }
    });

    test('a slur over a system break is one curve per system', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final score = withSlur(
        base,
        pointAt(base, 0, at(2, 4)),
        pointAt(base, 1, at(1, 4)),
      );
      final sheet = sheetOf(score, width: narrow);
      expect(sheet.systemCount, 2);

      final first = sheet.systemAt(0);
      final leaving = curvesOf(first).single;
      final from = headOf(first, noteRef(score, 0, 3));
      expect(leaving.owner, spanner);
      expect(leaving.start.x, inInclusiveRange(from.left, from.right));
      expect(leaving.end.x, greaterThanOrEqualTo(first.bars.single.right));
      expect(leaving.bounds.right, lessThanOrEqualTo(first.width + 1e-9));

      final second = sheet.systemAt(1);
      final arriving = curvesOf(second).single;
      final to = headOf(second, noteRef(score, 1, 6));
      expect(arriving.owner, spanner);
      expect(arriving.start.x, greaterThanOrEqualTo(clefRightOf(second)));
      expect(
        arriving.start.x,
        lessThan(headOf(second, noteRef(score, 1, 5)).left),
      );
      expect(arriving.end.x, inInclusiveRange(to.left, to.right));
    });

    test(
      'a slur arriving on the first note of a system has a stub at least a '
      'let-ring tie long',
      () {
        final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
        final score = withSlur(
          base,
          pointAt(base, 0, at(2, 4)),
          pointAt(base, 1, Moment.zero),
        );
        final sheet = sheetOf(score, width: narrow);
        expect(sheet.systemCount, 2);

        final second = sheet.systemAt(1);
        final arriving = curvesOf(second).single;
        final to = headOf(second, noteRef(score, 1, 5));
        expect(arriving.owner, spanner);
        expect(arriving.start.x, greaterThanOrEqualTo(clefRightOf(second)));
        expect(arriving.end.x, inInclusiveRange(to.left, to.right));
        expect(
          arriving.end.x - arriving.start.x,
          greaterThanOrEqualTo(letRingLength - 1e-9),
        );
      },
    );

    for (final rests in [false, true]) {
      test('a slur over a barline between a stems-up bar and a stems-down bar '
          'stays inside the band, with multi-measure rests '
          '${rests ? 'on' : 'off'}', () {
        final base = scoreOf([quartersOf(1, 'G4'), quartersOf(5, 'D5')]);
        final score = withSlur(
          base,
          pointAt(base, 0, at(2, 4)),
          pointAt(base, 1, at(1, 4)),
        );
        for (final width in [wide, narrow]) {
          final sheet = sheetOf(
            score,
            width: width,
            style: EngravingStyle(multiMeasureRests: rests),
          );
          expectInsideBands(sheet);
          for (var i = 0; i < sheet.systemCount; i++) {
            expect(curvesOf(sheet.systemAt(i)), hasLength(1));
          }
        }
      });
    }
    test('a slur over a beamed group ends over its own notes when the group '
        'holds a far higher note, and passes over that note', () {
      final base = scoreOf([
        [
          for (var i = 0; i < 8; i++)
            chordOf(i + 1, i == 3 ? 'C7' : 'C5', value: NoteValue.eighth),
        ],
      ]);
      final score = withSlur(
        base,
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(7, 8)),
      );
      final system = sheetOf(score).systemAt(0);
      final slur = curvesOf(system).single;
      final first = headOf(system, noteRef(score, 0, 1));
      final high = headOf(system, noteRef(score, 0, 4));
      final last = headOf(system, noteRef(score, 0, 8));

      expect(first.top - slur.start.y, inInclusiveRange(0, 1));
      expect(last.top - slur.end.y, inInclusiveRange(0, 1));
      final over = [
        for (var i = 0; i <= 200; i++) slur.pointAt(i / 200),
      ].where((point) => point.x >= high.left && point.x <= high.right);
      expect(over, isNotEmpty);
      for (final point in over) {
        expect(point.y, lessThan(high.top));
      }
    });

    for (final (name, high) in [('first', 2), ('last', 7)]) {
      test('a slur passes over a far higher note that stands in the $name '
          'quarter of its length', () {
        final base = scoreOf([
          [for (var i = 1; i <= 4; i++) chordOf(i, i == high ? 'E6' : 'C5')],
          [for (var i = 5; i <= 8; i++) chordOf(i, i == high ? 'E6' : 'C5')],
        ]);
        final score = withSlur(
          base,
          pointAt(base, 0, Moment.zero),
          pointAt(base, 1, at(3, 4)),
        );
        final sheet = sheetOf(score);
        expectInsideBands(sheet);
        final system = sheet.systemAt(0);
        final slur = curvesOf(system).single;
        final head = headOf(system, noteRef(score, high > 4 ? 1 : 0, high));

        final over = [
          for (var i = 0; i <= 400; i++) slur.pointAt(i / 400),
        ].where((point) => point.x >= head.left && point.x <= head.right);
        expect(over, isNotEmpty);
        for (final point in over) {
          expect(point.y, lessThan(head.top), reason: 'at x ${point.x}');
        }
      });
    }

    test('a slur in one voice of two that ends beside the stem standing '
        'farthest out stays inside its band and arcs', () {
      Score twoVoices(VoiceSlot voice, String first, String second) {
        var session = blank(bars: 4);
        session = applied(
          session.run(SetBreak(idOf(session, 1), LayoutBreak.system)),
        );
        for (final (i, pitch) in [first, second].indexed) {
          session = enterAt(
            session,
            2,
            at(i, 2),
            tone: Pitch.parse(pitch),
            value: NoteValue.half,
            voice: voice,
          );
        }
        session = enterAt(
          session,
          2,
          Moment.zero,
          tone: Pitch.parse(voice == VoiceSlot.one ? 'C4' : 'C6'),
          value: NoteValue.whole,
          voice: voice == VoiceSlot.one ? VoiceSlot.two : VoiceSlot.one,
        );
        return applied(
          session.run(
            AddSpanner(
              kind: const Slur(),
              staff: session.score.staves.first.id,
              voice: voice,
              first: pointAt(session.score, 2, Moment.zero),
              last: pointAt(session.score, 2, at(1, 2)),
            ),
          ),
        ).score;
      }

      for (final (voice, first, second) in [
        (VoiceSlot.one, 'C5', 'F5'),
        (VoiceSlot.one, 'C5', 'G5'),
        (VoiceSlot.one, 'G5', 'C5'),
        (VoiceSlot.two, 'C4', 'G4'),
        (VoiceSlot.two, 'G4', 'C4'),
      ]) {
        final reason = '$voice from $first to $second';
        final layout = sheetOf(twoVoices(voice, first, second), width: 60);
        expectInsideBands(layout);
        final slur = curvesOf(layout.systemAt(1)).single;
        final out = voice == VoiceSlot.one ? -1 : 1;
        expect(
          out * (slur.control1.y - slur.start.y),
          greaterThan(0.25),
          reason: reason,
        );
        expect(
          out * (slur.control2.y - slur.end.y),
          greaterThan(0.25),
          reason: reason,
        );
      }
    });

    test('a slur under its notes whose ink is thicker than its arc is high '
        'stays inside its band', () {
      var score = fill(
        scoreOf([quartersOf(1, 'D5')]),
        0,
        quartersOf(11, 'E4'),
        slot: VoiceSlot.two,
      );
      score = withSlur(
        score,
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
        voice: VoiceSlot.two,
      );
      final defaults = SmuflFont.bravura.defaults;

      expectInsideBands(
        sheetOf(
          score,
          style: EngravingStyle(
            font: SmuflFont.bravura.copyWith(
              defaults: defaults.copyWith(slurEndpointThickness: 8),
            ),
          ),
        ),
      );
    });

    group("in a staff's only voice", () {
      for (final (stems, pitches, below) in [
        ('all up', ['E4', 'G4', 'F4'], true),
        ('all down', ['C5', 'E5', 'D5'], false),
        ('up and down', ['G4', 'D5', 'G4'], false),
      ]) {
        test('a slur over stems that point $stems is drawn '
            '${below ? 'below, on the side of the heads' : 'above'}', () {
          final base = scoreOf([
            [
              for (final (i, pitch) in pitches.indexed) chordOf(i + 1, pitch),
              restOf(4, NoteValue.quarter),
            ],
          ]);
          final score = withSlur(
            base,
            pointAt(base, 0, Moment.zero),
            pointAt(base, 0, at(2, 4)),
          );
          final sheet = sheetOf(score);
          expectInsideBands(sheet);
          final system = sheet.systemAt(0);
          final first = headOf(system, noteRef(score, 0, 1));
          final last = headOf(system, noteRef(score, 0, 3));

          expect(
            curvesOf(system).single,
            predicate<CurveDraw>(
              (slur) => (below ? isBelow : isAbove)(slur, first, last),
              below ? 'lies below its heads' : 'lies above its heads',
            ),
          );
        });
      }

      test('a slur over a barline between two stems-up bars is drawn below '
          'in both, on one system and on two', () {
        final base = scoreOf([quartersOf(1, 'G4'), quartersOf(5, 'F4')]);
        final score = withSlur(
          base,
          pointAt(base, 0, at(2, 4)),
          pointAt(base, 1, at(1, 4)),
        );
        final from = noteRef(score, 0, 3);
        final to = noteRef(score, 1, 6);

        final one = sheetOf(score);
        expectInsideBands(one);
        expect(one.systemCount, 1);
        final system = one.systemAt(0);
        expect(
          isBelow(
            curvesOf(system).single,
            headOf(system, from),
            headOf(system, to),
          ),
          isTrue,
        );

        final two = sheetOf(score, width: narrow);
        expectInsideBands(two);
        expect(two.systemCount, 2);
        final leaving = curvesOf(two.systemAt(0)).single;
        final arriving = curvesOf(two.systemAt(1)).single;
        expect(
          leaving.start.y,
          greaterThan(headOf(two.systemAt(0), from).bottom),
        );
        expect(leaving.control1.y, greaterThan(leaving.start.y));
        expect(arriving.end.y, greaterThan(headOf(two.systemAt(1), to).bottom));
        expect(arriving.control2.y, greaterThan(arriving.end.y));
      });

      test('a slur from a stems-up bar into a bar of two voices is drawn '
          'above in both', () {
        final base = fill(
          scoreOf([quartersOf(1, 'G4'), quartersOf(5, 'G4')]),
          1,
          quartersOf(11, 'C4'),
          slot: VoiceSlot.two,
        );
        final score = withSlur(
          base,
          pointAt(base, 0, at(2, 4)),
          pointAt(base, 1, at(1, 4)),
        );
        final sheet = sheetOf(score);
        expectInsideBands(sheet);
        final system = sheet.systemAt(0);

        expect(
          isAbove(
            curvesOf(system).single,
            headOf(system, noteRef(score, 0, 3)),
            headOf(system, noteRef(score, 1, 6)),
          ),
          isTrue,
        );
      });

      for (final (reach, last, below) in [
        ('only rests of the second voice', 2, true),
        ('a chord of the second voice', 3, false),
      ]) {
        test('a slur over stems-up notes in a bar of two voices that covers '
            '$reach is drawn ${below ? 'below' : 'above'}', () {
          final base = fill(
            scoreOf([quartersOf(1, 'G4')]),
            0,
            [restOf(11, NoteValue.half), chordOf(12, 'C4'), chordOf(13, 'C4')],
            slot: VoiceSlot.two,
          );
          final score = withSlur(
            base,
            pointAt(base, 0, Moment.zero),
            pointAt(base, 0, at(last - 1, 4)),
          );
          final sheet = sheetOf(score);
          expectInsideBands(sheet);
          final system = sheet.systemAt(0);

          expect(
            (below ? isBelow : isAbove)(
              curvesOf(system).single,
              headOf(system, noteRef(score, 0, 1)),
              headOf(system, noteRef(score, 0, last)),
            ),
            isTrue,
          );
        });
      }

      test('a slur over four bars changes side in every bar when an edit '
          'turns the stems of one of them', () {
        final base = scoreOf([
          for (var bar = 0; bar < 4; bar++) quartersOf(bar * 4 + 1, 'G4'),
        ]);
        final below = withSlur(
          base,
          pointAt(base, 0, Moment.zero),
          pointAt(base, 3, at(3, 4)),
        );
        final above = fill(below, 2, quartersOf(901, 'D5'));
        bool bulgesDown(CurveDraw slur) =>
            slur.control1.y > slur.start.y && slur.control2.y > slur.end.y;
        Iterable<CurveDraw> slursOf(SheetLayout sheet) => [
          for (var i = 0; i < sheet.systemCount; i++)
            ...curvesOf(sheet.systemAt(i)),
        ];

        for (final width in [wide, narrow]) {
          final sheet = sheetOf(below, width: width);
          expect(slursOf(sheet).map(bulgesDown), everyElement(isTrue));

          final turned = sheet.update(above);
          expectSameSheet(turned, sheetOf(above, width: width));
          expect(slursOf(turned).map(bulgesDown), everyElement(isFalse));

          final back = turned.update(below);
          expectSameSheet(back, sheetOf(below, width: width));
          expect(slursOf(back).map(bulgesDown), everyElement(isTrue));
        }
      });
    });

    group('with a side of its own, as a MusicXML file gives it', () {
      for (final (stems, pitches, side) in [
        ('down', ['C5', 'E5', 'D5'], 'below'),
        ('up', ['E4', 'G4', 'F4'], 'above'),
      ]) {
        test('a slur placed $side over stems that point $stems is drawn '
            '$side', () {
          final score = slurredXml([
            pitches,
          ], ' orientation="${side == 'below' ? 'under' : 'over'}"');
          final sheet = sheetOf(score);
          expectInsideBands(sheet);
          final system = sheet.systemAt(0);
          final heads = headsOf(system);

          expect(
            (side == 'below' ? isBelow : isAbove)(
              curvesOf(system).single,
              heads.first,
              heads.last,
            ),
            isTrue,
          );
        });
      }

      test('a slur of a second voice placed above is drawn above', () {
        final base = fill(
          scoreOf([quartersOf(1, 'D5')]),
          0,
          quartersOf(11, 'E4'),
          slot: VoiceSlot.two,
        );
        final score = withSpanner(
          base,
          const Slur(above: true),
          pointAt(base, 0, Moment.zero),
          pointAt(base, 0, at(2, 4)),
          voice: VoiceSlot.two,
        );
        final sheet = sheetOf(score);
        expectInsideBands(sheet);
        final system = sheet.systemAt(0);

        expect(
          isAbove(
            curvesOf(system).single,
            headOf(system, noteRef(score, 0, 11)),
            headOf(system, noteRef(score, 0, 13)),
          ),
          isTrue,
        );
      });

      test('a slur placed below over a barline is drawn below in both bars, '
          'on one system and on two, though a stem in each points down', () {
        final score = slurredXml([
          ['C5', 'G4', 'G4', 'G4'],
          ['G4', 'G4', 'G4', 'C5'],
        ], ' orientation="under"');
        bool bulgesDown(CurveDraw slur) =>
            slur.control1.y > slur.start.y && slur.control2.y > slur.end.y;

        final one = sheetOf(score);
        expectInsideBands(one);
        expect(one.systemCount, 1);
        final system = one.systemAt(0);
        final heads = headsOf(system);
        expect(
          isBelow(curvesOf(system).single, heads.first, heads.last),
          isTrue,
        );

        // The flute's name is shorter than the clarinet's, so both bars fit
        // in `narrow`.
        final two = sheetOf(score, width: 40);
        expectInsideBands(two);
        expect(two.systemCount, 2);
        expect(
          [
            for (var i = 0; i < 2; i++) ...curvesOf(two.systemAt(i)),
          ].map(bulgesDown),
          [true, true],
        );
      });

      test('a slur placed below keeps its side in the bars an update keeps, '
          'when an edit turns the stems of another bar under it', () {
        final below = slurredXml([
          for (var bar = 0; bar < 4; bar++) ['G4', 'G4', 'G4', 'G4'],
        ], ' orientation="under"');
        final turned = fill(below, 2, quartersOf(901, 'D5'));
        bool bulgesDown(CurveDraw slur) =>
            slur.control1.y > slur.start.y && slur.control2.y > slur.end.y;

        for (final width in [wide, narrow]) {
          final sheet = sheetOf(below, width: width).update(turned);

          expectSameSheet(sheet, sheetOf(turned, width: width));
          expect(
            [
              for (var i = 0; i < sheet.systemCount; i++)
                ...curvesOf(sheet.systemAt(i)),
            ].map(bulgesDown),
            everyElement(isTrue),
          );
        }
      });
    });
  });

  group('lines', () {
    final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);

    for (final crescendo in [true, false]) {
      test('a ${crescendo ? 'crescendo' : 'diminuendo'} hairpin is two lines '
          'below the staff meeting at its ${crescendo ? 'start' : 'end'}', () {
        final score = withSpanner(
          base,
          Hairpin(crescendo: crescendo),
          pointAt(base, 0, Moment.zero),
          pointAt(base, 0, at(2, 4)),
        );
        final system = sheetOf(score).systemAt(0);
        final [a, b] = linesOf(system, owner: spanner).toList();
        final (point, open) = crescendo
            ? ((a.from, b.from), (a.to, b.to))
            : ((a.to, b.to), (a.from, b.from));

        expect(point.$1, point.$2);
        expect(open.$1.x, open.$2.x);
        expect(open.$1.y, isNot(open.$2.y));
        expect((open.$1.y + open.$2.y) / 2, closeTo(point.$1.y, 1e-9));
        expect(a.from.x, lessThan(a.to.x));
        expect(min(a.from.y, a.to.y), greaterThan(bottomOf(system)));
      });
    }

    test('an octave line restates its glyph in parentheses after a system '
        'break and hooks down at its end', () {
      final score = withSpanner(
        base,
        const OctaveLine(OctaveShift.up8),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 1, at(3, 4)),
      );
      final sheet = sheetOf(score, width: narrow);
      expect(sheet.systemCount, 2);

      final first = sheet.systemAt(0);
      expect(
        [for (final g in glyphsOf(first, owner: spanner)) g.glyph],
        [Glyph.ottavaAlta],
      );
      final firstLines = linesOf(first, owner: spanner).toList();
      expect(firstLines, hasLength(1));
      expect(firstLines.single.dash, LineDash.dashed);
      expect(firstLines.single.to.x, lessThanOrEqualTo(first.width));

      final second = sheet.systemAt(1);
      final glyphs = glyphsOf(second, owner: spanner).toList()
        ..sort((a, b) => a.origin.x.compareTo(b.origin.x));
      expect(
        [for (final g in glyphs) g.glyph],
        [Glyph.octaveParensLeft, Glyph.ottavaAlta, Glyph.octaveParensRight],
      );
      final dashed = linesOf(second, owner: spanner).where(isHorizontal).single;
      final hook = linesOf(second, owner: spanner).where(isVertical).single;
      expect(dashed.dash, LineDash.dashed);
      expect(dashed.from.x, greaterThan(glyphs.last.bounds.right));
      expect(hook.from.x, dashed.to.x);
      expect(hook.from.y, dashed.from.y);
      expect(hook.to.y, greaterThan(hook.from.y));
      expect(hook.to.y, lessThan(topOf(second)));
    });

    test('a pedal line prints Ped., runs at its baseline below the staff and '
        'hooks up at its end', () {
      final score = withSpanner(
        base,
        const PedalLine(),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(2, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final ped = glyphsOf(system, owner: spanner).single;
      final line = linesOf(system, owner: spanner).where(isHorizontal).single;
      final hook = linesOf(system, owner: spanner).where(isVertical).single;

      expect(ped.glyph, Glyph.keyboardPedalPed);
      expect(ped.bounds.top, greaterThan(bottomOf(system)));
      expect(line.from.y, ped.origin.y);
      expect(line.from.x, greaterThan(ped.bounds.right));
      expect(line.dash, LineDash.solid);
      expect(hook.from.x, line.to.x);
      expect(hook.from.y, line.from.y);
      expect(hook.to.y, lessThan(hook.from.y));
    });

    test('a trill line starts with the trill sign and wiggles to its last '
        'note', () {
      final score = withSpanner(
        base,
        const TrillLine(),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(3, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final sign = glyphsOf(system, owner: spanner).single;
      final run = system.drawables.whereType<GlyphRunDraw>().single;
      final last = headOf(system, noteRef(score, 0, 4));

      expect(sign.glyph, Glyph.ornamentTrill);
      expect(sign.bounds.bottom, lessThanOrEqualTo(topOf(system)));
      expect(run.glyph, Glyph.wiggleTrill);
      expect(run.owner, spanner);
      expect(run.count, greaterThanOrEqualTo(1));
      expect(run.from.y, sign.origin.y);
      expect(run.bounds.left, greaterThan(sign.bounds.right));
      expect(run.to.x, greaterThan(last.left));
      expect(run.bounds.right, lessThanOrEqualTo((last.left + last.right) / 2));
    });

    test('a glissando slopes from the first head to the next', () {
      final low = scoreOf([
        [
          chordOf(1, 'C5'),
          chordOf(2, 'G5'),
          chordOf(3, 'C5'),
          chordOf(4, 'C5'),
        ],
      ]);
      final score = withSpanner(
        low,
        const Glissando(),
        pointAt(low, 0, Moment.zero),
        pointAt(low, 0, at(1, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final line = linesOf(system, owner: spanner).single;
      final from = headOf(system, noteRef(score, 0, 1));
      final to = headOf(system, noteRef(score, 0, 2));

      expect(line.from.x, greaterThanOrEqualTo(from.right));
      expect(line.to.x, lessThanOrEqualTo(to.left));
      expect(line.from.y, closeTo((from.top + from.bottom) / 2, 1e-9));
      expect(line.to.y, closeTo((to.top + to.bottom) / 2, 1e-9));
      expect(line.from.y, greaterThan(line.to.y));
    });

    test('a glissando on one note of a chord runs from that head to the '
        'head it ends on', () {
      String chord(List<(String, int, String)> notes) => [
        for (final (i, (step, octave, mark)) in notes.indexed) ...[
          '<note>${i > 0 ? '<chord/>' : ''}<pitch><step>$step</step>',
          '<octave>$octave</octave></pitch><duration>1</duration>',
          '<type>quarter</type>',
          '${mark.isEmpty ? '' : '<notations>$mark</notations>'}</note>',
        ],
      ].join();
      final score = scoreFromMusicXml(
        '<score-partwise version="4.0"><part-list><score-part id="P1">'
        '<part-name>Flute</part-name></score-part></part-list><part id="P1">'
        '<measure number="1"><attributes><divisions>1</divisions>'
        '<time><beats>4</beats><beat-type>4</beat-type></time>'
        '<clef><sign>G</sign><line>2</line></clef></attributes>'
        '${chord([('C', 4, ''), ('G', 4, '<glissando type="start"/>')])}'
        '${chord([('D', 4, '<glissando type="stop"/>'), ('C', 5, '')])}'
        '<note><rest/><duration>2</duration><type>half</type></note>'
        '</measure></part></score-partwise>',
      );
      final system = sheetOf(score).systemAt(0);
      final line = linesOf(
        system,
        owner: SpannerOwner(score.spanners.single.id),
      ).single;
      final [first, second] = [
        for (final item in score.measures.first.staves.first.voices.first.items)
          if (item case final ChordEvent chord) chord,
      ];
      Box head(ChordEvent chord, int note) => headOf(
        system,
        NoteRef(eventRef(score, 0, chord.id.value), chord.notes[note].id),
      );
      final from = head(first, 1);
      final to = head(second, 0);

      expect(line.from.y, closeTo((from.top + from.bottom) / 2, 1e-9));
      expect(line.to.y, closeTo((to.top + to.bottom) / 2, 1e-9));
      expect(line.from.y, lessThan(line.to.y));
    });

    test('two crossed glissandi from one chord each run between their own '
        'heads, and one whose note is gone runs from the top head', () {
      final plain = scoreOf([
        [
          chordOf(1, 'C4 G4'),
          chordOf(2, 'D4 C5'),
          chordOf(3, 'C5', value: NoteValue.half),
        ],
      ]);
      var score = plain;
      for (final kind in const [
        Glissando(from: NoteId(10), to: NoteId(21)),
        Glissando(from: NoteId(11), to: NoteId(20)),
        Glissando(from: NoteId(999), to: NoteId(20)),
      ]) {
        score = withSpanner(
          score,
          kind,
          pointAt(plain, 0, Moment.zero),
          pointAt(plain, 0, at(1, 4)),
        );
      }
      final system = sheetOf(score).systemAt(0);
      double middle(int event, int note) {
        final head = headOf(
          system,
          NoteRef(eventRef(score, 0, event), NoteId(note)),
        );
        return (head.top + head.bottom) / 2;
      }

      expect(
        [
          for (final spanner in score.spanners)
            switch (linesOf(system, owner: SpannerOwner(spanner.id)).single) {
              LineDraw(:final from, :final to) => (from.y, to.y),
            },
        ],
        [
          (middle(1, 10), middle(2, 21)),
          (middle(1, 11), middle(2, 20)),
          (middle(1, 11), middle(2, 20)),
        ],
      );
    });

    test('a glissando that names no end note runs to the head at its start '
        "note's place in the chord it ends on", () {
      final plain = scoreOf([
        [
          chordOf(1, 'C4 G4'),
          chordOf(2, 'D4 F4 C5'),
          chordOf(3, 'C5', value: NoteValue.half),
        ],
      ]);
      final score = withSpanner(
        plain,
        const Glissando(from: NoteId(10)),
        pointAt(plain, 0, Moment.zero),
        pointAt(plain, 0, at(1, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final to = headOf(
        system,
        NoteRef(eventRef(score, 0, 2), const NoteId(20)),
      );

      expect(
        linesOf(system, owner: spanner).single.to.y,
        closeTo((to.top + to.bottom) / 2, 1e-9),
      );
    });

    test('a glissando that names no end note keeps its end on its head when '
        'a note is added under its start note two bars before', () {
      final plain = scoreOf([
        [chordOf(1, 'G4', value: NoteValue.whole)],
        [],
        [chordOf(2, 'D4 F4 C5', value: NoteValue.whole)],
      ]);
      final score = withSpanner(
        plain,
        const Glissando(),
        pointAt(plain, 0, Moment.zero),
        pointAt(plain, 2, Moment.zero),
      );
      final layout = sheetOf(score);
      final next = switch (EditSession.start(score).run(
        AddToChord(event: eventRef(score, 0, 1), tone: Pitch.parse('E4')),
      )) {
        Applied(:final session) => session.score,
        Refused(:final reason) => throw StateError('refused: $reason'),
      };
      double endOf(SheetLayout sheet) => [
        for (var i = 0; i < sheet.systemCount; i++)
          ...linesOf(sheet.systemAt(i), owner: spanner),
      ].last.to.y;
      double middle(SheetLayout sheet, int note) {
        final head = [
          for (var i = 0; i < sheet.systemCount; i++)
            ...glyphsOf(
              sheet.systemAt(i),
              owner: ElementOwner(
                NoteRef(eventRef(score, 2, 2), NoteId(note)),
              ),
            ),
        ].single.bounds;
        return (head.top + head.bottom) / 2;
      }

      final updated = layout.update(next);

      expect(endOf(layout), closeTo(middle(layout, 20), 1e-9));
      expect(endOf(updated), closeTo(middle(updated, 20), 1e-9));
      expectSameSheet(updated, sheetOf(next));
    });

    test('a glissando of voice two runs to the voice-one head it names, '
        'past the note its own voice plays under that head', () {
      final plain = fill(
        scoreOf([
          [
            chordOf(1, 'C5'),
            chordOf(2, 'D5'),
            const RestEvent(id: EventId(3), value: NoteValue.half),
          ],
        ]),
        0,
        [
          chordOf(4, 'E4'),
          chordOf(5, 'F4'),
          const RestEvent(id: EventId(6), value: NoteValue.half),
        ],
        slot: VoiceSlot.two,
      );
      final score = withSpanner(
        plain,
        const Glissando(from: NoteId(40), to: NoteId(20)),
        pointAt(plain, 0, Moment.zero),
        pointAt(plain, 0, at(1, 4)),
        voice: VoiceSlot.two,
      );
      final system = sheetOf(score).systemAt(0);
      final line = linesOf(system, owner: spanner).single;
      double middle(int event) {
        final head = headOf(system, noteRef(score, 0, event));
        return (head.top + head.bottom) / 2;
      }

      expect(line.from.y, closeTo(middle(4), 1e-9));
      expect(line.to.y, closeTo(middle(2), 1e-9));
      expect(line.to.x, lessThan(headOf(system, noteRef(score, 0, 2)).left));
    });

    test('a slur or glissando of voice two that ends where its voice has a '
        'gap runs to the note a third voice starts there, not back to the '
        'note voice one has held since before it', () {
      var plain = scoreOf([
        [chordOf(1, 'C5', value: NoteValue.whole)],
      ]);
      plain = fill(plain, 0, [
        chordOf(2, 'E4'),
        chordOf(3, 'F4'),
        Gap(len(1, 2)),
      ], slot: VoiceSlot.two);
      plain = fill(plain, 0, [
        Gap(len(1, 2)),
        chordOf(4, 'G4'),
        Gap(len(1, 4)),
      ], slot: VoiceSlot.three);
      Score joined(SpannerKind kind) => withSpanner(
        plain,
        kind,
        pointAt(plain, 0, at(1, 4)),
        pointAt(plain, 0, at(1, 2)),
        voice: VoiceSlot.two,
      );

      final bar = plain.measures.first;
      final slurred = joined(const Slur()).measureView(bar.id);
      expect(
        pieceEnd(slurred.spanners.single, bar.length),
        (at: at(1, 2), event: const EventId(4)),
      );

      final score = joined(const Glissando());
      final system = sheetOf(score).systemAt(0);
      final line = linesOf(system, owner: spanner).single;
      final from = headOf(system, noteRef(score, 0, 3));
      final to = headOf(system, noteRef(score, 0, 4));
      final curve = curvesOf(sheetOf(joined(const Slur())).systemAt(0)).single;
      expect(curve.start.x, inInclusiveRange(from.left, from.right));
      expect(curve.end.x, inInclusiveRange(to.left, to.right));
      expect(line.from.x, greaterThan(from.right));
      expect(line.to.x, lessThan(to.left));
      expect(line.from.x, lessThan(line.to.x));
      expect(line.to.y, closeTo((to.top + to.bottom) / 2, 1e-9));
    });

    test('a slur of voice two that ends where its voice has a gap stays on '
        'the note voice one holds there when that note starts with its first '
        'note, though a third voice starts a note there', () {
      var score = scoreOf([
        [
          chordOf(1, 'C5'),
          chordOf(2, 'D5', value: const NoteValue(DurationBase.half, dots: 1)),
        ],
      ]);
      score = fill(score, 0, [
        Gap(len(1, 4)),
        chordOf(3, 'F4'),
        Gap(len(1, 2)),
      ], slot: VoiceSlot.two);
      score = fill(score, 0, [
        Gap(len(1, 2)),
        chordOf(4, 'G4'),
        Gap(len(1, 4)),
      ], slot: VoiceSlot.three);
      score = withSpanner(
        score,
        const Slur(),
        pointAt(score, 0, at(1, 4)),
        pointAt(score, 0, at(1, 2)),
        voice: VoiceSlot.two,
      );

      final bar = score.measures.first;
      final view = score.measureView(bar.id);
      expect(
        pieceEnd(view.spanners.single, bar.length),
        (at: at(1, 4), event: const EventId(2)),
      );
    });

    test('a slur of voice two that ends where its voice has a gap runs to '
        'the note a third voice starts there, not to a tied part of the note '
        'voice one has held since before it', () {
      var score = scoreOf([
        [
          chordOf(1, 'B4'),
          chordOf(2, 'C5', tie: true),
          chordOf(5, 'C5', value: NoteValue.half),
        ],
      ]);
      score = fill(score, 0, [
        Gap(len(1, 2)),
        chordOf(3, 'F4'),
        Gap(len(1, 4)),
      ], slot: VoiceSlot.two);
      score = fill(score, 0, [
        Gap(len(3, 4)),
        chordOf(4, 'G4'),
      ], slot: VoiceSlot.three);
      score = withSpanner(
        score,
        const Slur(),
        pointAt(score, 0, at(1, 2)),
        pointAt(score, 0, at(3, 4)),
        voice: VoiceSlot.two,
      );

      final system = sheetOf(score).systemAt(0);
      final to = headOf(system, noteRef(score, 0, 4));
      expect(
        curvesOf(system).singleWhere((curve) => curve.owner == spanner).end.x,
        inInclusiveRange(to.left, to.right),
      );
    });

    test('a tempo line prints its text above the staff and dashes on from '
        'it', () {
      final score = withSpanner(
        base,
        const TempoLine(text: 'rit.', factor: 0.5),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(2, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final label = textsOf(system, 'rit.').single;
      final line = linesOf(system, owner: spanner).single;

      expect(label.owner, spanner);
      expect(label.bounds.bottom, lessThanOrEqualTo(topOf(system)));
      expect(line.dash, LineDash.dashed);
      expect(line.from.x, greaterThanOrEqualTo(label.bounds.right));
      expect(line.from.x, lessThan(line.to.x));
      expect(
        line.from.y,
        inInclusiveRange(label.bounds.top, label.bounds.bottom),
      );
    });

    test("what a line starts with on a system's last beat stays inside the "
        'system, which grows to hold it. A sign that fits after the beat '
        'starts at the beat, and one that does not ends at the end of the '
        'bar', () {
      const long = 'Allegro ma non troppo, con brio e sempre cantabile';
      var score = base;
      for (final kind in const <SpannerKind>[
        TempoLine(text: long, factor: 0.5),
        PedalLine(),
        OctaveLine(OctaveShift.up8),
        TrillLine(),
      ]) {
        score = withSpanner(
          score,
          kind,
          pointAt(score, 0, at(3, 4)),
          pointAt(score, 1, at(2, 4)),
        );
      }
      final sheet = sheetOf(score, width: narrow);
      final first = sheet.systemAt(0);
      final beat = headOf(first, noteRef(score, 0, 4));
      final text = textsOf(first, long).single;
      final signs = <Drawable>[
        for (var id = 901; id <= 903; id++)
          glyphsOf(first, owner: SpannerOwner(SpannerId(id))).single,
      ];

      expect(first.width, greaterThan(narrow));
      expect(text.bounds.right, lessThanOrEqualTo(first.width + 1e-9));
      expect(text.bounds.left, lessThan(beat.left));
      expect(
        text.bounds.left,
        greaterThanOrEqualTo(headOf(first, noteRef(score, 0, 1)).left - 1e-9),
      );
      for (final sign in signs) {
        expect(
          sign.bounds.left,
          greaterThanOrEqualTo(beat.left - 1e-9),
          reason: '$sign',
        );
        expect(
          sign.bounds.right,
          lessThanOrEqualTo(first.width + 1e-9),
          reason: '$sign',
        );
      }
    });

    test('an octave line restates its glyph before the first note of a '
        'system too narrow for the row, and the system grows to hold it', () {
      var score = blankScore(key: const KeySignature(7));
      for (final bar in [0, 1]) {
        score = fill(score, bar, [
          chordOf(bar + 1, 'C#5', value: NoteValue.whole),
        ]);
      }
      score = withSpanner(
        score,
        const OctaveLine(OctaveShift.up8),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 1, at(2, 4)),
      );
      final sheet = sheetOf(score, width: tiny);
      expect(sheet.systemCount, 2);

      final second = sheet.systemAt(1);
      final row = glyphsOf(second, owner: spanner).toList()
        ..sort((a, b) => a.origin.x.compareTo(b.origin.x));
      final headEnd = glyphsOf(second).map((g) => g.bounds.right).reduce(max);
      final note = headOf(second, noteRef(score, 1, 2));

      expect(row, hasLength(3));
      expect(row.first.bounds.left, greaterThanOrEqualTo(headEnd));
      expect(row.last.bounds.right, lessThanOrEqualTo(note.left + 1e-9));
      expect(row.last.bounds.right, lessThanOrEqualTo(second.width + 1e-9));
    });
    test('a hairpin lies between the staff and a pedal line under the same '
        'notes', () {
      final pedalled = withSpanner(
        base,
        const PedalLine(),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(2, 4)),
      );
      final score = withSpanner(
        pedalled,
        const Hairpin(crescendo: true),
        pointAt(base, 0, Moment.zero),
        pointAt(base, 0, at(2, 4)),
      );
      final system = sheetOf(score).systemAt(0);
      final hairpin = linesOf(
        system,
        owner: const SpannerOwner(SpannerId(901)),
      );
      final ped = glyphsOf(system, owner: spanner).single;

      expect(hairpin, hasLength(2));
      for (final line in hairpin) {
        expect(max(line.from.y, line.to.y), lessThan(ped.bounds.top));
        expect(min(line.from.y, line.to.y), greaterThan(bottomOf(system)));
      }
    });
  });

  group('voltas', () {
    final thickness = style.font.defaults.repeatEndingLineThickness;

    Iterable<LineDraw> bracketOf(SystemLayout system) => linesOf(system).where(
      (line) =>
          line.thickness == thickness &&
          max(line.from.y, line.to.y) <= topOf(system),
    );

    test('a volta has its label, its line over the bar and both hooks', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final score = applied(
        EditSession.start(base).run(
          SetVolta(base.measures[0].id, base.measures[0].id, const Volta([1])),
        ),
      ).score;
      final system = sheetOf(score).systemAt(0);
      final bar = system.bars[0];
      final line = bracketOf(system).where(isHorizontal).single;
      final hooks = bracketOf(system).where(isVertical).toList()
        ..sort((a, b) => a.from.x.compareTo(b.from.x));
      final label = textsOf(system, '1.').single;

      expect(line.from.x, closeTo(bar.left, 1e-9));
      expect(line.to.x, closeTo(bar.right, 1e-9));
      expect(line.from.y, lessThan(topOf(system)));
      expect(hooks, hasLength(2));
      expect(hooks.first.from.x, closeTo(bar.left + thickness / 2, 1e-9));
      expect(hooks.last.from.x, closeTo(bar.right - thickness / 2, 1e-9));
      for (final hook in hooks) {
        expect(hook.from.y, line.from.y);
        expect(hook.to.y - hook.from.y, greaterThanOrEqualTo(2));
      }
      expect(label.bounds.left, greaterThanOrEqualTo(bar.left));
      expect(label.bounds.top, greaterThanOrEqualTo(line.from.y));
      expect(label.bounds.bottom, lessThanOrEqualTo(hooks.first.to.y));
    });

    test('a volta continued on the next system has neither label nor left '
        'hook', () {
      final base = scoreOf([
        quartersOf(1, 'C5'),
        quartersOf(5, 'C5'),
        quartersOf(9, 'C5'),
      ]);
      final score = applied(
        EditSession.start(base).run(
          SetVolta(base.measures[0].id, base.measures[1].id, const Volta([1])),
        ),
      ).score;
      final sheet = sheetOf(score, width: narrow);
      expect(sheet.systemOf(score.measures[1].id), 1);

      final first = sheet.systemAt(0);
      expect(textsOf(first, '1.'), hasLength(1));
      final opening = bracketOf(first).where(isVertical).single;
      expect(opening.from.x, closeTo(first.bars[0].left + thickness / 2, 1e-9));

      final second = sheet.systemAt(1);
      expect(textsOf(second, '1.'), isEmpty);
      final closing = bracketOf(second).where(isVertical).single;
      expect(
        closing.from.x,
        closeTo(second.bars[0].right - thickness / 2, 1e-9),
      );
      expect(
        bracketOf(second).where(isHorizontal).single.from.x,
        closeTo(second.bars[0].left, 1e-9),
      );
    });
    test('an open volta has no hook where it ends', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final score = applied(
        EditSession.start(base).run(
          SetVolta(
            base.measures[1].id,
            base.measures[1].id,
            const Volta([2], open: true),
          ),
        ),
      ).score;
      final system = sheetOf(score).systemAt(0);
      final bar = system.bars[1];
      final hook = bracketOf(system).where(isVertical).single;

      expect(hook.from.x, closeTo(bar.left + thickness / 2, 1e-9));
      expect(
        bracketOf(system).where(isHorizontal).single.to.x,
        closeTo(bar.right, 1e-9),
      );
    });

    test('two voltas side by side are two brackets, each with its label', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final first = applied(
        EditSession.start(base).run(
          SetVolta(base.measures[0].id, base.measures[0].id, const Volta([1])),
        ),
      );
      final score = applied(
        first.run(
          SetVolta(base.measures[1].id, base.measures[1].id, const Volta([2])),
        ),
      ).score;
      final system = sheetOf(score).systemAt(0);
      final lines = bracketOf(system).where(isHorizontal).toList()
        ..sort((a, b) => a.from.x.compareTo(b.from.x));

      expect(lines, hasLength(2));
      expect(lines.first.to.x, closeTo(system.bars[0].right, 1e-9));
      expect(lines.last.from.x, closeTo(system.bars[1].left, 1e-9));
      expect(bracketOf(system).where(isVertical), hasLength(4));
      expect(textsOf(system, '1.'), hasLength(1));
      expect(textsOf(system, '2.'), hasLength(1));
    });

    test('a volta before a clef change ends over the barline, above the '
        'clef that stands before it', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final [first, second] = barIds(base);
      final score =
          [
            SetVolta(first, first, const Volta([1])),
            SetVolta(second, second, const Volta([2])),
            SetClef(
              staff: base.staves.single.id,
              at: ScorePoint(second, Moment.zero),
              clef: Clef.bass,
            ),
          ].fold(
            base,
            (score, edit) => applied(EditSession.start(score).run(edit)).score,
          );
      final system = sheetOf(score).systemAt(0);
      final clef = glyphsOf(
        system,
      ).singleWhere((glyph) => glyph.glyph == Glyph.fClefChange).bounds;
      final barline = linesOf(system).singleWhere(
        (line) =>
            isVertical(line) &&
            line.from.y >= topOf(system) &&
            line.from.x > clef.right &&
            line.from.x < system.bars[1].left,
      );
      final lines = bracketOf(system).where(isHorizontal).toList()
        ..sort((a, b) => a.from.x.compareTo(b.from.x));
      final hooks = bracketOf(system).where(isVertical).toList()
        ..sort((a, b) => a.from.x.compareTo(b.from.x));

      expect(lines.first.to.x, closeTo(barline.bounds.left, 1e-9));
      expect(lines.first.from.y, lessThan(clef.top));
      expect(hooks[1].bounds.left, greaterThan(clef.right));
      expect(hooks[1].to.y, lessThan(clef.top));
      expect(lines.last.from.x, closeTo(system.bars[1].left, 1e-9));
    });

    test('a volta over the first bar of a system clears the clef', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'C5')]);
      final score = applied(
        EditSession.start(base).run(
          SetVolta(base.measures[0].id, base.measures[0].id, const Volta([1])),
        ),
      ).score;
      final system = sheetOf(score).systemAt(0);
      final clef = glyphsOf(
        system,
      ).firstWhere((glyph) => glyph.glyph == Glyph.gClef);
      final label = textsOf(system, '1.').single;
      final hook = bracketOf(system).where(isVertical).first;

      expect(clef.bounds.top, lessThan(topOf(system)));
      expect(label.bounds.bottom, lessThanOrEqualTo(clef.bounds.top));
      expect(hook.to.y, lessThanOrEqualTo(clef.bounds.top));
    });
    test('a volta label wider than its bar widens the bar to hold it', () {
      final base = scoreOf([
        [chordOf(1, 'C5', value: NoteValue.whole)],
        [chordOf(2, 'C5', value: NoteValue.whole)],
      ]);
      final id = base.measures[1].id;
      final score = applied(
        EditSession.start(
          base,
        ).run(SetVolta(id, id, const Volta([1, 2, 3, 4, 5]))),
      ).score;

      for (final width in [tiny, narrow, wide]) {
        final sheet = sheetOf(score, width: width);
        final system = sheet.systemAt(sheet.systemOf(id)!);
        final bar = system.bars.singleWhere((bar) => bar.measure == id);
        final label = textsOf(system, '1, 2, 3, 4, 5.').single;

        expect(label.bounds.left, greaterThanOrEqualTo(bar.left));
        expect(label.bounds.right, lessThanOrEqualTo(bar.right));
        expectInsideBands(sheet);
      }
    });

    test('the bar number stands above a volta bracket that a later bar '
        'raised', () {
      final base = scoreOf([quartersOf(1, 'C5'), quartersOf(5, 'A6')]);
      final score = applied(
        EditSession.start(base).run(
          SetVolta(base.measures[0].id, base.measures[1].id, const Volta([1])),
        ),
      ).score;
      final sheet = sheetOf(score);
      final system = sheet.systemAt(0);
      expect(system.bars, hasLength(2));
      final line = bracketOf(system).where(isHorizontal).single;
      final number = sheet.labelOf(0)!;

      expect(
        number.bounds.bottom,
        lessThanOrEqualTo(line.from.y - thickness / 2),
      );
      expectInsideBands(sheet);
    });
  });

  test('a chord symbol, a dynamic and a label stand clear of the tie that '
      'runs under or over them', () {
    Score tied(
      String pitch, {
      StaffDirection? direction,
      NavigationMark? navigation,
    }) {
      final score = scoreOf([
        [
          chordOf(1, pitch, value: NoteValue.half, tie: true),
          chordOf(2, pitch, value: NoteValue.half, tie: navigation != null),
        ],
        [chordOf(3, pitch, value: NoteValue.whole)],
      ]);
      final column = score.measures.first;
      final staff = column.staves.first;
      return score.copyWith(
        measures: Seq([
          column
              .withStaff(
                staff.copyWith(
                  directions: Seq([?direction]),
                ),
              )
              .copyWith(
                navigation: Seq([?navigation]),
              ),
          score.measures.last,
        ]),
      );
    }

    final high = sheetOf(
      tied(
        'A5',
        direction: ChordSymbol(at(1, 4), root: const PitchName(Step.c)),
      ),
    ).systemAt(0);
    expect(
      textsOf(high, 'C').single.bounds.bottom,
      lessThanOrEqualTo(ysOf(curvesOf(high).single).reduce(min)),
    );

    final low = sheetOf(
      tied('C4', direction: DynamicMark(at(1, 4), Dynamic.p)),
    ).systemAt(0);
    expect(
      glyphsOf(
        low,
      ).singleWhere((glyph) => glyph.glyph == Glyph.dynamicPiano).bounds.top,
      greaterThanOrEqualTo(ysOf(curvesOf(low).single).reduce(max)),
    );

    final leaving = sheetOf(
      tied('A5', navigation: const Fine()),
    ).systemAt(0);
    final label = textsOf(leaving, 'Fine').single.bounds;
    final under = curvesOf(
      leaving,
    ).where((tie) => tie.end.x > label.left && tie.start.x < label.right);
    expect(under, isNotEmpty);
    expect(label.bottom, lessThanOrEqualTo(under.expand(ysOf).reduce(min)));
  });

  test('a tempo mark and a rehearsal mark stand outside a slur and an octave '
      'line over the same notes', () {
    final blank = scoreOf([quartersOf(1, 'C5')]);
    final marked = blank.copyWith(
      measures: Seq([
        blank.measures.first.copyWith(
          tempos: Seq([
            const TempoMark(
              offset: Moment.zero,
              tempo: Tempo(120),
              text: 'Vivo',
              showMetronome: false,
            ),
          ]),
          rehearsal: () => 'A',
        ),
      ]),
    );
    final slurred = withSlur(
      marked,
      pointAt(marked, 0, Moment.zero),
      pointAt(marked, 0, at(3, 4)),
    );
    final score = withSpanner(
      slurred,
      const OctaveLine(OctaveShift.up8),
      pointAt(marked, 0, Moment.zero),
      pointAt(marked, 0, at(3, 4)),
    );
    final system = sheetOf(score).systemAt(0);
    final slur = curvesOf(system).single;
    final line = linesOf(
      system,
      owner: const SpannerOwner(SpannerId(901)),
    ).first;
    final lowestMark = [
      textsOf(system, 'Vivo').single,
      textsOf(system, 'A').single,
    ].map((mark) => mark.bounds.bottom).reduce(min);

    expect(lowestMark, lessThanOrEqualTo(slur.bounds.top));
    expect(lowestMark, lessThanOrEqualTo(line.from.y));
    expect(
      topOf(system) - slur.start.y,
      lessThan(slurRise),
      reason: 'the slur starts at the staff and not over the marks',
    );
  });

  group('a system that ends with a courtesy signature', () {
    for (final (name, change, mark) in [
      (
        'key signature',
        (Score score) =>
            SetKey(from: score.measures[1].id, key: const KeySignature(3)),
        Glyph.accidentalSharp,
      ),
      (
        'clef',
        (Score score) => SetClef(
          staff: score.staves.single.id,
          at: ScorePoint(score.measures[1].id, Moment.zero),
          clef: Clef.bass,
        ),
        Glyph.fClefChange,
      ),
    ]) {
      test('a tie, a slur and a hairpin leaving the system stop before the '
          'courtesy $name', () {
        var score = scoreOf([
          [...quartersOf(1, 'C5').take(3), chordOf(4, 'C5', tie: true)],
          quartersOf(5, 'C5'),
        ]);
        score = applied(EditSession.start(score).run(change(score))).score;
        score = withSlur(
          score,
          pointAt(score, 0, at(1, 4)),
          pointAt(score, 1, at(1, 4)),
        );
        score = withSpanner(
          score,
          const Hairpin(crescendo: true),
          pointAt(score, 0, at(1, 4)),
          pointAt(score, 1, at(1, 4)),
        );
        final sheet = sheetOf(score, width: narrow);
        expect(sheet.systemCount, 2);
        final system = sheet.systemAt(0);
        final courtesy = glyphsOf(system)
            .where((glyph) => glyph.glyph == mark)
            .map((glyph) => glyph.bounds.left)
            .where((left) => left >= system.bars.single.right - 1e-9)
            .reduce(min);

        expect(curvesOf(system), hasLength(2));
        for (final curve in curvesOf(system)) {
          expect(curve.bounds.right, lessThanOrEqualTo(courtesy));
        }
        final hairpin = linesOf(
          system,
          owner: const SpannerOwner(SpannerId(901)),
        );
        expect(hairpin, hasLength(2));
        for (final line in hairpin) {
          expect(line.to.x, lessThanOrEqualTo(courtesy));
        }
      });
    }
    test('on a staff without the courtesy clef, a tie, a slur and a hairpin '
        'leaving the system end where they end with no clef, and on the '
        'staff with it a tie stops before the clef', () {
      List<VoiceItem> tied(int first) => [
        ...quartersOf(first, 'C5').take(3),
        chordOf(first + 3, 'C5', tie: true),
      ];
      SystemLayout firstSystem({required bool clef}) {
        var score = bars.scoreOf([
          [bars.staffOf(tied(1)), bars.staffOf(tied(11))],
          [
            bars.staffOf(quartersOf(5, 'C5')),
            bars.staffOf(quartersOf(15, 'C5')),
          ],
        ]);
        if (clef) {
          score = applied(
            EditSession.start(score).run(
              SetClef(
                staff: score.staves[1].id,
                at: ScorePoint(score.measures[1].id, Moment.zero),
                clef: Clef.bass,
              ),
            ),
          ).score;
        }
        score = withSlur(
          score,
          pointAt(score, 0, at(1, 4)),
          pointAt(score, 1, at(1, 4)),
        );
        score = withSpanner(
          score,
          const Hairpin(crescendo: true),
          pointAt(score, 0, at(1, 4)),
          pointAt(score, 1, at(1, 4)),
        );
        final sheet = sheetOf(score, width: narrow);
        expect(sheet.systemCount, 2);
        return sheet.systemAt(0);
      }

      double between(SystemLayout system) =>
          (system.staves[0].top + staffHeight + system.staves[1].top) / 2;
      List<double> upperEnds(SystemLayout system) => [
        for (final curve in curvesOf(system))
          if (curve.bounds.bottom < between(system))
            system.width - curve.bounds.right,
        for (final line in linesOf(
          system,
          owner: const SpannerOwner(SpannerId(901)),
        ))
          system.width - line.to.x,
      ]..sort();

      final plain = firstSystem(clef: false);
      final changed = firstSystem(clef: true);
      final clef = glyphsOf(
        changed,
      ).singleWhere((glyph) => glyph.glyph == Glyph.fClefChange).bounds;
      final lowerTie = curvesOf(
        changed,
      ).singleWhere((curve) => curve.bounds.top > between(changed));

      expect(clef.top, greaterThan(between(changed)));
      expect(upperEnds(changed), hasLength(4));
      expect(
        upperEnds(changed),
        pairwiseCompare(
          upperEnds(plain),
          (double a, double b) => (a - b).abs() < 1e-9,
          'the same distance from the system end',
        ),
      );
      expect(lowerTie.bounds.right, lessThanOrEqualTo(clef.left));
    });
  });

  group('pieces', () {
    test('pieceStart and pieceEnd agree with the model over random edits', () {
      var compared = 0;
      for (final seed in [1, 2, 3, 4]) {
        final random = Random(seed);
        var score = blankScore(parts: const [clarinet, piano, drums], bars: 24);
        // The event in the spanner's voice at that end of it, or for a
        // glissando that names a note there, the chord of any voice that
        // holds the note.
        TimedEvent? anchorAt(Spanner spanner, {required bool last}) {
          final at = last ? spanner.last : spanner.first;
          final named = switch (spanner.kind) {
            Glissando(:final from, :final to) => last ? to : from,
            _ => null,
          };
          final own = spanner.voice ?? VoiceSlot.one;
          final events = [
            for (final voice in VoiceSlot.values)
              score.anchorAt(spanner.staff, voice, at),
          ];
          return events.nonNulls
                  .where(
                    (timed) => switch (timed.event) {
                      ChordEvent(:final notes) => notes.any(
                        (note) => note.id == named,
                      ),
                      _ => false,
                    },
                  )
                  .firstOrNull ??
              events[VoiceSlot.values.indexOf(own)];
        }

        for (var step = 0; step < 200; step++) {
          score = randomEditOrMore(score, random);
          for (final measure in score.measures) {
            final view = score.measureView(measure.id);
            for (final segment in view.spanners) {
              final spanner = segment.spanner;
              final staff = view.staves
                  .where((staff) => staff.source.staff == spanner.staff)
                  .firstOrNull;
              if (staff == null) {
                continue;
              }
              compared++;
              final start = pieceStart(segment);
              final end = pieceEnd(segment, measure.length);
              final reason = 'seed $seed step $step ${spanner.kind}';
              if (!segment.startsHere) {
                expect(start, (at: Moment.zero, event: null), reason: reason);
              } else if (spanner.kind.joinsNotes || spanner.kind is TrillLine) {
                final anchor = anchorAt(spanner, last: false);
                expect(start.event, anchor?.event.id, reason: reason);
                expect(start.at, anchor?.onset, reason: reason);
              } else {
                expect(start, (
                  at: spanner.first.offset,
                  event: null,
                ), reason: reason);
              }
              if (!segment.endsHere) {
                expect(end, (
                  at: Moment.zero + measure.length,
                  event: null,
                ), reason: reason);
              } else if (spanner.kind.joinsNotes || spanner.kind is TrillLine) {
                final anchor = anchorAt(spanner, last: true);
                expect(end.event, anchor?.event.id, reason: reason);
                expect(end.at, anchor?.onset, reason: reason);
              } else {
                expect(end, (
                  at: score.lineEnd(spanner),
                  event: null,
                ), reason: reason);
              }
            }
          }
        }
      }
      expect(compared, greaterThan(1000));
    });
  });
}
