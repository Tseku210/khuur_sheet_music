import 'dart:math' show log;

import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:test/test.dart';

import 'support.dart';

/// A blank 4/4 score of [bars] bars with [marks] applied, keyed by 1-based
/// bar number.
Score marked(
  int bars,
  Map<int, MeasureColumn Function(MeasureColumn column)> marks,
) {
  var score = blankScore(bars: bars);
  for (final MapEntry(key: number, value: change) in marks.entries) {
    score = changeBar(score, number - 1, change);
  }
  return score;
}

MeasureColumn Function(MeasureColumn) repeatStart() =>
    (c) => c.copyWith(repeatStart: true);

MeasureColumn Function(MeasureColumn) repeatEnd([int times = 2]) =>
    (c) => c.copyWith(repeatEnd: () => RepeatEnd(times: times));

MeasureColumn Function(MeasureColumn) ending(
  List<int> endings, {
  bool repeat = false,
}) =>
    (c) => c.copyWith(
      volta: () => Volta(endings),
      repeatEnd: repeat ? () => const RepeatEnd() : null,
    );

MeasureColumn Function(MeasureColumn) navigation(
  List<NavigationMark> marks,
) =>
    (c) => c.copyWith(navigation: Seq(marks));

MeasureColumn Function(MeasureColumn) tempos(List<TempoMark> marks) =>
    (c) => c.copyWith(tempos: Seq(marks));

PlaybackScript compiled(
  Score score, [
  PlaybackOptions options = const PlaybackOptions(),
]) => PlaybackCompiler().compile(score, options);

/// The play order as 1-based bar numbers, with `#pass` from the second
/// time a bar plays.
List<String> played(
  Score score, [
  PlaybackOptions options = const PlaybackOptions(),
]) => [
  for (final bar in compiled(score, options).bars)
    '${score.indexOf(bar.measure) + 1}${bar.pass == 1 ? '' : '#${bar.pass}'}',
];

/// Each played bar's (start, end) in seconds, rounded to milliseconds.
List<(double, double)> timings(
  Score score, [
  PlaybackOptions options = const PlaybackOptions(),
]) => [
  for (final bar in compiled(score, options).bars) (ms(bar.start), ms(bar.end)),
];

double ms(double seconds) => (seconds * 1000).roundToDouble() / 1000;

/// Each note in `[from, to)` as (start, duration, key, channel, source
/// event id), times rounded to milliseconds.
List<(double, double, int, int, int)> notes(
  PlaybackScript script, [
  double from = 0,
  double to = double.infinity,
]) => [
  for (final note in script.notesBetween(from, to))
    (
      ms(note.start),
      ms(note.duration),
      note.key,
      note.channel,
      note.source.id.value,
    ),
];

List<int> sources(PlaybackScript script, double seconds) => [
  for (final ref in script.playingAt(seconds)) ref.id.value,
];

ChordEvent quarters(int id, String pitches) => chordOf(id, pitches);

ChordEvent halves(int id, String pitches, {bool tie = false}) =>
    chordOf(id, pitches, value: NoteValue.half, tie: tie);

ChordEvent wholes(int id, String pitches, {bool tie = false}) =>
    chordOf(id, pitches, value: NoteValue.whole, tie: tie);

/// A score of [bars] bars of four C4 quarters on the first staff, with ids
/// 10 × bar + beat, both 1-based.
Score beats(int bars, {List<PartTemplate> parts = const [morinKhuur]}) {
  var score = blankScore(parts: parts, bars: bars);
  for (var i = 0; i < bars; i++) {
    score = fill(score, i, [
      for (var beat = 1; beat <= 4; beat++) quarters(10 * (i + 1) + beat, 'C4'),
    ]);
  }
  return score;
}

/// [score] with [marks] as the dynamics of one staff in bar [bar], counted
/// from 0.
Score withDynamics(
  Score score,
  int bar,
  Map<Moment, Dynamic> marks, {
  int staff = 0,
}) => changeBar(
  score,
  bar,
  (column) => column.withStaff(
    column.staves[staff].copyWith(
      directions: Seq([
        for (final MapEntry(key: offset, value: level) in marks.entries)
          DynamicMark(offset, level),
      ]),
    ),
  ),
);

/// [score] with a line or hairpin of [kind] on one staff, the first by
/// default.
Score withLine(
  Score score,
  SpannerKind kind,
  ScorePoint first,
  ScorePoint last, {
  int staff = 0,
}) => score.copyWith(
  spanners: Seq([
    ...score.spanners,
    Spanner(
      id: SpannerId(800 + score.spanners.length),
      kind: kind,
      staff: score.staves[staff].id,
      first: first,
      last: last,
    ),
  ]),
);

/// How long each note sounds, in script order, rounded to milliseconds.
List<double> lengths(PlaybackScript script) => [
  for (final note in script.notesBetween(0, double.infinity)) ms(note.duration),
];

/// [score] with a pedal line on one staff, the first by default. The line
/// covers the voice-one event its [last] point falls in.
Score pedalled(
  Score score,
  ScorePoint first,
  ScorePoint last, {
  int staff = 0,
}) => withLine(score, const PedalLine(), first, last, staff: staff);

/// [beats] with bar one at 60 quarters a minute, where a quarter lasts a
/// second.
Score at60(int bars, {List<PartTemplate> parts = const [morinKhuur]}) =>
    changeBar(
      beats(bars, parts: parts),
      0,
      tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(60))]),
    );

/// [score] with a tempo line of [factor] from [from] to [to], each a bar
/// counted from 0 and an offset in it.
Score withTempoLine(
  Score score,
  double factor,
  (int, Moment) from,
  (int, Moment) to, {
  int staff = 0,
}) => withLine(
  score,
  TempoLine(text: factor < 1 ? 'rit.' : 'accel.', factor: factor),
  pointAt(score, from.$1, from.$2),
  pointAt(score, to.$1, to.$2),
  staff: staff,
);

/// How loud each note starts, as [sounded].
List<int> velocities(PlaybackScript script) => [
  for (final note in script.notesBetween(0, double.infinity))
    sounded(script, note),
];

/// Each source event id with how loud it starts, as [sounded].
Map<int, int> loudness(PlaybackScript script) => {
  for (final note in script.notesBetween(0, double.infinity))
    note.source.id.value: sounded(script, note),
};

ChordEvent withMarks(ChordEvent chord, Set<Articulation> marks) =>
    chord.copyWith(articulations: marks);

/// A score of one bar per entry of [bars] at 80 quarters a minute, where a
/// 32nd lasts 0.09375 seconds.
Score at80(
  List<List<VoiceItem>> bars, {
  KeySignature key = KeySignature.cMajor,
  Meter meter = Meter.fourFour,
}) {
  var score = blankScore(bars: bars.length, key: key, meter: meter);
  for (final (i, items) in bars.indexed) {
    score = fill(score, i, items);
  }
  return changeBar(
    score,
    0,
    tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(80))]),
  );
}

/// Each note as (start, key, source event id), the start rounded to
/// milliseconds.
List<(double, int, int)> attacks(PlaybackScript script) => [
  for (final note in script.notesBetween(0, double.infinity))
    (ms(note.start), note.key, note.source.id.value),
];

GraceChord grace(
  int id,
  String pitch, {
  GraceKind kind = GraceKind.acciaccatura,
  NoteValue value = NoteValue.eighth,
  bool tie = false,
}) => GraceChord(
  id: EventId(id),
  kind: kind,
  value: value,
  notes: Seq([
    PitchedNote(id: NoteId(id * 10), pitch: Pitch.parse(pitch), tie: tie),
  ]),
);

ChordEvent ornamented(ChordEvent chord, Ornament ornament) =>
    chord.copyWith(ornament: () => ornament);

/// Where [script] is at [seconds], as the 1-based bar number, the pass and
/// the whole notes into the bar, rounded to a billionth. Null when nothing
/// plays then.
(int, int, double)? reached(
  Score score,
  PlaybackScript script,
  double seconds,
) {
  final point = script.pointAt(seconds);
  return point == null
      ? null
      : (
          score.indexOf(point.bar.measure) + 1,
          point.bar.pass,
          (point.offset * 1e9).roundToDouble() / 1e9,
        );
}

/// [at60] with a rit. over bar one that halves the tempo by the barline.
Score slowing(int bars) =>
    withTempoLine(at60(bars), 0.5, (0, Moment.zero), (0, at(3, 4)));

/// Seconds from the start of bar one of [slowing] to [wholes] whole notes
/// into it. The pace falls in a straight line from a quarter to an eighth of
/// a whole note a second, and the time is the integral of one over the pace.
double slowingSeconds(double wholes) => -8 * log(1 - wholes / 2);

/// Four bars of quarters played twice. Bar 1 has a tempo mark halfway, bar 2
/// a fermata, and a rit. runs over bars 3 and 4 with a fermata under it.
Score twiceThroughEverything() {
  var score = changeBar(
    beats(4),
    0,
    tempos([
      const TempoMark(offset: Moment.zero, tempo: Tempo(60)),
      TempoMark(offset: at(1, 2), tempo: const Tempo(90)),
    ]),
  );
  for (final (bar, held) in [(1, 22), (3, 43)]) {
    score = fill(score, bar, [
      for (var id = 10 * (bar + 1) + 1; id <= 10 * (bar + 1) + 4; id++)
        id == held
            ? withMarks(quarters(id, 'C4'), {Articulation.fermata})
            : quarters(id, 'C4'),
    ]);
  }
  score = withTempoLine(score, 0.5, (2, Moment.zero), (3, at(3, 4)));
  return changeBar(score, 3, repeatEnd());
}

ChordEvent tremolo(ChordEvent chord, int strokes) =>
    chord.copyWith(tremolo: strokes);

Score glided(
  List<List<VoiceItem>> bars,
  (int bar, int quarter) from,
  (int bar, int quarter) to, {
  List<Glissando> lines = const [Glissando()],
}) {
  var score = blankScore(bars: bars.length);
  for (final (i, items) in bars.indexed) {
    score = fill(score, i, items);
  }
  score = changeBar(
    score,
    0,
    tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(60))]),
  );
  return lines.fold(
    score,
    (score, line) => withLine(
      score,
      line,
      pointAt(score, from.$1, at(from.$2, 4)),
      pointAt(score, to.$1, at(to.$2, 4)),
    ),
  );
}

List<int> keysBetween(
  PlaybackScript script,
  double fromSeconds,
  double toSeconds,
) => [
  for (final note in script.notesBetween(fromSeconds, toSeconds)) note.key,
];

void main() {
  group('play order', () {
    test('plays the bars once in notated order', () {
      expect(played(blankScore(bars: 3)), ['1', '2', '3']);
    });

    test('repeats back to the start repeat, or the start of the score', () {
      expect(
        played(marked(4, {2: repeatStart(), 3: repeatEnd()})),
        ['1', '2', '3', '2#2', '3#2', '4'],
      );
      expect(
        played(marked(3, {2: repeatEnd(3)})),
        ['1', '2', '1#2', '2#2', '1#3', '2#3', '3'],
      );
    });

    test('each point names the bar that plays next, and the last bar none', () {
      final score = marked(4, {2: repeatStart(), 3: repeatEnd()});
      final script = compiled(score);
      String? name(PlayedBar? bar) => bar == null
          ? null
          : '${score.indexOf(bar.measure) + 1}'
                '${bar.pass == 1 ? '' : '#${bar.pass}'}';

      expect(
        [for (final bar in script.bars) name(script.pointAt(bar.start)!.next)],
        ['2', '3', '2#2', '3#2', '4', null],
      );
    });

    test('a later repeat without a start returns after the one before', () {
      expect(
        played(marked(4, {1: repeatEnd(), 3: repeatEnd()})),
        ['1', '1#2', '2', '3', '2#2', '3#2', '4'],
      );
    });

    test('plays each ending on its passes', () {
      expect(
        played(
          marked(4, {
            2: ending([1], repeat: true),
            3: ending([2]),
          }),
        ),
        ['1', '2', '1#2', '3', '4'],
      );
      expect(
        played(
          marked(4, {
            2: (c) => ending([1, 2])(c).copyWith(
              repeatEnd: () => const RepeatEnd(times: 3),
            ),
            3: ending([3]),
          }),
        ),
        ['1', '2', '1#2', '2#2', '1#3', '3', '4'],
      );
    });

    test('starts a new section after the last ending', () {
      expect(
        played(
          marked(5, {
            2: ending([1], repeat: true),
            3: ending([2]),
            5: repeatEnd(),
          }),
        ),
        ['1', '2', '1#2', '3', '4', '5', '4#2', '5#2'],
      );
    });

    test('an end repeat after the endings returns to the section start', () {
      expect(
        played(
          marked(4, {
            2: ending([1]),
            3: ending([2]),
            4: repeatEnd(),
          }),
        ),
        ['1', '2', '4', '1#2', '3', '4#2'],
      );
    });

    test('D.C. al Fine stops at the Fine after the jump', () {
      expect(
        played(
          marked(4, {
            2: navigation([const Fine()]),
            4: navigation([
              const Jump(JumpTarget.start, then: JumpThen.toFine),
            ]),
          }),
        ),
        ['1', '2', '3', '4', '1#2', '2#2'],
      );
    });

    test('D.S. al Coda leaves for the coda after the jump', () {
      expect(
        played(
          marked(6, {
            2: navigation([const Segno()]),
            3: navigation([const ToCoda()]),
            5: navigation([
              const Jump(JumpTarget.segno, then: JumpThen.toCoda),
            ]),
            6: navigation([const Coda()]),
          }),
        ),
        ['1', '2', '3', '4', '5', '2#2', '3#2', '6'],
      );
    });

    test('a jump plays to the end unless it asks for the Fine or coda', () {
      expect(
        played(
          marked(5, {
            2: navigation([const Fine()]),
            3: navigation([const ToCoda()]),
            4: navigation([const Jump(JumpTarget.start)]),
            5: navigation([const Coda()]),
          }),
        ),
        ['1', '2', '3', '4', '1#2', '2#2', '3#2', '4#2', '5'],
      );
    });

    test('a jump is taken after the repeats of its bar, and only once', () {
      expect(
        played(
          marked(2, {
            2: (c) => repeatEnd()(c).copyWith(
              navigation: Seq(const [Jump(JumpTarget.start)]),
            ),
          }),
        ),
        ['1', '2', '1#2', '2#2', '1#3', '2#3'],
      );
    });

    test('after a jump, repeats are not taken and the last ending plays', () {
      expect(
        played(
          marked(4, {
            2: ending([1], repeat: true),
            3: ending([2]),
            4: navigation([const Jump(JumpTarget.start)]),
          }),
        ),
        ['1', '2', '1#2', '3', '4', '1#3', '3#2', '4#2'],
      );
    });

    test('a D.S. without a segno goes to the start', () {
      expect(
        played(
          marked(2, {
            2: navigation([const Jump(JumpTarget.segno)]),
          }),
        ),
        ['1', '2', '1#2', '2#2'],
      );
    });

    test('a to-coda without a coda plays on', () {
      expect(
        played(
          marked(3, {
            1: navigation([const ToCoda()]),
            2: navigation([
              const Jump(JumpTarget.start, then: JumpThen.toCoda),
            ]),
          }),
        ),
        ['1', '2', '1#2', '2#2', '3'],
      );
    });

    test('a coda before its to-coda is left only once', () {
      expect(
        played(
          marked(3, {
            1: navigation([const Coda()]),
            2: navigation([const ToCoda()]),
            3: navigation([
              const Jump(JumpTarget.start, then: JumpThen.toCoda),
            ]),
          }),
        ),
        ['1', '2', '3', '1#2', '2#2', '1#3', '2#3', '3#2'],
      );
    });

    test('stops a runaway repeat at 64 times the bar count', () {
      expect(
        compiled(marked(1, {1: repeatEnd(1000)})).bars,
        hasLength(64),
      );
    });

    test('a range plays its bars once in notated order', () {
      final score = marked(4, {2: repeatStart(), 3: repeatEnd()});

      expect(
        played(
          score,
          PlaybackOptions(
            from: pointAt(score, 1, at(1, 4)),
            to: pointAt(score, 2, at(1, 2)),
          ),
        ),
        ['2', '3'],
      );
      expect(
        played(score, PlaybackOptions(from: pointAt(score, 2, Moment.zero))),
        ['3', '4'],
      );
      expect(
        played(score, PlaybackOptions(to: pointAt(score, 1, Moment.zero))),
        ['1'],
      );
      expect(
        played(
          score,
          PlaybackOptions(
            from: pointAt(score, 2, Moment.zero),
            to: pointAt(score, 1, Moment.zero),
          ),
        ),
        isEmpty,
      );
    });
  });

  group('measure repeats', () {
    /// [score] with each bar of [signs], counted from 0, under a sign
    /// repeating that many bars.
    Score repeating(Score score, Map<int, int> signs) => signs.entries
        .fold(
          EditSession.start(score),
          (session, sign) => applied(
            session.run(
              SetMeasureRepeat(
                session.score.measures[sign.key].id,
                bars: sign.value,
              ),
            ),
          ),
        )
        .score;

    List<int> heard(Score score) => [
      for (final note in notes(compiled(score))) note.$5,
    ];

    test('a sign built outside edits that does not stand plays its rest', () {
      final score = blankScore();
      final first = score.measures[0];
      final built = score.copyWith(
        measures: score.measures.replaceAt(
          0,
          first.withStaff(
            first.staves.first.copyWith(
              measureRepeat: () => MeasureRepeat.oneBar,
            ),
          ),
        ),
      );

      expect(heard(built), isEmpty);
    });

    test('a one-bar repeat plays the bar before it', () {
      expect(heard(repeating(beats(3), {1: 1})), [
        11,
        12,
        13,
        14,
        11,
        12,
        13,
        14,
        31,
        32,
        33,
        34,
      ]);
    });

    test('a two-bar repeat plays the two bars before it', () {
      expect(heard(repeating(beats(5), {2: 2})), [
        11,
        12,
        13,
        14,
        21,
        22,
        23,
        24,
        11,
        12,
        13,
        14,
        21,
        22,
        23,
        24,
        51,
        52,
        53,
        54,
      ]);
    });

    test('a repeat of a repeated bar plays the bar written', () {
      expect(heard(repeating(beats(3), {1: 1, 2: 1})), [
        for (var bar = 0; bar < 3; bar++) ...[11, 12, 13, 14],
      ]);
    });

    test('plays on every pass of a repeat and under an ending', () {
      final score = changeBar(
        changeBar(
          repeating(beats(4), {2: 1, 3: 1}),
          2,
          ending([1], repeat: true),
        ),
        3,
        ending([2]),
      );

      expect(played(score), ['1', '2', '3', '1#2', '2#2', '4']);
      expect(heard(score), [
        for (final bar in [1, 2, 2, 1, 2, 2])
          for (var beat = 1; beat <= 4; beat++) 10 * bar + beat,
      ]);
    });

    test('marks its own rest as playing while it plays', () {
      final score = repeating(beats(2), {1: 1});
      final script = compiled(score);
      final rest = score.measures[1].staves.first.voices.first.items.single;

      expect(
        sources(script, script.bars[1].start + 0.01),
        [(rest as MeasureRest).id.value],
      );
    });

    test('plays the dynamics of the bars it repeats', () {
      final p = Dynamic.p.velocity;
      final f = Dynamic.f.velocity;
      final twoBars = repeating(
        withDynamics(
          withDynamics(beats(4), 0, {Moment.zero: Dynamic.p}),
          1,
          {Moment.zero: Dynamic.f},
        ),
        {2: 2},
      );
      final oneBar = repeating(
        withDynamics(beats(2), 0, {
          Moment.zero: Dynamic.p,
          at(1, 2): Dynamic.f,
        }),
        {1: 1},
      );

      expect(velocities(compiled(twoBars)), [
        for (final level in [p, f, p, f]) ...List.filled(4, level),
      ]);
      expect(velocities(compiled(oneBar)), [p, p, f, f, p, p, f, f]);
    });

    test('swells as the bar it repeats', () {
      var score = withDynamics(beats(2), 0, {
        Moment.zero: Dynamic.p,
        at(3, 4): Dynamic.f,
      });
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
      );
      final points = compiled(
        repeating(score, {1: 1}),
      ).channels.single.expression.points;
      final first = [
        for (final point in points)
          if (point.seconds < 2.4) (ms(point.seconds), point.value),
      ];

      expect(first, hasLength(25));
      expect([
        for (final point in points)
          if (point.seconds >= 2.4) (ms(point.seconds - 2.4), point.value),
      ], first);
    });

    test('plays a dynamic written under the sign from where it stands, '
        'through the rest of the signs', () {
      final p = Dynamic.p.velocity;
      final ff = Dynamic.ff.velocity;
      final mid = withDynamics(
        repeating(withDynamics(beats(2), 0, {Moment.zero: Dynamic.p}), {
          1: 1,
        }),
        1,
        {at(1, 2): Dynamic.ff},
      );
      final across = withDynamics(
        repeating(withDynamics(beats(4), 0, {Moment.zero: Dynamic.p}), {
          2: 2,
        }),
        2,
        {Moment.zero: Dynamic.ff},
      );

      expect(velocities(compiled(mid)), [p, p, p, p, p, p, ff, ff]);
      expect(velocities(compiled(across)), [
        for (final level in [p, p, ff, ff]) ...List.filled(4, level),
      ]);
    });

    test('replays the dynamics of a bar whose hairpin ends at the sign', () {
      final score = withDynamics(beats(2), 0, {Moment.zero: Dynamic.f});
      final faded = repeating(
        withLine(
          score,
          const Hairpin(crescendo: false),
          pointAt(score, 0, at(1, 2)),
          pointAt(score, 0, at(3, 4)),
        ),
        {1: 1},
      );

      final heard = velocities(compiled(faded));

      expect(heard.sublist(4), heard.sublist(0, 4));
    });

    test('plays the slurs and trill lines of the bars it repeats', () {
      final score = beats(3);
      final slurred = repeating(
        withLine(
          score,
          const Slur(),
          pointAt(score, 0, Moment.zero),
          pointAt(score, 0, at(3, 4)),
        ),
        {1: 1},
      );
      final trilled = repeating(
        withLine(
          score,
          const TrillLine(),
          pointAt(score, 0, Moment.zero),
          pointAt(score, 0, at(3, 4)),
        ),
        {1: 1},
      );
      List<double> bar(List<double> all, int index) =>
          all.sublist(4 * index, 4 * index + 4);

      final lengthsOf = lengths(compiled(slurred));
      expect(bar(lengthsOf, 1), bar(lengthsOf, 0));
      expect(bar(lengthsOf, 1), isNot(bar(lengthsOf, 2)));

      final heard = attacks(compiled(trilled));
      final perBar = [
        for (final played in compiled(trilled).bars)
          heard.where((a) => a.$1 >= played.start && a.$1 < played.end).length,
      ];
      expect(perBar[1], perBar[0]);
      expect(perBar[1], greaterThan(perBar[2]));
    });

    test('plays what the bar it repeats holds after that bar is edited', () {
      final compiler = PlaybackCompiler();
      final score = repeating(beats(2), {1: 1});
      compiler.compile(score);
      final edited = changeBar(
        score,
        0,
        (c) => c.withStaff(
          c.staves.first.copyWith(
            voices: Seq([
              Voice(
                slot: VoiceSlot.one,
                items: Seq([wholes(15, 'D4')]),
              ),
            ]),
          ),
        ),
      );

      expect(
        [for (final note in notes(compiler.compile(edited))) note.$5],
        [15, 15],
      );
    });
  });

  group('notes', () {
    test('plays each head at its time, 0.99 of its length, at mf', () {
      final score = sessionWith([
        [
          quarters(1, 'C4 E4'),
          rest(2, NoteValue.quarter),
          halves(3, 'G4'),
        ],
      ]).score;
      final script = compiled(score);

      expect(notes(script), [
        (0.0, 0.594, 60, 0, 1),
        (0.0, 0.594, 64, 0, 1),
        (1.2, 1.188, 67, 0, 3),
      ]);
      expect(
        {for (final note in script.notesBetween(0, 10)) sounded(script, note)},
        {64},
      );
    });

    test('a repeated bar sounds each note as long on the second pass as '
        'on the first', () {
      final score = changeBar(
        sessionWith([
          [quarters(1, 'C4'), halves(2, 'E4'), quarters(3, 'G4')],
        ]).score,
        0,
        repeatEnd(),
      );

      expect(notes(compiled(score)), [
        (0.0, 0.594, 60, 0, 1),
        (0.6, 1.188, 64, 0, 2),
        (1.8, 0.594, 67, 0, 3),
        (2.4, 0.594, 60, 0, 1),
        (3.0, 1.188, 64, 0, 2),
        (4.2, 0.594, 67, 0, 3),
      ]);
    });

    test('times tuplets, every voice and every staff', () {
      var score = blankScore(parts: const [piano], bars: 1);
      score = fill(score, 0, [
        tripletOfEighths(1, [
          chordOf(2, 'C4', value: NoteValue.eighth),
          chordOf(3, 'D4', value: NoteValue.eighth),
          chordOf(4, 'E4', value: NoteValue.eighth),
        ]),
        rest(5, NoteValue.quarter),
        rest(6, NoteValue.half),
      ]);
      score = fill(score, 0, [
        Gap(len(1, 2)),
        halves(7, 'A3'),
      ], slot: VoiceSlot.two);
      score = fill(score, 0, [wholes(8, 'C3')], staff: 1);

      expect(notes(compiled(score)), [
        (0.0, 0.198, 60, 0, 2),
        (0.0, 2.376, 48, 0, 8),
        (0.2, 0.198, 62, 0, 3),
        (0.4, 0.198, 64, 0, 4),
        (1.2, 1.188, 57, 0, 7),
      ]);
    });

    test('trills from the note a trill line starts inside, as the sheet '
        'draws it', () {
      final score = sessionWith([
        [
          quarters(1, 'C4'),
          chordOf(2, 'E4', value: NoteValue.half),
          quarters(3, 'G4'),
        ],
      ]).score;
      List<(double, int)> heard(Moment from) => [
        for (final (start, key, _) in attacks(
          compiled(
            withLine(
              score,
              const TrillLine(),
              pointAt(score, 0, from),
              pointAt(score, 0, from),
            ),
          ),
        ))
          (start, key),
      ];

      expect(heard(at(1, 2)), heard(at(1, 4)));
      expect(heard(at(1, 4)), contains((0.675, 65)));
    });

    test('holds a tied note and trills the note it is tied to when a trill '
        'line starts there', () {
      final score = sessionWith([
        [
          quarters(1, 'C4'),
          chordOf(2, 'E4', tie: true),
          quarters(3, 'E4'),
          quarters(4, 'G4'),
        ],
      ]).score;
      final heard = attacks(
        compiled(
          withLine(
            score,
            const TrillLine(),
            pointAt(score, 0, at(1, 2)),
            pointAt(score, 0, at(1, 2)),
          ),
        ),
      );

      expect(
        [
          for (final (start, key, _) in heard)
            if (start < 1.2) (start, key),
        ],
        [(0.0, 60), (0.6, 64)],
      );
      expect(heard, contains((1.275, 65, 3)));
    });

    test('trills a tied note on to its end when a trill line ends on it', () {
      final tied = sessionWith([
        [
          quarters(1, 'C4'),
          chordOf(2, 'E4', tie: true),
          quarters(3, 'E4'),
          quarters(4, 'G4'),
        ],
      ]).score;
      final held = sessionWith([
        [quarters(1, 'C4'), halves(2, 'E4'), quarters(4, 'G4')],
      ]).score;
      List<(double, int)> heard(Score score) => [
        for (final (start, key, _) in attacks(
          compiled(
            withLine(
              score,
              const TrillLine(),
              pointAt(score, 0, Moment.zero),
              pointAt(score, 0, at(1, 4)),
            ),
          ),
        ))
          (start, key),
      ];

      expect(heard(tied), heard(held));
    });

    test('plays a trill line from inside a note the same after MusicXML out '
        'and in', () {
      final written = sessionWith([
        [
          quarters(1, 'C4'),
          chordOf(2, 'E4', value: NoteValue.half),
          quarters(3, 'G4'),
        ],
      ]).score;
      final score = withLine(
        written,
        const TrillLine(),
        pointAt(written, 0, at(1, 2)),
        pointAt(written, 0, at(3, 4)),
      );
      List<(double, int)> heard(Score score) => [
        for (final (start, key, _) in attacks(compiled(score))) (start, key),
      ];

      expect(heard(scoreFromMusicXml(scoreToMusicXml(score))), heard(score));
    });

    test('merges a tie chain into one note from its first event', () {
      final score = sessionWith([
        [
          chordOf(1, 'C4 E4', tie: true),
          quarters(2, 'C4'),
          halves(3, 'G4', tie: true),
        ],
        [wholes(4, 'G4')],
      ]).score;

      expect(notes(compiled(score)), [
        (0.0, 1.188, 60, 0, 1),
        (0.0, 0.594, 64, 0, 1),
        (1.2, 3.564, 67, 0, 3),
      ]);
    });

    test('a long note is let go a hundredth of its length early, alone or '
        'as a tie chain', () {
      final score = changeBar(
        sessionWith([
          [wholes(1, 'C4')],
          [wholes(2, 'C4', tie: true)],
          [wholes(3, 'C4')],
        ]).score,
        0,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(60))]),
      );

      expect(lengths(compiled(score)), [3.96, 7.92]);
    });

    test('plays a tie chain as long as the one note it stands for, and a '
        'staccato or tenuto from the note it is on', () {
      ChordEvent marked(ChordEvent chord, Articulation? mark) =>
          chord.copyWith(articulations: {?mark});
      (double, double) heldE4(List<ChordEvent> events) {
        final (start, duration, _, _, _) = notes(
          compiled(sessionWith([events]).score),
        ).singleWhere((n) => n.$3 == 64);
        return (start, duration);
      }

      for (final (mark, gate) in [
        (null, 0.99),
        (Articulation.staccato, 0.5),
        (Articulation.staccatissimo, 0.25),
        (Articulation.tenuto, 1.0),
      ]) {
        List<ChordEvent> tied({required bool onFirst}) => [
          quarters(1, 'C4'),
          marked(chordOf(2, 'E4', tie: true), onFirst ? mark : null),
          marked(quarters(4, 'E4'), onFirst ? null : mark),
          quarters(3, 'G4'),
        ];

        expect(
          heldE4(tied(onFirst: true)),
          heldE4([
            quarters(1, 'C4'),
            marked(halves(2, 'E4'), mark),
            quarters(3, 'G4'),
          ]),
          reason: '$mark on the first note',
        );
        expect(
          heldE4(tied(onFirst: false)),
          (0.6, mark == null ? 1.188 : ms(0.6 + 0.6 * gate)),
          reason: '$mark on the last note',
        );
      }
    });

    test('a slur inside a longer one, or listed before an earlier one, '
        'leaves every note under a slur slurred', () {
      Score slurred(Score score, (int, Moment) from, (int, Moment) to) =>
          withLine(
            score,
            const Slur(),
            pointAt(score, from.$1, from.$2),
            pointAt(score, to.$1, to.$2),
          );
      var nested = beats(2);
      nested = slurred(nested, (0, Moment.zero), (1, at(1, 2)));
      nested = slurred(nested, (0, at(1, 4)), (0, at(1, 2)));
      var unordered = beats(2);
      unordered = slurred(unordered, (1, at(1, 4)), (1, at(3, 4)));
      unordered = slurred(unordered, (0, Moment.zero), (0, at(1, 4)));

      expect(lengths(compiled(nested)), [
        ...[0.6, 0.6, 0.6, 0.6],
        ...[0.6, 0.6, 0.594, 0.594],
      ]);
      expect(lengths(compiled(unordered)), [
        ...[0.6, 0.594, 0.594, 0.594],
        ...[0.594, 0.6, 0.6, 0.594],
      ]);
    });

    test('a slur of voice two that ends where its voice has a gap, on the '
        'note a third voice starts there, slurs the note it starts on', () {
      var plain = blankScore(bars: 1);
      plain = fill(plain, 0, [chordOf(1, 'C5', value: NoteValue.whole)]);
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
      final slurred = withSpanner(
        plain,
        const Slur(),
        pointAt(plain, 0, at(1, 4)),
        pointAt(plain, 0, at(1, 2)),
        voice: VoiceSlot.two,
      );
      double f4(Score score) => [
        for (final note in compiled(score).notesBetween(0, double.infinity))
          if (note.key == Pitch.parse('F4').midiKey) ms(note.duration),
      ].single;

      expect(f4(slurred), greaterThan(f4(plain)));
    });

    test('a slur of voice two that ends on a note of voice one that starts '
        'with its first note does not lengthen that first note, though a '
        'third voice starts a note at its end', () {
      var plain = blankScore(bars: 1);
      plain = fill(plain, 0, [
        chordOf(1, 'C5'),
        chordOf(2, 'D5', value: const NoteValue(DurationBase.half, dots: 1)),
      ]);
      plain = fill(plain, 0, [
        Gap(len(1, 4)),
        chordOf(3, 'F4'),
        Gap(len(1, 2)),
      ], slot: VoiceSlot.two);
      plain = fill(plain, 0, [
        Gap(len(1, 2)),
        chordOf(4, 'G4'),
        Gap(len(1, 4)),
      ], slot: VoiceSlot.three);
      final slurred = withSpanner(
        plain,
        const Slur(),
        pointAt(plain, 0, at(1, 4)),
        pointAt(plain, 0, at(1, 2)),
        voice: VoiceSlot.two,
      );
      double f4(Score score) => [
        for (final note in compiled(score).notesBetween(0, double.infinity))
          if (note.key == Pitch.parse('F4').midiKey) ms(note.duration),
      ].single;

      expect(f4(slurred), f4(plain));
    });

    test('trills under each of several trill lines, the note a line ends on '
        'too, in whatever order the lines are listed', () {
      var score = beats(2);
      for (final (from, to) in [
        ((1, at(1, 4)), (1, at(1, 2))),
        ((0, Moment.zero), (0, at(1, 4))),
        ((0, Moment.zero), (0, Moment.zero)),
      ]) {
        score = withLine(
          score,
          const TrillLine(),
          pointAt(score, from.$1, from.$2),
          pointAt(score, to.$1, to.$2),
        );
      }
      final script = compiled(score);

      expect(
        [
          for (final bar in script.bars)
            for (var beat = 0; beat < 4; beat++)
              script
                  .notesBetween(
                    bar.start + 0.6 * beat - 1e-6,
                    bar.start + 0.6 * (beat + 1) - 1e-6,
                  )
                  .length,
        ],
        [8, 8, 1, 1, 1, 8, 8, 1],
      );
    });

    test('a tie lands on its tone in another voice of its staff, and never '
        'in another staff', () {
      var score = blankScore(parts: const [piano], bars: 1);
      score = fill(score, 0, [
        chordOf(1, 'C4', tie: true),
        rest(2, NoteValue.quarter),
        rest(3, NoteValue.half),
      ]);
      score = fill(score, 0, [
        Gap(len(1, 4)),
        quarters(4, 'C4'),
        Gap(len(1, 2)),
      ], slot: VoiceSlot.two);
      score = fill(score, 0, [
        rest(5, NoteValue.quarter),
        quarters(6, 'C4'),
        rest(7, NoteValue.half),
      ], staff: 1);

      expect([for (final n in notes(compiled(score))) n.$5], [1, 6]);
    });

    test('a trilled tie that lands in another voice trills on, whatever that '
        'voice plays before it', () {
      // Voice one trills a tied C4 half note. The tie lands on voice two's
      // C4 at beat 3, as voice one has nothing there. Voice two plays a
      // quarter on beat 2 first, an E4 in one score and a C4 in the other.
      List<int> keysFromBeat3(String beforeIt) {
        var score = blankScore(parts: const [piano], bars: 1);
        score = fill(score, 0, [
          halves(1, 'C4', tie: true),
          rest(2, NoteValue.half),
        ]);
        score = fill(score, 0, [
          rest(3, NoteValue.quarter),
          quarters(4, beforeIt),
          halves(5, 'C4'),
        ], slot: VoiceSlot.two);
        score = withLine(
          score,
          const TrillLine(),
          pointAt(score, 0, Moment.zero),
          pointAt(score, 0, Moment.zero),
        );
        final beat3 = compiled(
          score,
        ).secondsAt(pointAt(score, 0, at(1, 2)))!;
        return [
          for (final (start, key, _) in attacks(compiled(score)))
            if (start >= ms(beat3)) key,
        ];
      }

      // The trill alternates C4 with the D4 above it.
      expect(keysFromBeat3('E4'), contains(62));
      expect(keysFromBeat3('C4'), contains(62));
    });

    test('a tie that meets a gap, a rest or another pitch lets go', () {
      var score = sessionWith([
        [
          chordOf(1, 'E4', tie: true),
          rest(2, NoteValue.quarter),
          chordOf(3, 'E4', tie: true),
          quarters(4, 'F4'),
        ],
      ]).score;
      score = fill(score, 0, [
        chordOf(5, 'C4', tie: true),
        Gap(len(1, 4)),
        halves(6, 'C4'),
      ], slot: VoiceSlot.two);

      expect(notes(compiled(score)), [
        (0.0, 0.594, 64, 0, 1),
        (0.0, 0.594, 60, 0, 5),
        (1.2, 0.594, 64, 0, 3),
        (1.2, 1.188, 60, 0, 6),
        (1.8, 0.594, 65, 0, 4),
      ]);
    });

    test('a tie across a barline lands on the bar played next', () {
      final score = changeBar(
        changeBar(
          sessionWith([
            [wholes(1, 'E4')],
            [wholes(2, 'C4', tie: true)],
            [wholes(3, 'C4')],
          ]).score,
          1,
          ending([1], repeat: true),
        ),
        2,
        ending([2]),
      );

      expect(notes(compiled(score)), [
        (0.0, 2.376, 64, 0, 1),
        (2.4, 2.376, 60, 0, 2),
        (4.8, 2.376, 64, 0, 1),
        (7.2, 2.376, 60, 0, 3),
      ]);
    });

    test('gives quarter tones their cents', () {
      final score = sessionWith([
        [
          quarters(1, 'C+4 Ed4'),
          rest(2, NoteValue.quarter),
          rest(3, NoteValue.half),
        ],
      ]).score;

      expect(
        [
          for (final note in compiled(score).notesBetween(0, 10))
            (note.key, note.cents),
        ],
        [(60, 50), (63, 50)],
      );
    });

    test('plays a drum note as the kit sound it names', () {
      final score = fill(blankScore(parts: const [drums], bars: 1), 0, [
        hit(1, [snare]),
        hit(2, [sideStick]),
        hit(3, [bassDrum, snare]),
        hit(4, [bassDrum]),
      ]);
      final script = compiled(score);

      expect(notes(script), [
        (0.0, 0.594, 38, 9, 1),
        (0.6, 0.594, 37, 9, 2),
        (1.2, 0.594, 36, 9, 3),
        (1.2, 0.594, 38, 9, 3),
        (1.8, 0.594, 36, 9, 4),
      ]);
      expect({for (final note in script.notesBetween(0, 10)) note.cents}, {0});
    });

    test(
      'gives each part a channel past 9, drums 9, and skips muted parts',
      () {
        final score = blankScore(
          parts: const [piano, drums, clarinet, morinKhuur],
        );
        List<(int, int, int, int)> setups(Set<PartId> muted) => [
          for (final setup in compiled(
            score,
            PlaybackOptions(muted: muted),
          ).channels)
            (
              setup.channel,
              score.parts.indexWhere((p) => p.id == setup.part),
              setup.program,
              setup.bank,
            ),
        ];

        expect(setups(const {}), [
          (0, 0, 0, 0),
          (9, 1, 0, 128),
          (1, 2, 71, 0),
          (2, 3, 110, 0),
        ]);
        expect(setups({score.parts[2].id}), [
          (0, 0, 0, 0),
          (9, 1, 0, 128),
          (2, 3, 110, 0),
        ]);
        expect(
          [
            for (final setup in compiled(
              blankScore(parts: List.filled(17, morinKhuur)),
            ).channels)
              setup.channel,
          ],
          [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 0, 1],
        );
      },
    );

    test('notes that start together keep score order', () {
      var score = blankScore(parts: List.filled(17, morinKhuur), bars: 1);
      for (var staff = 0; staff < 17; staff++) {
        score = fill(score, 0, [wholes(staff + 1, 'C4 E4 G4')], staff: staff);
      }

      expect(
        [for (final n in notes(compiled(score))) (n.$5, n.$3)],
        [
          for (var id = 1; id <= 17; id++) ...[(id, 60), (id, 64), (id, 67)],
        ],
      );
    });

    test('leaves out muted parts and plays hidden ones', () {
      var score = blankScore(
        parts: const [morinKhuur, clarinet, piano],
        bars: 1,
      );
      score = fill(score, 0, [wholes(1, 'C4')]);
      score = fill(score, 0, [wholes(2, 'D4')], staff: 1);
      score = fill(score, 0, [wholes(3, 'E4')], staff: 2);
      score = hidePart(score, 1);

      expect(
        notes(compiled(score, PlaybackOptions(muted: {score.parts[2].id}))),
        [(0.0, 2.376, 60, 0, 1), (0.0, 2.376, 62, 1, 2)],
      );
    });

    test('a range plays the notes that start in it', () {
      final score = sessionWith([
        [
          chordOf(1, 'C4', tie: true),
          quarters(2, 'C4'),
          quarters(3, 'E4'),
          quarters(4, 'F4'),
        ],
        [
          quarters(5, 'G4'),
          quarters(6, 'A4'),
          quarters(7, 'B4'),
          quarters(8, 'C5'),
        ],
      ]).score;

      expect(
        notes(
          compiled(
            score,
            PlaybackOptions(
              from: pointAt(score, 0, at(1, 4)),
              to: pointAt(score, 1, at(1, 2)),
            ),
          ),
        ),
        [
          (0.0, 0.594, 60, 0, 2),
          (0.6, 0.594, 64, 0, 3),
          (1.2, 0.594, 65, 0, 4),
          (1.8, 0.594, 67, 0, 5),
          (2.4, 0.594, 69, 0, 6),
        ],
      );
    });

    test('returns the notes that start in a window', () {
      final script = compiled(
        sessionWith([
          [
            quarters(1, 'C4'),
            quarters(2, 'D4'),
            quarters(3, 'E4'),
            quarters(4, 'F4'),
          ],
        ]).score,
      );

      expect([for (final n in notes(script, 0.6, 1.8)) n.$5], [2, 3]);
      expect([for (final n in notes(script, 0.61, 1.81)) n.$5], [3, 4]);
      expect(notes(script, 0.6, 0.6), isEmpty);
      expect(notes(script, 2.4), isEmpty);
    });

    test('says which event plays in each voice, a rest too', () {
      var score = blankScore(parts: const [morinKhuur, clarinet]);
      score = fill(score, 0, [
        halves(1, 'C4 E4', tie: true),
        halves(2, 'C4'),
      ]);
      score = fill(score, 0, [
        Gap(len(1, 2)),
        rest(3, NoteValue.quarter),
        quarters(4, 'A3'),
      ], slot: VoiceSlot.two);
      score = fill(score, 0, [wholes(5, 'D4')], staff: 1);
      score = fill(score, 1, [wholes(6, 'E4')]);
      final script = compiled(
        score,
        PlaybackOptions(muted: {score.parts[1].id}),
      );

      expect(sources(script, 0.3), [1]);
      expect(sources(script, 1.5), [2, 3]);
      expect(sources(script, 2.1), [2, 4]);
      expect(sources(script, 2.4), [6]);
      expect(sources(script, 4.8), isEmpty);
      expect(sources(compiled(score), 0.3), [1, 5]);
    });

    test('says which event plays on a hidden staff too', () {
      var score = blankScore(parts: const [clarinet, piano], bars: 1);
      score = fill(score, 0, [wholes(1, 'C4')]);
      score = fill(score, 0, [wholes(2, 'D4')], staff: 1);
      score = hidePart(score, 1);

      // 9 is the bar rest of the piano's lower staff.
      expect(sources(compiled(score), 1), [1, 2, 9]);
      expect(
        score.measures[0].staves[2].voices.first.items.single,
        isA<MeasureRest>(),
      );
    });
  });

  group('expression', () {
    test("a dynamic sets its part's level from its time to the next", () {
      var score = beats(2, parts: const [piano, clarinet]);
      score = fill(score, 0, [wholes(31, 'C3')], staff: 1);
      score = fill(score, 1, [wholes(32, 'C3')], staff: 1);
      score = fill(score, 0, [wholes(41, 'D4')], staff: 2);
      score = fill(score, 1, [wholes(42, 'D4')], staff: 2);
      score = withDynamics(score, 0, {at(1, 2): Dynamic.p});
      score = withDynamics(score, 1, {at(3, 4): Dynamic.pp});
      score = withDynamics(score, 1, {at(1, 4): Dynamic.ff}, staff: 1);

      expect(loudness(compiled(score)), {
        11: 64,
        31: 64,
        41: 64,
        12: 64,
        13: 42,
        14: 42,
        21: 42,
        32: 42,
        42: 64,
        22: 96,
        23: 96,
        24: 31,
      });
    });

    test('a bar starts at the level written before it, not played', () {
      var score = changeBar(beats(2), 1, repeatEnd());
      score = withDynamics(score, 1, {Moment.zero: Dynamic.ff});

      expect(velocities(compiled(score)), [
        ...[64, 64, 64, 64, 96, 96, 96, 96],
        ...[64, 64, 64, 64, 96, 96, 96, 96],
      ]);
    });

    test('sf, sfz and rfz strike one chord, and fp strikes f and leaves p', () {
      var score = beats(2);
      score = withDynamics(score, 0, {
        Moment.zero: Dynamic.sfz,
        at(1, 2): Dynamic.fp,
      });
      score = withDynamics(score, 1, {
        Moment.zero: Dynamic.sf,
        at(1, 2): Dynamic.rfz,
      });

      expect(velocities(compiled(score)), [110, 64, 80, 42, 100, 42, 100, 42]);
    });

    test('a hairpin ramps from its start to the dynamic after it', () {
      var score = beats(2);
      score = withDynamics(score, 0, {Moment.zero: Dynamic.p});
      score = withDynamics(score, 1, {Moment.zero: Dynamic.f});
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
      );

      expect(velocities(compiled(score)), [42, 52, 61, 71, 80, 80, 80, 80]);
    });

    test('a hairpin reaches a dynamic on its last chord', () {
      var score = beats(2);
      score = withDynamics(score, 0, {
        Moment.zero: Dynamic.p,
        at(3, 4): Dynamic.f,
      });
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
      );

      expect(velocities(compiled(score)), [42, 55, 67, 80, 80, 80, 80, 80]);
    });

    test('a hairpin with no dynamic at its end moves one level', () {
      var score = withDynamics(beats(3), 2, {at(1, 2): Dynamic.ff});
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 1, Moment.zero),
        pointAt(score, 1, Moment.zero),
      );
      score = withLine(
        score,
        const Hairpin(crescendo: false),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
      );

      expect(velocities(compiled(score)), [
        ...[64, 62, 58, 56],
        ...[53, 64, 64, 64],
        ...[64, 64, 96, 96],
      ]);
    });

    test('a hairpin moves one level when the dynamic after it is not in its '
        'direction, and the dynamic then takes over', () {
      List<int> played(Dynamic first, Dynamic next, {required bool crescendo}) {
        var score = beats(2);
        score = withDynamics(score, 0, {Moment.zero: first});
        score = withDynamics(score, 1, {Moment.zero: next});
        score = withLine(
          score,
          Hairpin(crescendo: crescendo),
          pointAt(score, 0, Moment.zero),
          pointAt(score, 0, at(3, 4)),
        );
        return velocities(compiled(score));
      }

      expect(played(Dynamic.f, Dynamic.p, crescendo: true), [
        ...[80, 84, 88, 92],
        ...[42, 42, 42, 42],
      ]);
      expect(played(Dynamic.f, Dynamic.f, crescendo: true), [
        ...[80, 84, 88, 92],
        ...[80, 80, 80, 80],
      ]);
      expect(played(Dynamic.p, Dynamic.f, crescendo: false), [
        ...[42, 39, 36, 34],
        ...[80, 80, 80, 80],
      ]);
    });

    test('a hairpin stays within pppp and ffff', () {
      var score = withDynamics(beats(2), 0, {Moment.zero: Dynamic.ffff});
      score = withDynamics(score, 1, {Moment.zero: Dynamic.pppp});
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, Moment.zero),
      );
      score = withLine(
        score,
        const Hairpin(crescendo: false),
        pointAt(score, 1, Moment.zero),
        pointAt(score, 1, Moment.zero),
      );

      expect(velocities(compiled(score)), [127, 127, 127, 127, 12, 12, 12, 12]);
    });

    test('the later of two overlapping hairpins wins', () {
      var score = beats(2);
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 1, at(3, 4)),
      );
      score = withLine(
        score,
        const Hairpin(crescendo: false),
        pointAt(score, 1, Moment.zero),
        pointAt(score, 1, at(3, 4)),
      );

      expect(velocities(compiled(score)), [64, 66, 68, 70, 64, 62, 58, 56]);
    });

    test('a compiler plays a hairpin added since its last compile', () {
      final compiler = PlaybackCompiler();
      var score = beats(1, parts: const [morinKhuur, clarinet]);
      score = fill(score, 0, [
        rest(4, NoteValue.quarter),
        halves(5, 'D4'),
        rest(6, NoteValue.quarter),
      ], staff: 1);
      compiler.compile(score);
      score = withLine(
        score,
        const Hairpin(crescendo: true),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(3, 4)),
      );

      expect(loudness(compiler.compile(score)), {
        11: 64,
        12: 68,
        5: 64,
        13: 72,
        14: 76,
      });
    });

    Score accents({required PartTemplate part}) {
      var score = blankScore(parts: [part]);
      score = fill(score, 0, [
        withMarks(quarters(1, 'C4'), {Articulation.accent}),
        withMarks(quarters(2, 'C4'), {Articulation.marcato}),
        quarters(3, 'C4'),
        withMarks(quarters(4, 'C4'), {
          Articulation.accent,
          Articulation.marcato,
        }),
      ]);
      score = fill(score, 1, [
        withMarks(quarters(5, 'C4'), {Articulation.accent}),
        withMarks(quarters(6, 'C4'), {Articulation.marcato}),
        rest(7, NoteValue.half),
      ]);
      return withDynamics(score, 1, {Moment.zero: Dynamic.ff});
    }

    test('accent and marcato strike harder, up to 127', () {
      expect(velocities(compiled(accents(part: piano))), [
        80,
        96,
        64,
        120,
        120,
        127,
      ]);
    });

    test('on a part that swells, the attack carries the accents, up to '
        'velocity 127', () {
      final script = compiled(accents(part: morinKhuur));

      expect(
        [for (final note in script.notesBetween(0, 10)) note.velocity],
        [105, 126, 84, 127, 120, 127],
      );
      expect(velocities(script), [80, 96, 64, 97, 120, 127]);
    });

    test('articulations set how long the last note of a chain sounds', () {
      var score = blankScore();
      score = fill(score, 0, [
        withMarks(quarters(1, 'C4'), {Articulation.staccato}),
        withMarks(quarters(2, 'D4'), {Articulation.staccatissimo}),
        withMarks(quarters(3, 'E4'), {Articulation.tenuto}),
        withMarks(quarters(4, 'F4'), {
          Articulation.staccato,
          Articulation.tenuto,
        }),
      ]);
      score = fill(score, 1, [
        withMarks(halves(5, 'G4', tie: true), {Articulation.tenuto}),
        withMarks(quarters(6, 'G4'), {
          Articulation.staccato,
          Articulation.accent,
        }),
        quarters(7, 'A4'),
      ]);
      final script = compiled(score);

      expect(notes(script), [
        (0.0, 0.3, 60, 0, 1),
        (0.6, 0.15, 62, 0, 2),
        (1.2, 0.6, 64, 0, 3),
        (1.8, 0.45, 65, 0, 4),
        (2.4, 1.5, 67, 0, 5),
        (4.2, 0.594, 69, 0, 7),
      ]);
      expect(loudness(script)[5], 64);
    });

    test('a fermata holds its event twice as long in every part', () {
      var score = blankScore(parts: const [morinKhuur, clarinet]);
      score = fill(score, 0, [
        withMarks(quarters(1, 'C4'), {Articulation.fermata}),
        quarters(2, 'D4'),
        halves(3, 'E4'),
      ]);
      score = fill(score, 0, [halves(4, 'C4'), halves(5, 'D4')], staff: 1);
      score = fill(score, 1, [
        const RestEvent(
          id: EventId(6),
          value: NoteValue.whole,
          articulations: {Articulation.fermata},
        ),
      ]);
      final muted = PlaybackOptions(muted: {score.parts.first.id});

      expect(timings(score), [(0.0, 3.0), (3.0, 7.8)]);
      expect(timings(score, muted), [(0.0, 3.0), (3.0, 7.8)]);
      expect(notes(compiled(score)), [
        (0.0, 1.188, 60, 0, 1),
        (0.0, 1.782, 60, 1, 4),
        (1.2, 0.594, 62, 0, 2),
        (1.8, 1.188, 64, 0, 3),
        (1.8, 1.188, 62, 1, 5),
      ]);
      expect(sources(compiled(score), 1), [1, 4]);
    });
  });

  group('expression curve', () {
    List<(double, int)> curve(PlaybackScript script) => [
      for (final ExpressionPoint(:seconds, :value)
          in script.channels.first.expression.points)
        (ms(seconds), value),
    ];

    Score held(
      int bars, {
      bool tied = false,
      Ornament? ornament,
      PartTemplate part = morinKhuur,
    }) {
      var score = blankScore(parts: [part], bars: bars + 1);
      for (var i = 0; i < bars; i++) {
        final whole = wholes(i + 1, 'C4', tie: tied && i < bars - 1);
        score = fill(score, i, [
          if (ornament == null) whole else ornamented(whole, ornament),
        ]);
      }
      return fill(score, bars, [wholes(bars + 1, 'C4')]);
    }

    Score swelled(Score score, int bars) {
      final marked = withDynamics(
        withDynamics(score, 0, {Moment.zero: Dynamic.p}),
        bars,
        {Moment.zero: Dynamic.f},
      );
      return withLine(
        marked,
        const Hairpin(crescendo: true),
        pointAt(marked, 0, Moment.zero),
        pointAt(marked, bars, Moment.zero),
      );
    }

    void expectRising(List<(double, int)> points, int from, int to) {
      expect(points.first, (0.0, from));
      expect(points.last.$2, to);
      for (final (i, point) in points.indexed.skip(1)) {
        expect(point.$1, greaterThan(points[i - 1].$1));
        expect(point.$2, greaterThan(points[i - 1].$2));
      }
    }

    test('a held p whole note swells to f under a crescendo, in 24 steps', () {
      final script = compiled(swelled(held(1), 1));

      expect(
        [for (final n in script.notesBetween(0, 10)) n.velocity],
        [84, 84],
      );
      expect(velocities(script), [42, 80]);
      final points = curve(script);
      expect(points, hasLength(25));
      expectRising(points, 64, 121);
      expect(points[1], (0.1, 66));
      expect(points.last, (2.4, 121));
    });

    test('two tied whole notes swell across the tie, a step a sixteenth', () {
      final script = compiled(swelled(held(2, tied: true), 2));

      expect(script.notesBetween(0, 10), hasLength(2));
      expect(ms(script.notesBetween(0, 10).first.duration), 4.752);
      final points = curve(script);
      expect(points, hasLength(33));
      expectRising(points, 64, 121);
      expect(points.last, (4.8, 121));
    });

    test('a trill under a crescendo swells note by note', () {
      final script = compiled(swelled(held(1, ornament: Ornament.trill), 1));
      final trill = [
        for (final note in script.notesBetween(0, 2.39)) sounded(script, note),
      ];

      expectRising(curve(script), 64, 121);
      expect(trill.first, 42);
      expect(trill.last, greaterThan(70));
      for (final (i, level) in trill.indexed.skip(1)) {
        expect(level, greaterThanOrEqualTo(trill[i - 1]));
      }
    });

    test('a held fp eases from f to p in 0.4 seconds, in six steps', () {
      final score = withDynamics(held(1), 0, {Moment.zero: Dynamic.fp});
      final script = compiled(score);

      expect(velocities(script), [80, 42]);
      expect(curve(script), [
        (0.0, 121),
        (0.067, 111),
        (0.133, 102),
        (0.2, 92),
        (0.267, 83),
        (0.333, 73),
        (0.4, 64),
      ]);
    });

    test('sf holds its level until the next note starts, then the level '
        'returns', () {
      final score = withDynamics(beats(1), 0, {
        Moment.zero: Dynamic.p,
        at(1, 4): Dynamic.sf,
      });
      final script = compiled(score);

      expect(velocities(script), [42, 100, 42, 42]);
      expect(curve(script), [(0.0, 64), (0.6, 127), (1.2, 64)]);
    });

    test('a part that does not swell, a kit and parts sharing a channel '
        'hold full expression', () {
      final struck = swelled(held(1, part: piano), 1);
      final shared = compiled(
        withDynamics(
          blankScore(parts: List.filled(17, morinKhuur), bars: 1),
          0,
          {Moment.zero: Dynamic.p},
        ),
      );

      expect(curve(compiled(struck)), [(0.0, 127)]);
      expect(velocities(compiled(struck)), [42, 80]);
      expect(drums.instrument.singleNoteDynamics, isFalse);
      expect(
        {
          for (final setup in shared.channels)
            if (setup.channel == 0 || setup.channel == 1)
              setup.expression.points.single.value,
        },
        {127},
      );
      expect(shared.channels[2].expression.points.single.value, 97);
    });

    test(
      'a range that starts inside a crescendo starts at its level there',
      () {
        final score = swelled(held(1), 1);
        final script = compiled(
          score,
          PlaybackOptions(from: pointAt(score, 0, at(1, 2))),
        );

        expect(curve(script).first, (0.0, 92));
        expect(curve(script).last, (1.2, 121));
      },
    );
  });

  group('ornaments', () {
    test('an acciaccatura takes a 64th from the start of its chord', () {
      final score = at80([
        [
          withMarks(chordOf(1, 'C4', graces: [grace(5, 'D4')]), {
            Articulation.accent,
          }),
          chordOf(2, 'E4', graces: [grace(6, 'F4'), grace(7, 'G4')]),
          halves(3, 'C5'),
        ],
      ]);
      final script = compiled(score);

      expect(notes(script), [
        (0.0, 0.046, 62, 0, 5),
        (0.047, 0.696, 60, 0, 1),
        (0.75, 0.046, 65, 0, 6),
        (0.797, 0.046, 67, 0, 7),
        (0.844, 0.65, 64, 0, 2),
        (1.5, 1.485, 72, 0, 3),
      ]);
      expect(loudness(script), {5: 64, 1: 80, 6: 64, 7: 64, 2: 64, 3: 64});
      expect(sources(script, 0.05), [1]);
    });

    test('acciaccaturas keep a 64th at a slow tempo, and take at most half '
        'their chord', () {
      final score = changeBar(
        at80([
          [
            chordOf(
              1,
              'C5',
              value: NoteValue.sixteenth,
              graces: [grace(5, 'Ab5')],
            ),
            chordOf(
              2,
              'D5',
              value: NoteValue.sixteenth,
              graces: [grace(9, 'F5'), grace(10, 'G5'), grace(11, 'A5')],
            ),
            chordOf(
              3,
              'E5',
              value: NoteValue.eighth,
              graces: [grace(6, 'F5'), grace(7, 'G5')],
            ),
            chordOf(4, 'C5'),
            halves(8, 'C5'),
          ],
        ]),
        0,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(40))]),
      );

      expect(attacks(compiled(score)), [
        (0.0, 80, 5),
        (0.094, 72, 1),
        (0.375, 77, 9),
        (0.438, 79, 10),
        (0.5, 81, 11),
        (0.563, 74, 2),
        (0.75, 77, 6),
        (0.844, 79, 7),
        (0.938, 76, 3),
        (1.5, 72, 4),
        (3.0, 72, 8),
      ]);
    });

    test('a lone appoggiatura takes its written value, up to half its '
        'chord, and with any other grace they are all quick', () {
      final score = at80([
        [
          halves(1, 'C5').copyWith(
            graces: Seq([
              grace(
                5,
                'D5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.half,
              ),
            ]),
          ),
          chordOf(
            2,
            'E5',
            graces: [
              grace(
                6,
                'F5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
            ],
          ),
          chordOf(
            3,
            'G4',
            graces: [
              grace(7, 'A4', kind: GraceKind.appoggiatura),
              grace(8, 'B4'),
            ],
          ),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 74, 5),
        (0.75, 72, 1),
        (1.5, 77, 6),
        (1.688, 76, 2),
        (2.25, 69, 7),
        (2.297, 71, 8),
        (2.344, 67, 3),
      ]);
    });

    test('in a compound meter a lone appoggiatura may take two thirds of a '
        'principal longer than an eighth', () {
      final score = at80(meter: Meter.simple(6, 8), [
        [
          chordOf(
            1,
            'C5',
            value: const NoteValue(DurationBase.quarter, dots: 1),
            graces: [
              grace(
                5,
                'D5',
                kind: GraceKind.appoggiatura,
                value: const NoteValue(DurationBase.quarter, dots: 1),
              ),
            ],
          ),
          chordOf(
            2,
            'G4',
            value: NoteValue.eighth,
            graces: [grace(6, 'A4', kind: GraceKind.appoggiatura)],
          ),
          rest(3, NoteValue.quarter),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 74, 5),
        (0.75, 72, 1),
        (1.125, 69, 6),
        (1.313, 67, 2),
      ]);
    });

    test('a tremolo repeats its chord in the value its strokes and flags '
        'make', () {
      final score = at80([
        [
          tremolo(quarters(1, 'C4'), 1),
          tremolo(chordOf(2, 'D4', value: NoteValue.eighth), 1),
          tremolo(chordOf(3, 'E4', value: NoteValue.eighth), 2),
          tremolo(halves(4, 'F4'), 1),
        ],
        [
          tripletOfEighths(20, [
            tremolo(chordOf(21, 'G4', value: NoteValue.eighth), 1),
            chordOf(22, 'A4', value: NoteValue.eighth),
            chordOf(23, 'B4', value: NoteValue.eighth),
          ]),
          tremolo(quarters(24, 'C5'), 3),
          rest(25, NoteValue.half),
        ],
      ]);
      final script = compiled(score);

      expect(attacks(script), [
        (0.0, 60, 1),
        (0.375, 60, 1),
        (0.75, 62, 2),
        (0.938, 62, 2),
        (1.125, 64, 3),
        (1.219, 64, 3),
        (1.313, 64, 3),
        (1.406, 64, 3),
        (1.5, 65, 4),
        (1.875, 65, 4),
        (2.25, 65, 4),
        (2.625, 65, 4),
        (3.0, 67, 21),
        (3.125, 67, 21),
        (3.25, 69, 22),
        (3.5, 71, 23),
        (3.75, 72, 24),
        (3.844, 72, 24),
        (3.938, 72, 24),
        (4.031, 72, 24),
        (4.125, 72, 24),
        (4.219, 72, 24),
        (4.313, 72, 24),
        (4.406, 72, 24),
      ]);
      expect(sources(script, 0.4), [1]);
    });

    test('a trill plays about 13 notes a second at any tempo, in pairs of '
        'its note and the note above', () {
      Score trilling(int tempo, {Set<Articulation> marks = const {}}) =>
          changeBar(
            sessionWith([
              [
                withMarks(ornamented(quarters(1, 'E5'), Ornament.trill), marks),
                rest(2, NoteValue.quarter),
                rest(3, NoteValue.half),
              ],
            ]).score,
            0,
            tempos([
              TempoMark(offset: Moment.zero, tempo: Tempo(tempo.toDouble())),
            ]),
          );

      expect(
        {
          for (final tempo in [40, 60, 100, 120, 200])
            tempo: compiled(trilling(tempo)).notesBetween(0, 10).length,
        },
        {40: 20, 60: 12, 100: 8, 120: 6, 200: 4},
      );
      for (final tempo in [40, 60, 100, 120, 200]) {
        expect(
          compiled(trilling(tempo)).notesBetween(0, 10).last.key,
          77,
          reason: 'ends on the note above at $tempo',
        );
      }
      expect(
        compiled(
          trilling(100, marks: {Articulation.fermata}),
        ).notesBetween(0, 10).length,
        16,
      );
    });

    test('a compiler it has played on times a trill again when the tempo '
        'changes in another bar', () {
      final compiler = PlaybackCompiler();
      final score = sessionWith([
        [rest(1, NoteValue.whole)],
        [ornamented(wholes(2, 'E5'), Ornament.trill)],
      ]).score;
      int trilled(int tempo) => compiler
          .compile(
            changeBar(
              score,
              0,
              tempos([
                TempoMark(offset: Moment.zero, tempo: Tempo(tempo.toDouble())),
              ]),
            ),
          )
          .notesBetween(0, 100)
          .length;

      expect(trilled(100), 32);
      expect(trilled(50), 64);
    });

    test('a trill at a tempo near none plays a bounded count of notes, and '
        'still ends on the note above', () {
      final score = changeBar(
        sessionWith([
          [ornamented(wholes(1, 'E5'), Ornament.trill)],
        ]).score,
        0,
        tempos(const [TempoMark(offset: Moment.zero, tempo: Tempo(0.001))]),
      );
      final watch = Stopwatch()..start();
      final script = compiled(score);
      final notes = script.notesBetween(0, double.infinity).toList();
      watch.stop();

      expect(script.totalSeconds, closeTo(240000, 1e-6));
      expect(notes, hasLength(1024));
      expect(notes.last.key, 77);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('a trill alternates with the note above in the key', () {
      final score = at80([
        [
          withMarks(ornamented(quarters(1, 'E5'), Ornament.trill), {
            Articulation.accent,
            Articulation.staccato,
          }),
          rest(2, NoteValue.quarter),
          rest(3, NoteValue.half),
        ],
      ], key: const KeySignature(1));
      final script = compiled(score);

      expect(attacks(script), [
        (0.0, 76, 1),
        (0.075, 78, 1),
        (0.15, 76, 1),
        (0.225, 78, 1),
        (0.3, 76, 1),
        (0.375, 78, 1),
        (0.45, 76, 1),
        (0.525, 78, 1),
        (0.6, 76, 1),
        (0.675, 78, 1),
      ]);
      final sounding = [
        for (final note in script.notesBetween(0, 10)) note.duration,
      ];
      expect(sounding.first, closeTo(0.075, 1e-9));
      expect(sounding.last, closeTo(0.5 * 0.075, 1e-9));
      expect(velocities(script), [80, 64, 64, 64, 64, 64, 64, 64, 64, 64]);
    });

    test('the notes of a trill, a mordent, a turn or a tremolo sound into '
        'each other, and the last is let go as a plain note is', () {
      for (final figure in [
        ornamented(quarters(1, 'E5'), Ornament.trill),
        ornamented(quarters(1, 'E5'), Ornament.mordent),
        ornamented(quarters(1, 'E5'), Ornament.turn),
        tremolo(quarters(1, 'E5'), 2),
      ]) {
        final script = compiled(
          at80([
            [figure, quarters(2, 'C5'), rest(3, NoteValue.half)],
          ]),
        );
        final [...pieces, last, after] = script.notesBetween(0, 10).toList();

        expect(pieces, isNotEmpty);
        for (final (i, piece) in pieces.indexed) {
          final next = i + 1 < pieces.length ? pieces[i + 1] : last;
          expect(
            piece.start + piece.duration,
            closeTo(next.start, 1e-9),
            reason: 'note $i of ${figure.ornament ?? 'the tremolo'}',
          );
        }
        expect(
          last.duration,
          closeTo(0.99 * (after.start - last.start), 1e-9),
        );
      }
    });

    test('a slurred trill sounds 40 ms into each next note, as far as the '
        'note after it', () {
      var score = at80([
        [
          ornamented(quarters(1, 'E5'), Ornament.trill),
          quarters(2, 'C5'),
          rest(3, NoteValue.half),
        ],
      ]);
      score = withLine(
        score,
        const Slur(),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(1, 4)),
      );
      final [...pieces, last, after] = compiled(
        score,
      ).notesBetween(0, 10).toList();

      expect(last.start + last.duration, closeTo(after.start, 1e-9));
      expect([
        for (final note in [...pieces, last]) note.overlap,
      ], everyElement(0.04));
    });

    /// The keys a trilled A4 of [value] plays at [tempo] quarters a minute,
    /// then those of the graces [closing] and of the B4 they lead to.
    List<int> shortTrill(
      int tempo,
      NoteValue value, {
      List<GraceChord> closing = const [],
    }) => [
      for (final note in compiled(
        changeBar(
          sessionWith([
            [
              ornamented(chordOf(1, 'A4', value: value), Ornament.trill),
              chordOf(2, 'B4', value: value, graces: closing),
              if (value == NoteValue.eighth) rest(3, NoteValue.quarter),
              rest(4, NoteValue.half),
            ],
          ]).score,
          0,
          tempos([
            TempoMark(offset: Moment.zero, tempo: Tempo(tempo.toDouble())),
          ]),
        ),
      ).notesBetween(0, 10))
        note.key,
    ];

    test('a trill in a short note is no slower than 8 notes a second', () {
      for (final tempo in [104, 120]) {
        expect(
          shortTrill(tempo, NoteValue.eighth),
          [69, 71, 69, 71, 71],
          reason: 'an eighth at $tempo',
        );
      }
      expect(shortTrill(150, NoteValue.eighth), [69, 71, 71]);
    });

    test('a short trill still alternates before the graces that end it', () {
      for (final (tempo, value) in [
        (80, NoteValue.eighth),
        (104, NoteValue.eighth),
        (120, NoteValue.eighth),
        (200, NoteValue.eighth),
        (200, NoteValue.quarter),
      ]) {
        expect(
          shortTrill(tempo, value, closing: [grace(5, 'G4'), grace(6, 'A4')]),
          [69, 71, 69, 67, 69, 71],
          reason: 'graces from below end $value at $tempo',
        );
      }
      expect(
        shortTrill(
          208,
          NoteValue.eighth,
          closing: [grace(5, 'G4'), grace(6, 'A4')],
        ),
        [69, 67, 69, 71],
        reason: 'three notes would be shorter than a 32nd at 200',
      );
    });

    test('a trill that ends on its main note drops no note it has room '
        'for', () {
      expect(
        shortTrill(
          75,
          NoteValue.quarter,
          closing: [grace(5, 'G4'), grace(6, 'A4')],
        ),
        [69, 71, 69, 71, 69, 71, 69, 71, 69, 67, 69, 71],
      );
    });

    test('a trill fits whole pairs in a short note, and plays its note alone '
        'when a pair would be too fast', () {
      final score = at80([
        [
          tripletOfEighths(20, [
            ornamented(
              chordOf(21, 'E5', value: NoteValue.eighth),
              Ornament.trill,
            ),
            chordOf(22, 'F5', value: NoteValue.eighth),
            chordOf(23, 'G5', value: NoteValue.eighth),
          ]),
          ornamented(
            chordOf(
              24,
              'E5',
              value: NoteValue.thirtySecond,
              graces: [grace(9, 'D5')],
            ),
            Ornament.trill,
          ),
          rest(25, NoteValue.thirtySecond),
          rest(26, NoteValue.sixteenth),
          rest(27, NoteValue.eighth),
          rest(28, NoteValue.half),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 76, 21),
        (0.063, 77, 21),
        (0.125, 76, 21),
        (0.188, 77, 21),
        (0.25, 77, 22),
        (0.5, 79, 23),
        (0.75, 74, 9),
        (0.797, 76, 24),
      ]);
    });

    test('mordents and turns play their neighbours in 32nds, then hold', () {
      final score = at80(
        [
          [
            ornamented(quarters(1, 'A4'), Ornament.mordent),
            ornamented(quarters(2, 'A4'), Ornament.invertedMordent),
            ornamented(quarters(3, 'A4'), Ornament.turn),
            rest(4, NoteValue.quarter),
          ],
          [
            ornamented(quarters(5, 'A4'), Ornament.invertedTurn),
            ornamented(
              chordOf(6, 'A4', value: NoteValue.sixteenth),
              Ornament.mordent,
            ),
            chordOf(7, 'C5', value: NoteValue.sixteenth),
            chordOf(8, 'D5', value: NoteValue.eighth),
            rest(9, NoteValue.half),
          ],
          [
            ornamented(quarters(10, 'C0'), Ornament.mordent),
            rest(11, NoteValue.quarter),
            rest(12, NoteValue.half),
          ],
        ],
        key: const KeySignature(-1),
      );
      final script = compiled(score);

      expect(attacks(script), [
        (0.0, 69, 1),
        (0.094, 67, 1),
        (0.188, 69, 1),
        (0.75, 69, 2),
        (0.844, 70, 2),
        (0.938, 69, 2),
        (1.5, 70, 3),
        (1.594, 69, 3),
        (1.688, 67, 3),
        (1.781, 69, 3),
        (3.0, 67, 5),
        (3.094, 69, 5),
        (3.188, 70, 5),
        (3.281, 69, 5),
        (3.75, 69, 6),
        (3.813, 67, 6),
        (3.875, 69, 6),
        (3.938, 72, 7),
        (4.125, 74, 8),
        (6.0, 12, 10),
        (6.094, 10, 10),
        (6.188, 12, 10),
      ]);
      expect(ms(script.notesBetween(0.1, 0.2).single.duration), 0.557);
    });

    test('an accidental above or below the sign alters that neighbour', () {
      final score = at80(
        [
          [
            ornamented(quarters(1, 'C5'), Ornament.turn).copyWith(
              ornamentAbove: () => Alter.flat,
              ornamentBelow: () => Alter.natural,
            ),
            ornamented(quarters(2, 'C5'), Ornament.invertedTurn).copyWith(
              ornamentBelow: () => Alter.natural,
            ),
            ornamented(quarters(3, 'F5'), Ornament.mordent).copyWith(
              ornamentAbove: () => Alter.sharp,
              ornamentBelow: () => Alter.natural,
            ),
            ornamented(
              chordOf(4, 'G5', value: NoteValue.sixteenth),
              Ornament.trill,
            ).copyWith(ornamentAbove: () => Alter.flat),
            rest(5, NoteValue.eighth),
            rest(6, NoteValue.sixteenth),
          ],
        ],
        key: const KeySignature(-3),
      );

      expect(attacks(compiled(score)), [
        (0.0, 73, 1),
        (0.094, 72, 1),
        (0.188, 71, 1),
        (0.281, 72, 1),
        (0.75, 71, 2),
        (0.844, 72, 2),
        (0.938, 74, 2),
        (1.031, 72, 2),
        (1.5, 77, 3),
        (1.594, 76, 3),
        (1.688, 77, 3),
        (2.25, 79, 4),
        (2.344, 80, 4),
      ]);
    });

    test('a note plays without an ornament that reaches past MIDI keys 0 '
        'to 127, and the notes under it keep theirs', () {
      final score = at80([
        [
          ornamented(quarters(1, 'G9'), Ornament.trill),
          ornamented(quarters(2, 'C-1'), Ornament.mordent),
          ornamented(quarters(3, 'G9'), Ornament.turn),
          ornamented(quarters(4, 'C5 G9'), Ornament.invertedMordent),
        ],
      ]);

      expect(notes(compiled(score)), [
        (0.0, 0.742, 127, 0, 1),
        (0.75, 0.742, 0, 0, 2),
        (1.5, 0.742, 127, 0, 3),
        (2.25, 0.094, 72, 0, 4),
        (2.25, 0.742, 127, 0, 4),
        (2.344, 0.094, 74, 0, 4),
        (2.438, 0.557, 72, 0, 4),
      ]);
    });

    test('an ornament plays a neighbour on MIDI key 0 or 127', () {
      final score = at80([
        [
          ornamented(quarters(1, 'F9'), Ornament.invertedMordent),
          ornamented(quarters(2, 'D-1'), Ornament.mordent),
          rest(3, NoteValue.half),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 125, 1),
        (0.094, 127, 1),
        (0.188, 125, 1),
        (0.75, 2, 2),
        (0.844, 0, 2),
        (0.938, 2, 2),
      ]);
    });

    test('a trill line trills the chords under it without an ornament', () {
      final compiler = PlaybackCompiler();
      var score = at80([
        [
          quarters(1, 'C4'),
          quarters(2, 'D4'),
          quarters(3, 'E4'),
          quarters(4, 'F4'),
        ],
        [
          quarters(5, 'G4'),
          ornamented(quarters(6, 'A4'), Ornament.mordent),
          quarters(7, 'B4'),
          quarters(8, 'C5'),
        ],
      ]);
      List<int> keys() => [
        for (final (_, key, _) in attacks(compiler.compile(score))) key,
      ];
      expect(keys(), [60, 62, 64, 65, 67, 69, 67, 69, 71, 72]);
      score = withLine(
        score,
        const TrillLine(),
        pointAt(score, 1, Moment.zero),
        pointAt(score, 1, at(1, 2)),
      );

      expect(keys(), [
        ...[60, 62, 64, 65],
        ...[67, 69, 67, 69, 67, 69, 67, 69, 67, 69],
        ...[69, 67, 69],
        ...[71, 72, 71, 72, 71, 72, 71, 72, 71, 72],
        72,
      ]);
    });

    test('graces right after a trill end it, so the note they lead to plays '
        'on its beat, and graces after a mordent or a rest stay on theirs', () {
      final score = at80([
        [
          ornamented(quarters(1, 'E5'), Ornament.trill),
          chordOf(
            2,
            'F5',
            graces: [
              grace(
                5,
                'D5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
              grace(
                6,
                'E5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
            ],
          ),
          ornamented(quarters(3, 'A4'), Ornament.mordent),
          chordOf(4, 'C5', graces: [grace(7, 'B4')]),
        ],
        [
          ornamented(chordOf(8, 'E5', value: NoteValue.eighth), Ornament.trill),
          rest(9, NoteValue.eighth),
          chordOf(
            10,
            'F5',
            graces: [
              grace(
                11,
                'D5',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
            ],
          ),
          rest(12, NoteValue.half),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 76, 1),
        (0.094, 77, 1),
        (0.188, 76, 1),
        (0.281, 77, 1),
        (0.375, 76, 1),
        (0.469, 77, 1),
        (0.563, 76, 1),
        (0.656, 74, 5),
        (0.703, 76, 6),
        (0.75, 77, 2),
        (1.5, 69, 3),
        (1.594, 67, 3),
        (1.688, 69, 3),
        (2.25, 71, 7),
        (2.297, 72, 4),
        (3.0, 76, 8),
        (3.094, 77, 8),
        (3.188, 76, 8),
        (3.281, 77, 8),
        (3.75, 74, 11),
        (3.938, 77, 10),
      ]);
    });

    test('a trill ends on its main note before the graces that end it, or '
        'on the note above when they start on its main note', () {
      final score = at80([
        [
          ornamented(quarters(1, 'E5'), Ornament.trill),
          chordOf(2, 'D5', graces: [grace(3, 'E5')]),
          rest(4, NoteValue.half),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 76, 1),
        (0.088, 77, 1),
        (0.176, 76, 1),
        (0.264, 77, 1),
        (0.352, 76, 1),
        (0.439, 77, 1),
        (0.527, 76, 1),
        (0.615, 77, 1),
        (0.703, 76, 3),
        (0.75, 74, 2),
      ]);
    });

    test('a lone appoggiatura after a trill leans on its own beat', () {
      final score = at80([
        [
          ornamented(quarters(1, 'E5'), Ornament.trill),
          chordOf(
            2,
            'F5',
            graces: [
              grace(3, 'D5', kind: GraceKind.appoggiatura),
            ],
          ),
          rest(4, NoteValue.half),
        ],
      ]);

      expect(attacks(compiled(score)), [
        (0.0, 76, 1),
        (0.075, 77, 1),
        (0.15, 76, 1),
        (0.225, 77, 1),
        (0.3, 76, 1),
        (0.375, 77, 1),
        (0.45, 76, 1),
        (0.525, 77, 1),
        (0.6, 76, 1),
        (0.675, 77, 1),
        (0.75, 74, 3),
        (1.125, 77, 2),
      ]);
    });

    test('graces that open a bar end the trill line on the bar before, '
        'unless play starts at them', () {
      final compiler = PlaybackCompiler();
      var score = at80([
        [
          quarters(1, 'C4'),
          quarters(2, 'D4'),
          quarters(3, 'E4'),
          quarters(4, 'F4'),
        ],
        [
          chordOf(
            7,
            'G4',
            graces: [
              grace(
                5,
                'E4',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
              grace(
                6,
                'F4',
                kind: GraceKind.appoggiatura,
                value: NoteValue.sixteenth,
              ),
            ],
          ),
          rest(8, NoteValue.quarter),
          rest(9, NoteValue.half),
        ],
      ]);
      List<(double, int, int)> from(int bar) => attacks(
        compiler.compile(
          score,
          PlaybackOptions(from: pointAt(score, bar, Moment.zero)),
        ),
      ).where((a) => a.$1 >= 2.0 || bar == 1).toList();
      expect(from(0), [
        (2.25, 65, 4),
        (3.0, 64, 5),
        (3.047, 65, 6),
        (3.094, 67, 7),
      ]);
      score = withLine(
        score,
        const TrillLine(),
        pointAt(score, 0, at(3, 4)),
        pointAt(score, 0, at(3, 4)),
      );

      expect(from(0), [
        (2.25, 65, 4),
        (2.344, 67, 4),
        (2.438, 65, 4),
        (2.531, 67, 4),
        (2.625, 65, 4),
        (2.719, 67, 4),
        (2.813, 65, 4),
        (2.906, 64, 5),
        (2.953, 65, 6),
        (3.0, 67, 7),
      ]);
      expect(from(1), [(0.0, 64, 5), (0.047, 65, 6), (0.094, 67, 7)]);
    });

    test('a tie holds into the next attack of its pitch, from the last '
        'stroke of a tremolo or from a grace', () {
      final score = at80([
        [
          tremolo(chordOf(1, 'C4', tie: true), 1),
          quarters(2, 'C4'),
          chordOf(3, 'E4', tie: true),
          chordOf(4, 'E4', graces: [grace(9, 'F4')]),
        ],
        [
          ornamented(chordOf(5, 'C4', tie: true), Ornament.trill),
          ornamented(quarters(6, 'C4'), Ornament.turn),
          chordOf(7, 'G4', graces: [grace(11, 'G4', tie: true)]),
          rest(8, NoteValue.quarter),
        ],
      ]);
      final script = compiled(score);

      expect(attacks(script), [
        (0.0, 60, 1),
        (0.375, 60, 1),
        (1.5, 64, 3),
        (2.25, 65, 9),
        (2.297, 64, 4),
        (3.0, 60, 5),
        (3.075, 62, 5),
        (3.15, 60, 5),
        (3.225, 62, 5),
        (3.3, 60, 5),
        (3.375, 62, 5),
        (3.45, 60, 5),
        (3.525, 62, 5),
        (3.6, 60, 5),
        (3.675, 62, 5),
        (3.75, 62, 6),
        (3.844, 60, 6),
        (3.938, 59, 6),
        (4.031, 60, 6),
        (4.5, 67, 11),
      ]);
      expect(ms(script.notesBetween(0.3, 0.4).single.duration), 1.114);
      expect(ms(script.notesBetween(4.4, 4.6).single.duration), 0.742);
    });
  });

  group('pedal', () {
    test('a pedal line holds what is let go under it until it lifts, and a '
        'reused compiler hears it', () {
      final compiler = PlaybackCompiler();
      var score = at60(2);
      expect(lengths(compiler.compile(score)), List.filled(8, 0.99));
      score = pedalled(
        score,
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(1, 2)),
      );

      // The line covers the third quarter, so the pedal lifts at second 3.
      expect(lengths(compiler.compile(score)), [
        ...[3, 2, 1, 0.99],
        ...[0.99, 0.99, 0.99, 0.99],
      ]);
    });

    test('a note let go after the lift, or as the pedal goes down, sounds '
        'its own length', () {
      var score = at60(1, parts: const [piano]);
      score = fill(score, 0, [wholes(1, 'C5')]);
      score = fill(score, 0, [
        withMarks(quarters(2, 'D3'), {Articulation.tenuto}),
        quarters(3, 'E3'),
        quarters(4, 'F3'),
        quarters(5, 'G3'),
      ], staff: 1);
      score = pedalled(
        score,
        pointAt(score, 0, at(1, 4)),
        pointAt(score, 0, at(1, 2)),
        staff: 1,
      );

      // The pedal is down from second 1 to second 3. The tenuto D3 is let
      // go at second 1 and the whole note at 3.6.
      expect(notes(compiled(score)), [
        (0.0, 3.96, 72, 0, 1),
        (0.0, 1.0, 50, 0, 2),
        (1.0, 2.0, 52, 0, 3),
        (2.0, 1.0, 53, 0, 4),
        (3.0, 0.99, 55, 0, 5),
      ]);
    });

    test('a pedal on one staff holds every staff of its part and no other '
        'part', () {
      var score = at60(1, parts: const [piano, clarinet]);
      score = fill(score, 0, [
        for (var beat = 1; beat <= 4; beat++) quarters(20 + beat, 'E4'),
      ], staff: 2);
      // The bass staff holds a bar rest, which the line covers whole.
      score = pedalled(
        score,
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, Moment.zero),
        staff: 1,
      );

      expect(
        [
          for (final note in compiled(score).notesBetween(0, 10))
            (note.channel, ms(note.duration)),
        ],
        [
          ...[(0, 4.0), (1, 0.99)],
          ...[(0, 3.0), (1, 0.99)],
          ...[(0, 2.0), (1, 0.99)],
          ...[(0, 1.0), (1, 0.99)],
        ],
      );
    });

    test('the pedal changes where one line ends and the next starts, in a '
        'bar and at a barline', () {
      // At 100 quarters a minute, where a quarter lasts 0.6 seconds.
      var score = beats(2);
      score = fill(score, 0, [
        quarters(1, 'C4'),
        quarters(2, 'D4'),
        quarters(3, 'E4'),
        withMarks(quarters(4, 'F4'), {Articulation.tenuto}),
      ]);
      score = fill(score, 1, [
        withMarks(quarters(5, 'G4'), {Articulation.tenuto}),
        quarters(6, 'A4'),
        quarters(7, 'B4'),
        quarters(8, 'C5'),
      ]);
      for (final (bar, first, last) in [
        (0, at(1, 2), at(3, 4)),
        (1, Moment.zero, Moment.zero),
        (1, at(1, 4), at(1, 2)),
      ]) {
        score = pedalled(
          score,
          pointAt(score, bar, first),
          pointAt(score, bar, last),
        );
      }

      // Each tenuto note is let go as the pedal changes, at the barline and
      // a quarter after it, and the line that starts there does not carry
      // it on.
      expect(lengths(compiled(score)), [
        ...[0.594, 0.594, 1.2, 0.6],
        ...[0.6, 1.2, 0.6, 0.594],
      ]);
    });

    test('lines that overlap keep the pedal down to the later of their '
        'ends', () {
      final score = at60(1, parts: const [piano]);
      Score lines((Moment, Moment) treble, Moment bass) => pedalled(
        pedalled(
          score,
          pointAt(score, 0, treble.$1),
          pointAt(score, 0, treble.$2),
        ),
        // The bass staff holds a bar rest, which a line covers to its end.
        pointAt(score, 0, bass),
        pointAt(score, 0, bass),
        staff: 1,
      );

      expect(lengths(compiled(lines((Moment.zero, at(1, 4)), at(1, 4)))), [
        ...[4, 3, 2, 1],
      ]);
      expect(lengths(compiled(lines((at(1, 4), at(1, 4)), Moment.zero))), [
        ...[4, 3, 2, 1],
      ]);
    });

    test('the pedal goes down on every pass and lifts where the music '
        'jumps', () {
      var score = changeBar(at60(2), 0, repeatEnd());
      score = pedalled(
        score,
        pointAt(score, 0, at(1, 2)),
        pointAt(score, 1, Moment.zero),
      );

      expect(played(score), ['1', '1#2', '2']);
      expect(lengths(compiled(score)), [
        // The repeat lifts the pedal at second 4.
        ...[0.99, 0.99, 2, 1],
        // The second time it stays down into bar 2, to second 9.
        ...[0.99, 0.99, 3, 2],
        ...[1, 0.99, 0.99, 0.99],
      ]);
    });

    test('a range or a jump that lands under a pedal line starts with the '
        'pedal down', () {
      var score = at60(2);
      score = pedalled(
        score,
        pointAt(score, 0, at(1, 2)),
        pointAt(score, 1, at(3, 4)),
      );
      final repeated = changeBar(
        changeBar(score, 1, repeatStart()),
        1,
        repeatEnd(),
      );

      expect(
        lengths(
          compiled(score, PlaybackOptions(from: pointAt(score, 1, at(1, 2)))),
        ),
        [2, 1],
      );
      expect(played(repeated), ['1', '2', '2#2']);
      expect(lengths(compiled(repeated)), [
        ...[0.99, 0.99, 6, 5],
        ...[4, 3, 2, 1],
        ...[4, 3, 2, 1],
      ]);
    });

    test('a tie chain is held when its last note is let go under the '
        'pedal', () {
      var score = at60(2);
      score = fill(score, 0, [halves(1, 'C4'), halves(2, 'D4', tie: true)]);
      score = fill(score, 1, [halves(3, 'D4'), halves(4, 'E4')]);
      score = pedalled(
        score,
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(1, 2)),
      );

      // The pedal lifts at second 4, under the tied D4, which is let go at
      // 5.6.
      expect(notes(compiled(score)), [
        (0.0, 4.0, 60, 0, 1),
        (2.0, 3.96, 62, 0, 2),
        (6.0, 1.98, 64, 0, 4),
      ]);
    });
  });

  group('timing', () {
    test('times bars at 100 quarters a minute before any tempo mark', () {
      final script = compiled(blankScore());

      expect(timings(blankScore()), [(0.0, 2.4), (2.4, 4.8)]);
      expect(script.totalSeconds, closeTo(4.8, 1e-9));
    });

    test('changes tempo at each mark, mid-bar included', () {
      final score = marked(4, {
        1: tempos([
          const TempoMark(
            offset: Moment.zero,
            tempo: Tempo(60, beat: NoteValue.half),
          ),
          TempoMark(offset: at(1, 2), tempo: const Tempo(150)),
        ]),
        2: tempos([TempoMark(offset: at(1, 2), tempo: const Tempo(75))]),
      });

      expect(timings(score), [
        (0.0, 1.8),
        (1.8, 4.2),
        (4.2, 7.4),
        (7.4, 10.6),
      ]);
      expect(
        compiled(score).secondsAt(pointAt(score, 1, at(1, 4))),
        closeTo(2.2, 1e-9),
      );
    });

    test('times a pickup by its length', () {
      final score = applied(
        blank().run(SetBarLength(idOf(blank(), 0), len(1, 4))),
      ).score;

      expect(timings(score), [(0.0, 0.6), (0.6, 3.0)]);
    });

    test('takes the tempo written before a bar, not the one played before', () {
      final score = marked(2, {
        2: (c) => c.copyWith(
          tempos: Seq(const [
            TempoMark(offset: Moment.zero, tempo: Tempo(200)),
          ]),
          navigation: Seq(const [Jump(JumpTarget.start)]),
        ),
      });

      expect(timings(score), [
        (0.0, 2.4),
        (2.4, 3.6),
        (3.6, 6.0),
        (6.0, 7.2),
      ]);
    });

    test('a range starts at zero from its first point', () {
      final score = blankScore(bars: 3);

      expect(
        timings(
          score,
          PlaybackOptions(
            from: pointAt(score, 0, at(1, 4)),
            to: pointAt(score, 1, at(1, 2)),
          ),
        ),
        [(0.0, 1.8), (1.8, 3.0)],
      );
    });

    test('says when a point is first reached', () {
      final score = marked(3, {2: repeatEnd()});
      final script = compiled(score);
      final range = compiled(
        score,
        PlaybackOptions(
          from: pointAt(score, 1, at(1, 4)),
          to: pointAt(score, 2, at(1, 2)),
        ),
      );

      expect(
        script.secondsAt(pointAt(score, 1, at(1, 4))),
        closeTo(3.0, 1e-9),
      );
      expect(
        script.secondsAt(pointAt(score, 2, Moment.zero)),
        closeTo(9.6, 1e-9),
      );
      expect(range.secondsAt(pointAt(score, 1, at(1, 2))), closeTo(0.6, 1e-9));
      expect(range.secondsAt(pointAt(score, 2, at(1, 4))), closeTo(2.4, 1e-9));
      expect(range.secondsAt(pointAt(score, 1, Moment.zero)), isNull);
      expect(range.secondsAt(pointAt(score, 2, at(1, 2))), isNull);
    });
  });

  group('tempo lines', () {
    test('move to their factor by the end of their last event and stay', () {
      final slower = withTempoLine(
        at60(2),
        0.5,
        (0, Moment.zero),
        (0, at(3, 4)),
      );
      final faster = withTempoLine(at60(2), 2, (0, Moment.zero), (0, at(3, 4)));

      expect(timings(slower), [(0.0, 5.545), (5.545, 13.545)]);
      expect(
        [for (final (start, _, _) in attacks(compiled(slower))) start],
        [0.0, 1.068, 2.301, 3.76, 5.545, 7.545, 9.545, 11.545],
      );
      expect(timings(faster), [(0.0, 2.773), (2.773, 4.773)]);
    });

    test('stop moving at the end of their last event, mid-bar too', () {
      final score = withTempoLine(
        at60(2),
        0.5,
        (0, at(1, 2)),
        (1, Moment.zero),
      );

      expect(
        [for (final (start, _, _) in attacks(compiled(score))) start],
        [0.0, 1.0, 2.0, 3.094, 4.433, 6.159, 8.159, 10.159],
      );
      expect(timings(score), [(0.0, 4.433), (4.433, 12.159)]);
    });

    test('arrive at a tempo mark where they end', () {
      final score = changeBar(
        withTempoLine(at60(2), 0.9, (0, Moment.zero), (0, at(3, 4))),
        1,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(30))]),
      );

      expect(timings(score), [(0.0, 5.545), (5.545, 13.545)]);
    });

    test('arrive at the first tempo mark inside them', () {
      var score = withTempoLine(at60(3), 0.9, (0, Moment.zero), (1, at(3, 4)));
      score = changeBar(
        score,
        1,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(30))]),
      );
      score = changeBar(
        score,
        2,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(60))]),
      );

      expect(timings(score), [
        (0.0, 5.545),
        (5.545, 13.545),
        (13.545, 17.545),
      ]);
    });

    test('give way to a line that starts inside them', () {
      var score = withTempoLine(at60(3), 0.5, (0, Moment.zero), (0, at(3, 4)));
      score = withTempoLine(score, 2, (0, at(1, 2)), (1, at(3, 4)));

      expect(timings(score), [
        (0.0, 4.603),
        (4.603, 7.847),
        (7.847, 10.513),
      ]);
    });

    test('play for every part from any staff, muted or not', () {
      final score = withTempoLine(
        at60(2, parts: const [morinKhuur, piano]),
        0.5,
        (0, Moment.zero),
        (0, at(3, 4)),
        staff: 2,
      );

      expect(
        timings(score, PlaybackOptions(muted: {score.parts[1].id})),
        [(0.0, 5.545), (5.545, 13.545)],
      );
    });

    test('stretch a fermata under them', () {
      var score = fill(at60(1), 0, [
        quarters(11, 'C4'),
        withMarks(quarters(12, 'C4'), {Articulation.fermata}),
        quarters(13, 'C4'),
        quarters(14, 'C4'),
      ]);
      score = withTempoLine(score, 0.5, (0, Moment.zero), (0, at(3, 4)));

      expect(
        [for (final (start, _, _) in attacks(compiled(score))) start],
        [0.0, 1.068, 3.535, 4.993],
      );
    });

    test('are heard by a reused compiler', () {
      final compiler = PlaybackCompiler();
      final score = at60(2);
      compiler.compile(score);

      final slowed = compiler.compile(
        withTempoLine(score, 0.5, (0, Moment.zero), (0, at(3, 4))),
      );

      expect(
        [for (final bar in slowed.bars) (ms(bar.start), ms(bar.end))],
        [(0.0, 5.545), (5.545, 13.545)],
      );
    });

    test('have a positive factor', () {
      expect(
        () => TempoLine(text: 'rit.', factor: 0 * 1.0),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('playback point', () {
    test('gives back each point secondsAt places, on every pass', () {
      final score = twiceThroughEverything();
      final script = compiled(score);
      final firstStart = <MeasureId, double>{};

      expect(played(score), ['1', '2', '3', '4', '1#2', '2#2', '3#2', '4#2']);
      for (final bar in script.bars) {
        // Tempo is read in notated order, so a bar is timed alike on every
        // pass, and secondsAt gives the time into it as well as the first
        // time it is reached.
        final first = firstStart.putIfAbsent(bar.measure, () => bar.start);
        for (var k = 0; k < 64; k++) {
          final into =
              script.secondsAt(ScorePoint(bar.measure, at(k, 64)))! - first;
          final point = script.pointAt(bar.start + into)!;

          expect(
            (point.bar.measure, point.bar.pass),
            (bar.measure, bar.pass),
            reason: '64th $k of pass ${bar.pass}',
          );
          expect(point.offset, closeTo(k / 64, 1e-9));
        }
      }
    });

    test("finds every note of every pass at its event's onset", () {
      final score = twiceThroughEverything();
      final script = compiled(score);
      var found = 0;

      for (final bar in script.bars) {
        for (final note in script.notesBetween(bar.start, bar.end)) {
          final point = script.pointAt(note.start)!;

          expect(
            (point.bar.measure, point.bar.pass),
            (bar.measure, bar.pass),
          );
          expect(
            point.offset,
            closeTo(
              score.lookup(note.source)!.onset.wholeNotes.toDouble(),
              1e-9,
            ),
          );
          found++;
        }
      }
      expect(found, 32);
    });

    test('is null before the start and from the end on', () {
      final score = at60(2);
      final script = compiled(score);

      expect(script.totalSeconds, 8);
      expect(reached(score, script, -0.001), isNull);
      expect(reached(score, script, 0), (1, 1, 0.0));
      expect(reached(score, script, 7), (2, 1, 0.75));
      expect(reached(score, script, 8), isNull);
      expect(reached(score, script, 9), isNull);
    });

    test('gives the instant a bar starts to that bar, on its pass', () {
      final score = changeBar(at60(2), 1, repeatEnd());
      final script = compiled(score);

      expect(reached(score, script, 3.9), (1, 1, 0.975));
      expect(reached(score, script, 4), (2, 1, 0.0));
      expect(reached(score, script, 8), (1, 2, 0.0));
      expect(reached(score, script, 9), (1, 2, 0.25));
      expect(reached(score, script, 12), (2, 2, 0.0));
    });

    test('moves at half speed under a fermata', () {
      final score = fill(at60(1), 0, [
        quarters(11, 'C4'),
        quarters(12, 'C4'),
        withMarks(quarters(13, 'C4'), {Articulation.fermata}),
        quarters(14, 'C4'),
      ]);
      final script = compiled(score);

      expect(reached(score, script, 1), (1, 1, 0.25));
      expect(reached(score, script, 3), (1, 1, 0.625));
      expect(reached(score, script, 4), (1, 1, 0.75));
      expect(reached(score, script, 4.5), (1, 1, 0.875));
    });

    test('slows with a rit. and keeps the tempo it reaches', () {
      final score = slowing(2);
      final script = compiled(score);

      for (final wholes in [0.1, 0.5, 0.9]) {
        expect(
          reached(score, script, slowingSeconds(wholes)),
          (1, 1, wholes),
        );
      }
      expect(reached(score, script, slowingSeconds(1) + 2), (2, 1, 0.25));
    });

    test('changes pace at a tempo mark inside a bar', () {
      final score = marked(1, {
        1: tempos([
          const TempoMark(
            offset: Moment.zero,
            tempo: Tempo(60, beat: NoteValue.half),
          ),
          TempoMark(offset: at(1, 2), tempo: const Tempo(150)),
        ]),
      });
      final script = compiled(score);

      expect(reached(score, script, 0.5), (1, 1, 0.25));
      expect(reached(score, script, 1), (1, 1, 0.5));
      expect(reached(score, script, 1.4), (1, 1, 0.75));
    });

    test('counts from the bar start in a range', () {
      final steady = at60(3);
      final range = compiled(
        steady,
        PlaybackOptions(
          from: pointAt(steady, 0, at(1, 4)),
          to: pointAt(steady, 1, at(1, 2)),
        ),
      );
      final score = slowing(2);
      final fromRit = compiled(
        score,
        PlaybackOptions(from: pointAt(score, 0, at(1, 2))),
      );

      expect(reached(steady, range, 0), (1, 1, 0.25));
      expect(reached(steady, range, 1), (1, 1, 0.5));
      expect(reached(steady, range, 3), (2, 1, 0.0));
      expect(reached(steady, range, 4), (2, 1, 0.25));
      expect(reached(steady, range, 5), isNull);
      expect(reached(score, fromRit, 0), (1, 1, 0.5));
      expect(
        reached(score, fromRit, slowingSeconds(0.75) - slowingSeconds(0.5)),
        (1, 1, 0.75),
      );
    });
  });

  group('glissandi', () {
    test('a note glides up a semitone at a time over its length, each step '
        'reported as its chord', () {
      final script = compiled(
        glided(
          [
            [quarters(1, 'C4'), quarters(2, 'G4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
        ),
      );

      expect(notes(script, 0, 2), [
        (0.0, 0.143, 60, 0, 1),
        (0.143, 0.143, 61, 0, 1),
        (0.286, 0.143, 62, 0, 1),
        (0.429, 0.143, 63, 0, 1),
        (0.571, 0.143, 64, 0, 1),
        (0.714, 0.143, 65, 0, 1),
        (0.857, 0.141, 66, 0, 1),
        (1.0, 0.99, 67, 0, 2),
      ]);
      expect(sources(script, 0.5), [1]);
      expect(sources(script, 1.5), [2]);
    });

    test('a note glides down, and to its own key not at all', () {
      final down = compiled(
        glided(
          [
            [quarters(1, 'E4'), quarters(2, 'C4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
        ),
      );
      final level = compiled(
        glided(
          [
            [quarters(1, 'E4'), quarters(2, 'E4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
        ),
      );

      expect(keysBetween(down, 0, 1.5), [64, 63, 62, 61, 60]);
      expect(notes(level, 0, 1.5), [
        (0.0, 0.99, 64, 0, 1),
        (1.0, 0.99, 64, 0, 2),
      ]);
    });

    test('a glissando across a barline glides over the whole first note', () {
      final script = compiled(
        glided(
          [
            [wholes(1, 'C4')],
            [wholes(2, 'E4')],
          ],
          (0, 0),
          (1, 0),
        ),
      );

      expect(attacks(script), [
        (0.0, 60, 1),
        (1.0, 61, 1),
        (2.0, 62, 1),
        (3.0, 63, 1),
        (4.0, 64, 2),
      ]);
    });

    test('only the note a line starts on glides, to the note it ends on', () {
      final script = compiled(
        glided(
          [
            [chordOf(1, 'C4 E4'), chordOf(2, 'D4 G4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
          lines: const [Glissando(from: NoteId(10), to: NoteId(20))],
        ),
      );

      expect(attacks(script).take(4), [
        (0.0, 60, 1),
        (0.0, 64, 1),
        (0.5, 61, 1),
        (1.0, 62, 2),
      ]);
      expect(notes(script, 0, 1).where((note) => note.$3 == 64), [
        (0.0, 0.99, 64, 0, 1),
      ]);
    });

    test('a line of voice two glides to the voice-one note it names, past '
        'the note its own voice plays there', () {
      var score = fill(
        fill(blankScore(), 0, [
          chordOf(1, 'C5'),
          chordOf(2, 'D5'),
          halves(3, 'C5'),
        ]),
        0,
        [chordOf(4, 'E4'), chordOf(5, 'F4'), rest(6, NoteValue.half)],
        slot: VoiceSlot.two,
      );
      score = changeBar(
        score,
        0,
        tempos([const TempoMark(offset: Moment.zero, tempo: Tempo(60))]),
      );
      score = withSpanner(
        score,
        const Glissando(from: NoteId(40), to: NoteId(20)),
        pointAt(score, 0, Moment.zero),
        pointAt(score, 0, at(1, 4)),
        voice: VoiceSlot.two,
      );

      expect(
        [
          for (final (start, key, source) in attacks(compiled(score)))
            if (source == 4) (start, key),
        ],
        [for (var step = 0; step < 10; step++) (step / 10, 64 + step)],
      );
    });

    test('a line that names no note, or a note its chord lacks, joins the '
        'top notes', () {
      for (final line in const [
        Glissando(),
        Glissando(from: NoteId(999), to: NoteId(998)),
      ]) {
        final paired = compiled(
          glided(
            [
              [chordOf(1, 'C4 E4'), chordOf(2, 'D4 G4'), halves(3, 'C4')],
            ],
            (0, 0),
            (0, 1),
            lines: [line],
          ),
        );

        expect(attacks(paired).take(5), [
          (0.0, 60, 1),
          (0.0, 64, 1),
          (0.333, 65, 1),
          (0.667, 66, 1),
          (1.0, 62, 2),
        ], reason: '$line');
      }
    });

    test('a line that names no end note glides to the note at its start '
        "note's place in the chord it ends on", () {
      final script = compiled(
        glided(
          [
            [chordOf(1, 'C4 E4'), chordOf(2, 'D4 G4 B4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
          lines: const [Glissando(from: NoteId(10))],
        ),
      );

      expect(attacks(script).take(4), [
        (0.0, 60, 1),
        (0.0, 64, 1),
        (0.5, 61, 1),
        (1.0, 62, 2),
      ]);
    });

    test('two crossed lines from one chord glide each note along its own', () {
      final script = compiled(
        glided(
          [
            [chordOf(1, 'C4 F4'), chordOf(2, 'D4 A4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
          lines: const [
            Glissando(from: NoteId(10), to: NoteId(21)),
            Glissando(from: NoteId(11), to: NoteId(20)),
          ],
        ),
      );

      expect(
        [
          for (final (_, key, source) in attacks(script))
            if (source == 1) key,
        ]..sort(),
        [60, 61, 62, 63, 63, 64, 64, 65, 65, 66, 67, 68],
      );
    });

    test('a chord without a line does not glide', () {
      final script = compiled(
        glided(
          [
            [
              chordOf(1, 'C4 G4'),
              quarters(2, 'C4'),
              quarters(3, 'E4'),
              quarters(4, 'C4'),
            ],
          ],
          (0, 1),
          (0, 2),
        ),
      );

      expect(attacks(script).take(3), [
        (0.0, 60, 1),
        (0.0, 67, 1),
        (1.0, 60, 2),
      ]);
    });

    test('a note tied into the glide holds through its first step, though '
        'another note of the chord glides through its key', () {
      final script = compiled(
        glided(
          [
            [
              chordOf(1, 'E4', tie: true),
              chordOf(2, 'C4 E4'),
              chordOf(3, 'G4 B4'),
              quarters(4, 'C4'),
            ],
          ],
          (0, 1),
          (0, 2),
          lines: const [
            Glissando(from: NoteId(20), to: NoteId(30)),
            Glissando(from: NoteId(21), to: NoteId(31)),
          ],
        ),
      );

      expect(
        notes(script, 0, 2).where((note) => note.$3 == 64),
        [(0.0, 1.143, 64, 0, 1), (1.571, 0.143, 64, 0, 2)],
      );
    });

    test('a glide into a tie lands on one note as long as the chain', () {
      final script = compiled(
        glided(
          [
            [
              quarters(1, 'C4'),
              chordOf(2, 'D4', tie: true),
              quarters(3, 'D4'),
              quarters(4, 'C4'),
            ],
          ],
          (0, 0),
          (0, 1),
        ),
      );

      expect(notes(script, 0, 3), [
        (0.0, 0.5, 60, 0, 1),
        (0.5, 0.495, 61, 0, 1),
        (1.0, 1.98, 62, 0, 2),
      ]);
    });

    test('a note that ties on plays its tie and does not glide', () {
      final script = compiled(
        glided(
          [
            [
              chordOf(1, 'C4', tie: true),
              quarters(2, 'C4'),
              quarters(3, 'E4'),
              quarters(4, 'C4'),
            ],
          ],
          (0, 0),
          (0, 2),
        ),
      );

      expect(notes(script, 0, 3), [
        (0.0, 1.98, 60, 0, 1),
        (2.0, 0.99, 64, 0, 3),
      ]);
    });

    test('a trill, a trill line or a tremolo plays instead of the glide', () {
      List<int> first(ChordEvent chord, {bool line = false}) {
        var score = glided(
          [
            [chord, quarters(2, 'G4'), halves(3, 'C4')],
          ],
          (0, 0),
          (0, 1),
        );
        if (line) {
          score = withLine(
            score,
            const TrillLine(),
            pointAt(score, 0, Moment.zero),
            pointAt(score, 0, Moment.zero),
          );
        }
        return keysBetween(compiled(score), 0, 1).toSet().toList();
      }

      expect(first(ornamented(quarters(1, 'C4'), Ornament.trill)), [60, 62]);
      expect(first(quarters(1, 'C4'), line: true), [60, 62]);
      expect(first(ornamented(quarters(1, 'C4'), Ornament.mordent)), [60, 59]);
      expect(first(tremolo(quarters(1, 'C4'), 2)), [60]);
    });

    test('graces take their time first and the glide fills the rest', () {
      final script = compiled(
        glided(
          [
            [
              chordOf(1, 'C4', graces: [grace(5, 'B3')]),
              quarters(2, 'E4'),
              halves(3, 'C4'),
            ],
          ],
          (0, 0),
          (0, 1),
        ),
      );

      expect(attacks(script).take(6), [
        (0.0, 59, 5),
        (0.063, 60, 1),
        (0.297, 61, 1),
        (0.531, 62, 1),
        (0.766, 63, 1),
        (1.0, 64, 2),
      ]);
    });

    test('a range that stops before the glide ends still glides, and one '
        'that starts at its end does not', () {
      final score = glided(
        [
          [quarters(1, 'C4'), quarters(2, 'E4'), halves(3, 'C4')],
        ],
        (0, 0),
        (0, 1),
      );

      expect(
        keysBetween(
          compiled(
            score,
            PlaybackOptions(to: pointAt(score, 0, at(1, 4))),
          ),
          0,
          double.infinity,
        ),
        [60, 61, 62, 63],
      );
      expect(
        attacks(
          compiled(
            score,
            PlaybackOptions(from: pointAt(score, 0, at(1, 4))),
          ),
        ).first,
        (0.0, 64, 2),
      );
    });

    test('one compiler follows a glissando added, and a target changed in '
        'another bar', () {
      final compiler = PlaybackCompiler();
      final plain = glided(
        [
          [wholes(1, 'C4')],
          [wholes(2, 'E4')],
        ],
        (0, 0),
        (1, 0),
      ).copyWith(spanners: const Seq.empty());
      final withGlide = glided(
        [
          [wholes(1, 'C4')],
          [wholes(2, 'E4')],
        ],
        (0, 0),
        (1, 0),
      );
      final lowered = fill(withGlide, 1, [wholes(2, 'D4')]);

      expect(keysBetween(compiler.compile(plain), 0, 8), [60, 64]);
      expect(
        keysBetween(compiler.compile(withGlide), 0, 8),
        [60, 61, 62, 63, 64],
      );
      expect(keysBetween(compiler.compile(lowered), 0, 8), [60, 61, 62]);
    });
  });
}
