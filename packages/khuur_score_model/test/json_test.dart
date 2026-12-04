import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:test/test.dart';

import 'random_edits.dart';
import 'showcase.dart';
import 'support.dart';

List<String> views(Score score) => [
  for (final column in score.measures)
    describeView(score.measureView(column.id)),
];

final golden = File('test/golden/showcase.json');

/// Marks a member to remove in [put].
const missing = Object();

/// [root] with the value at [path] (as in `$.parts[0].name`) set to
/// [value], or removed when [value] is [missing].
Object? put(Object? root, String path, Object? value) {
  if (path == r'$') {
    return value;
  }
  final steps = [
    for (final match in RegExp(r'\.(\w+)|\[(\d+)\]').allMatches(path))
      match[1] ?? int.parse(match[2]!),
  ];
  var node = root;
  for (final step in steps.take(steps.length - 1)) {
    node = step is String
        ? (node! as Map<String, Object?>)[step]
        : (node! as List<Object?>)[step as int];
  }
  final last = steps.last;
  if (last is String) {
    final map = node! as Map<String, Object?>;
    if (identical(value, missing)) {
      map.remove(last);
    } else {
      map[last] = value;
    }
  } else {
    (node! as List<Object?>)[last as int] = value;
  }
  return root;
}

typedef Broken = ({Map<String, Object?> set, String at, String rule});

/// The file with [value] at [at], refused there for [rule].
Broken bad(String at, Object? value, String rule) =>
    (set: {at: value}, at: at, rule: rule);

/// The file with each of [set], refused at [at] for [rule].
Broken badAt(String at, String rule, Map<String, Object?> set) =>
    (set: set, at: at, rule: rule);

const bar0 = r'$.measures[0].staves[0]';
const chord0 = '$bar0.voices[0].items[0]';
const drums0 = r'$.measures[0].staves[2].voices[0].items[0]';
const tuplet1 = r'$.measures[1].staves[0].voices[0].items[0]';

final broken = <Broken>[
  bad(r'$', <Object?>[], 'expected an object'),
  bad(
    r'$.measures[0].staves[0].voices[0].items[0].ornamentBelow',
    'sharpish',
    'expected one of doubleFlat, threeQuarterFlat, flat, quarterFlat, natural, quarterSharp, sharp, threeQuarterSharp, doubleSharp',
  ),
  badAt(
    r'$.measures[0].staves[0].voices[0].items[0].ornamentAbove',
    'an ornament accidental needs an ornament',
    {r'$.measures[0].staves[0].voices[0].items[0].ornament': missing},
  ),
  bad(r'$.schema', 2, 'written by a newer version'),
  bad(r'$.schema', 0, 'no such version'),
  bad(r'$.schema', missing, 'missing'),
  bad(r'$.parts', <String, Object?>{}, 'expected a list'),
  bad(r'$.parts', <Object?>[], 'a score has at least one part'),
  badAt(r'$.parts', 'a score shows at least one part', {
    r'$.parts[0].hidden': true,
    r'$.parts[2].hidden': true,
  }),
  bad(r'$.parts[0].id', '1', 'expected an integer'),
  bad(r'$.parts[0].name', 3, 'expected a string'),
  bad(r'$.parts[1].hidden', 'yes', 'expected true or false'),
  bad(r'$.parts[1].id', 1, 'id 1 is used twice'),
  bad(r'$.parts[2].staves[0].id', 2, 'id 2 is used twice'),
  bad(r'$.parts[0].staves', <Object?>[], 'a part has at least one staff'),
  bad(r'$.parts[0].staves[0].lines', 0, 'a staff has at least one line'),
  bad(r'$.parts[0].instrument.program', 128, 'a MIDI number is 0 to 127'),
  bad(r'$.parts[0].instrument.program', -1, 'a MIDI number is 0 to 127'),
  bad(r'$.parts[2].instrument.bank', -1, 'a bank is 0 or more'),
  bad(
    r'$.parts[0].instrument.clef',
    'violin',
    'expected one of treble, treble8vb, treble8va, bass, bass8vb, soprano, mezzoSoprano, alto, tenor, baritoneC, baritoneF, percussion',
  ),
  for (final interval in [
    [1],
    [1, 2, 3],
  ])
    bad(
      r'$.parts[1].instrument.transposition',
      interval,
      'a transposition is [steps, semitones]',
    ),
  bad(
    r'$.parts[2].instrument.drums[1].name',
    'Snare',
    'the kit names Snare twice',
  ),
  bad(r'$.measures', <Object?>[], 'a score has at least one measure'),
  bad(r'$.measures[1].id', 10, 'id 10 is used twice'),
  bad(r'$.measures[0].meter', missing, 'missing'),
  bad(r'$.measures[0].meter', '4', 'expected a meter such as "3+2+2/8"'),
  bad(r'$.measures[0].meter', '0/4', 'expected a meter such as "3+2+2/8"'),
  bad(r'$.measures[0].meter', '4/3', 'the unit is a power of two up to 128'),
  bad(r'$.measures[0].meter', '4/256', 'the unit is a power of two up to 128'),
  bad(r'$.measures[0].meter', '65/1', 'a bar lasts at most 64 whole notes'),
  bad(r'$.measures[0].meter', '8193/128', 'a bar lasts at most 64 whole notes'),
  bad(r'$.measures[0].length', '129/2', 'a bar lasts at most 64 whole notes'),
  bad(r'$.measures[0].key', 8, 'a key has 7 flats to 7 sharps'),
  bad(r'$.measures[0].key', -8, 'a key has 7 flats to 7 sharps'),
  bad(r'$.measures[2].mode', 'dorian', 'expected one of none, major, minor'),
  bad(
    r'$.measures[0].length',
    '1/384',
    'a bar holds a whole number of 128th notes',
  ),
  bad(
    r'$.measures[0].length',
    '0',
    'a bar holds a whole number of 128th notes',
  ),
  for (final count in [2, 4])
    bad(r'$.measures[0].staves', [
      for (var i = 0; i < count; i++) <String, Object?>{},
    ], 'expected 3, one per staff'),
  bad(r'$.measures[1].repeatEnd', 1, 'a repeat plays twice or more'),
  for (final (at, endings) in [
    ('', <Object?>[]),
    ('[0]', [0]),
    ('[1]', [2, 2]),
  ])
    badAt(
      '\$.measures[2].volta.endings$at',
      'an ending lists its passes from 1, in order',
      {r'$.measures[2].volta.endings': endings},
    ),
  bad(
    r'$.measures[0].navigation[0]',
    'dal segno',
    'expected segno, coda, toCoda, fine or a jump',
  ),
  for (final bpm in [0, double.infinity])
    bad(
      r'$.measures[0].tempos[0].bpm',
      bpm,
      'a tempo is a finite number above 0',
    ),
  badAt(
    r'$.measures[2].tempos[1]',
    'tempo marks are in time order, one at a time',
    {r'$.measures[2].tempos[1].at': '0'},
  ),
  bad(r'$.measures[2].tempos[1].at', '3/4', 'not inside the bar'),
  bad(r'$.measures[0].key', missing, 'missing'),
  bad(r'$.measures[0].staves[0].clef', missing, 'missing'),
  bad(
    r'$.measures[1].staves[0].clefChanges[0].at',
    '0',
    'a clef change comes after the bar starts',
  ),
  for (final second in ['1/4', '1/2'])
    badAt(
      r'$.measures[1].staves[0].clefChanges[1]',
      'clef changes are in time order, one at a time',
      {
        r'$.measures[1].staves[0].clefChanges': [
          {'at': '1/2', 'clef': 'alto'},
          {'at': second, 'clef': 'bass'},
        ],
      },
    ),
  bad('$bar0.directions[0].at', '1/4', 'not inside the bar'),
  badAt('$bar0.directions[1]', 'directions are in time order', {
    '$bar0.directions[0].at': '1/8',
  }),
  bad(
    '$bar0.directions[0].dynamic',
    'loud',
    'expected one of pppp, ppp, pp, p, mp, mf, f, ff, fff, ffff, sf, sfz, fp, rfz',
  ),
  bad('$bar0.directions[2].chord', 'H', 'expected a pitch name such as "F#"'),
  bad('$bar0.directions[2].bass', 'Eb4', 'expected a pitch name such as "F#"'),
  badAt(
    '$bar0.voices[0].items',
    'spans 0, bar is 1/4',
    {'$bar0.voices[0].items': <Object?>[]},
  ),
  badAt('$bar0.voices', 'voice one comes first', {
    '$bar0.voices': [
      {
        'voice': 2,
        'items': [
          {'rest': 99, 'value': 'quarter'},
        ],
      },
    ],
  }),
  badAt('$bar0.voices[1]', 'voices are in order, each once', {
    '$bar0.voices[0].voice': 2,
  }),
  bad('$bar0.voices[1].voice', 5, 'a voice is 1 to 4'),
  badAt('$bar0.voices[0].items[0]', 'voice one has no gaps', {
    '$bar0.voices[0].items': [
      {'gap': '1/4'},
    ],
  }),
  badAt(
    '$bar0.voices[1].items',
    'a voice other than one holds more than gaps',
    {
      '$bar0.voices[1].items': [
        {'gap': '1/4'},
      ],
    },
  ),
  bad('$bar0.voices[1].items[0].gap', '0', 'expected a length above 0'),
  bad(
    '$bar0.voices[1].items[0].gap',
    '1/0',
    'expected a fraction such as "3/8"',
  ),
  badAt(
    r'$.measures[0].staves[1].voices[0].items[1]',
    'a measure rest is alone in its voice',
    {
      r'$.measures[0].staves[1].voices[0].items': [
        {'rest': 99, 'value': 'eighth'},
        {'measureRest': 17},
      ],
    },
  ),
  bad(
    r'$.measures[0].staves[1].voices[0].items[0].articulations',
    ['accent'],
    'a rest holds only a fermata',
  ),
  for (final (key, value) in [('rest', 99), ('chord', missing)])
    badAt(
      chord0,
      'expected exactly one of gap, measureRest, chord, rest, tuplet',
      {
        '$chord0.$key': value,
      },
    ),
  bad(
    '$chord0.value',
    'quarter....',
    'expected a note value such as "quarter."',
  ),
  bad('$chord0.value', 'crotchet', 'expected a note value such as "quarter."'),
  bad('$chord0.notes', <Object?>[], 'a chord has at least one note'),
  badAt('$chord0.notes[1]', 'a chord lists its notes in order, each once', {
    '$chord0.notes[1].pitch': 'F#4',
  }),
  bad('$chord0.notes[0].pitch', 'H4', 'expected a pitch such as "F#4"'),
  badAt('$chord0.notes[1]', 'a note has a tie or a let-ring tie, not both', {
    '$chord0.notes[1].letRing': true,
  }),
  for (final pitch in ['G#9', 'C-2'])
    bad(
      '$chord0.notes[0].pitch',
      pitch,
      'a pitch lies within MIDI keys 0 to 127',
    ),
  bad(
    '$chord0.value',
    'oneTwentyEighth.',
    'a value lasts a whole number of 128th notes',
  ),
  bad('$chord0.notes[0].pitch', 'F#', 'expected a pitch such as "F#4"'),
  badAt('$chord0.notes[0]', 'a pitched staff takes pitches', {
    '$chord0.notes[0]': {'id': 12, 'drum': 'Snare'},
  }),
  bad('$chord0.notes[0].string', 4, 'the instrument has no such string'),
  bad('$chord0.notes[0].string', -1, 'the instrument has no such string'),
  bad('$chord0.notes[0].fingering', -1, 'a finger number is 0 or more'),
  bad('$chord0.notes[1].id', 12, 'id 12 is used twice'),
  bad('$chord0.graces[0].id', 11, 'id 11 is used twice'),
  bad('$chord0.graces[0].notes[0].id', 12, 'id 12 is used twice'),
  bad('$chord0.tremolo', 5, 'tremolo strokes are 0 to 4'),
  bad('$chord0.lyrics[0].verse', 0, 'verses count from 1'),
  badAt('$chord0.lyrics[1]', 'a chord has one lyric per verse, in order', {
    '$chord0.lyrics[1].verse': 1,
  }),
  badAt('$drums0.notes[0]', 'a percussion staff takes drums', {
    '$drums0.notes[0]': {'id': 19, 'pitch': 'F4'},
  }),
  bad('$drums0.notes[0].drum', 'Cowbell', 'the kit has no Cowbell'),
  bad('$drums0.graces[0].notes[0].drum', 'Cowbell', 'the kit has no Cowbell'),
  bad(
    '$tuplet1.members[1]',
    {'gap': '1/8'},
    'expected exactly one of chord, rest, tuplet',
  ),
  badAt('$tuplet1.members', 'members span 1/2, expected 3/8', {
    '$tuplet1.members[1]': {'rest': 34, 'value': 'quarter'},
  }),
  for (final ratio in [
    [3],
    [3, 2, 1],
  ])
    bad('$tuplet1.ratio', ratio, 'a ratio is [actual, normal]'),
  bad('$tuplet1.ratio[1]', 0, 'ratio terms are above 0'),
  badAt('$tuplet1.members[2].tuplet', 'id 35 is used twice', {
    '$tuplet1.tuplet': 35,
  }),
  badAt(r'$.spanners[1].id', 'id 81 is used twice', {r'$.spanners[0].id': 81}),
  bad(r'$.spanners[0].staff', 99, 'no such staff'),
  bad(
    r'$.spanners[0].kind',
    'tie',
    'expected one of slur, crescendo, diminuendo, octave, trill, tempo, pedal, glissando',
  ),
  bad(r'$.spanners[0].from.measure', 99, 'no such bar'),
  bad(r'$.spanners[0].from.at', '1', 'not inside the bar'),
  bad(
    r'$.spanners[3].shift',
    'up9',
    'expected one of up8, down8, up15, down15, up22, down22',
  ),
  bad(r'$.spanners[5].factor', 0, 'a factor is a finite number above 0'),
  bad(r'$.spanners[0].voice', missing, 'a slur or glissando names its voice'),
  bad(r'$.spanners[1].voice', 2, 'only a slur or glissando names a voice'),
  for (final at in ['0', '1/16'])
    badAt(r'$.spanners[0].to', 'a slur or glissando ends after it starts', {
      r'$.spanners[0].to': {'measure': 30, 'at': at},
    }),
  badAt(r'$.spanners[1].to', 'a line cannot end before it starts', {
    r'$.spanners[1].from': {'measure': 60, 'at': '0'},
  }),
];

void main() {
  group('JSON save format', () {
    test('writes every field as the golden file shows', () {
      if (Platform.environment['UPDATE_GOLDEN'] == '1') {
        golden.writeAsStringSync(saved(showcase()));
      }

      expect(saved(showcase()), golden.readAsStringSync());
    });

    test('reads the golden file back to the score it was saved from', () {
      final loaded = scoreFromJson(jsonDecode(golden.readAsStringSync()));

      expect(saved(loaded), golden.readAsStringSync());
      expect(views(loaded), views(showcase()));
    });

    group('a let-ring tie before a note of its tone', () {
      Score before({required bool letRing}) => fill(blankScore(), 0, [
        chordOf(
          1,
          'C4',
          value: NoteValue.half,
          tie: !letRing,
          letRing: letRing,
        ),
        chordOf(2, letRing ? 'C4' : 'D4', value: NoteValue.half),
      ]);

      Object? savedNote(Score score) =>
          const [
            'measures',
            0,
            'staves',
            0,
            'voices',
            0,
            'items',
            0,
            'notes',
            0,
          ].fold<Object?>(
            jsonDecode(jsonEncode(scoreToJson(score))),
            (node, step) => step is String
                ? (node! as Map)[step]
                : (node! as List)[step as int],
          );

      List<String> ties(Score score) => [
        for (final TieView(:from, :to)
            in score.measureView(score.measures.first.id).staves.first.ties)
          '${from.value} -> ${to?.note.value}',
      ];

      test('saves as letRing and loads back ringing', () {
        final score = before(letRing: true);

        expect(savedNote(score), {'id': 10, 'pitch': 'C4', 'letRing': true});
        expect(ties(reloaded(score)), ['10 -> null']);
        expect(bar(reloaded(score), 0), ['C4/half~lv', 'C4/half']);
      });

      test('in a file saved before letRing, a tie to no note loads as a tie '
          'to no note', () {
        final score = before(letRing: false);

        final loaded = reloaded(score);

        expect(savedNote(score), {'id': 10, 'pitch': 'C4', 'tie': true});
        expect(ties(loaded), ['10 -> null']);
        expect(bar(loaded, 0), ['C4/half~', 'D4/half']);
      });
    });

    test('reads every spanner kind back equal to the one it was saved', () {
      final kinds = [for (final s in showcase().spanners) s.kind];
      final loaded = [for (final s in reloaded(showcase()).spanners) s.kind];

      expect(
        {for (final kind in kinds) kind.runtimeType},
        {
          Slur,
          Hairpin,
          OctaveLine,
          TrillLine,
          TempoLine,
          PedalLine,
          Glissando,
        },
      );
      expect(loaded, kinds);
      expect(
        [for (final k in loaded) k.hashCode],
        [
          for (final k in kinds) k.hashCode,
        ],
      );
    });

    test('equates spanner kinds by their fields, not by instance', () {
      const constants = <SpannerKind>[
        Slur(dashed: true),
        Hairpin(crescendo: true),
        OctaveLine(OctaveShift.down15),
        TrillLine(),
        TempoLine(text: 'poco rit.', factor: 0.9),
        PedalLine(),
        Glissando(from: NoteId(1), to: NoteId(2)),
      ];
      // New instances, so that equality and not const canonicalising is what
      // makes them equal to the constants.
      final built = <SpannerKind>[
        // ignore: prefer_const_constructors
        Slur(dashed: true),
        // ignore: prefer_const_constructors
        Hairpin(crescendo: true),
        // ignore: prefer_const_constructors
        OctaveLine(OctaveShift.down15),
        // ignore: prefer_const_constructors
        TrillLine(),
        // ignore: prefer_const_constructors
        TempoLine(text: 'poco rit.', factor: 0.9),
        // ignore: prefer_const_constructors
        PedalLine(),
        // ignore: prefer_const_constructors
        Glissando(from: NoteId(1), to: NoteId(2)),
      ];

      for (final (i, kind) in built.indexed) {
        expect(identical(kind, constants[i]), isFalse);
        expect(kind, constants[i]);
        expect(kind.hashCode, constants[i].hashCode);
      }
    });

    test('tells spanner kinds apart by any field or by type', () {
      const pairs = <(SpannerKind, SpannerKind)>[
        (Slur(dashed: true), Slur()),
        (Slur(above: true), Slur()),
        (Slur(above: false), Slur()),
        (Slur(above: true), Slur(above: false)),
        (Hairpin(crescendo: true), Hairpin(crescendo: false)),
        (OctaveLine(OctaveShift.up8), OctaveLine(OctaveShift.down8)),
        (TempoLine.ritardando, TempoLine(text: 'rall.', factor: 0.75)),
        (TempoLine.ritardando, TempoLine(text: 'rit.', factor: 0.5)),
        (TrillLine(), PedalLine()),
        (Slur(), Glissando()),
        (Glissando(from: NoteId(1)), Glissando()),
        (Glissando(to: NoteId(1)), Glissando(to: NoteId(2))),
        (Glissando(from: NoteId(1)), Glissando(to: NoteId(1))),
      ];

      for (final (a, b) in pairs) {
        expect(a, isNot(b));
        expect(b, isNot(a));
      }
    });

    test('reads a glissando that names no notes, as files saved before it '
        'could', () {
      final json = jsonDecode(saved(showcase()));
      put(json, r'$.spanners[7].fromNote', missing);
      put(json, r'$.spanners[7].toNote', missing);

      expect(scoreFromJson(json).spanners[7].kind, const Glissando());
    });

    test('drops a glissando that names a note no voice sounds at its end, '
        'and keeps every other line', () {
      List<SpannerId> read(int from, int to) {
        final json = jsonDecode(saved(showcase()));
        put(json, r'$.spanners[7].fromNote', from);
        put(json, r'$.spanners[7].toNote', to);
        return [for (final spanner in scoreFromJson(json).spanners) spanner.id];
      }

      final all = [for (final spanner in showcase().spanners) spanner.id];
      expect(read(46, 73), all);
      expect(read(42, 72), all, reason: 'voice one sounds note 42 there');
      for (final (from, to) in [(46, 5000), (5000, 72), (33, 72), (46, 46)]) {
        expect(
          read(from, to),
          all.where((id) => id != const SpannerId(87)),
          reason: 'from $from to $to',
        );
      }
    });

    test('refuses a glissando whose end note starts no later than its start '
        'note', () {
      final score = fill(
        fill(blankScore(), 0, [
          chordOf(1, 'D5', value: NoteValue.half),
          chordOf(4, 'G5', value: NoteValue.half),
        ]),
        0,
        [chordOf(2, 'E4'), chordOf(3, 'F4'), rest(7, NoteValue.half)],
        slot: VoiceSlot.two,
      );
      Score glided(int from, int to, Moment first, Moment last) => withSpanner(
        score,
        Glissando(from: NoteId(from), to: NoteId(to)),
        pointAt(score, 0, first),
        pointAt(score, 0, last),
        voice: VoiceSlot.two,
      );

      expect(
        reloaded(glided(30, 40, at(1, 4), at(1, 2))).spanners,
        hasLength(1),
      );
      for (final back in [
        glided(30, 10, at(1, 4), at(3, 8)),
        glided(20, 10, Moment.zero, at(1, 4)),
      ]) {
        expect(
          () => reloaded(back),
          throwsA(
            isA<ScoreFormatException>().having(
              (error) => '$error',
              'message',
              contains('a slur or glissando ends after it starts'),
            ),
          ),
        );
      }
    });

    test('loads without a slur or glissando that names no note and ends on a '
        'note of voice one that has sounded since before it starts, as a file '
        'saved before 0.5.0 can hold', () {
      final score = fill(
        fill(blankScore(), 0, [chordOf(1, 'D5', value: NoteValue.whole)]),
        0,
        [
          Gap(len(1, 8)),
          chordOf(2, 'E4', value: NoteValue.eighth),
          chordOf(3, 'F4'),
          Gap(len(1, 2)),
        ],
        slot: VoiceSlot.two,
      );
      Score lined(SpannerKind kind, Moment last) => withSpanner(
        withSpanner(
          score,
          const Slur(),
          pointAt(score, 0, at(1, 8)),
          pointAt(score, 0, at(1, 4)),
          voice: VoiceSlot.two,
        ),
        kind,
        pointAt(score, 0, at(1, 8)),
        pointAt(score, 0, last),
        voice: VoiceSlot.two,
      );

      for (final kind in const [Glissando(), Slur()]) {
        expect(
          reloaded(lined(kind, at(3, 4))).spanners.map((line) => line.id),
          [const SpannerId(900)],
          reason: '$kind',
        );
      }
    });

    test('loads a slur saved before 0.5.0 on the note of voice one it ended '
        'on, which starts with its first note, where a third voice starts a '
        'note at its end', () {
      const file =
          '{"schema":1,"parts":[{"id":1,"name":"Flute","instrument":{"key":"",'
          '"program":0},"staves":[{"id":2}]}],"measures":[{"id":3,"meter":'
          '"4/4","key":0,"staves":[{"clef":"treble","voices":[{"voice":1,'
          '"items":[{"chord":4,"value":"quarter","notes":[{"id":5,"pitch":'
          '"C5"}]},{"chord":6,"value":"half.","notes":[{"id":7,"pitch":"D5"}]}'
          ']},{"voice":2,"items":[{"gap":"1/4"},{"chord":8,"value":"quarter",'
          '"notes":[{"id":9,"pitch":"F4"}]},{"gap":"1/2"}]},{"voice":3,"items"'
          ':[{"gap":"1/2"},{"chord":10,"value":"quarter","notes":[{"id":11,'
          '"pitch":"G4"}]},{"gap":"1/4"}]}]}]}],"spanners":[{"id":15,"kind":'
          '"slur","staff":2,"voice":2,"from":{"measure":3,"at":"1/4"},"to":'
          '{"measure":3,"at":"1/2"}}]}';

      final score = scoreFromJson(jsonDecode(file) as Map<String, Object?>);

      final slur = score.spanners.single;
      expect(score.anchorOf(slur, last: false)!.event.id, const EventId(8));
      expect(score.anchorOf(slur, last: true)!.event.id, const EventId(6));
    });

    test('loads a glissando saved before 0.5.0 that names no note on the '
        'note a third voice starts at its end, where the note of voice one '
        'there starts with its first note', () {
      const file =
          '{"schema":1,"parts":[{"id":1,"name":"Flute","instrument":{"key":"",'
          '"program":0},"staves":[{"id":2}]}],"measures":[{"id":3,"meter":'
          '"4/4","key":0,"staves":[{"clef":"treble","voices":[{"voice":1,'
          '"items":[{"chord":4,"value":"quarter","notes":[{"id":5,"pitch":'
          '"C5"}]},{"chord":6,"value":"half.","notes":[{"id":7,"pitch":"D5"}]}'
          ']},{"voice":2,"items":[{"gap":"1/4"},{"chord":8,"value":"quarter",'
          '"notes":[{"id":9,"pitch":"F4"}]},{"gap":"1/2"}]},{"voice":3,"items"'
          ':[{"gap":"1/2"},{"chord":10,"value":"quarter","notes":[{"id":11,'
          '"pitch":"G4"}]},{"gap":"1/4"}]}]}]}],"spanners":[{"id":15,"kind":'
          '"glissando","staff":2,"voice":2,"from":{"measure":3,"at":"1/4"},'
          '"to":{"measure":3,"at":"1/2"}}]}';

      final score = scoreFromJson(jsonDecode(file) as Map<String, Object?>);

      expect(score.spanners, hasLength(1));
      final line = score.spanners.single;
      expect(score.anchorOf(line, last: false)!.event.id, const EventId(8));
      expect(score.anchorOf(line, last: true)!.event.id, const EventId(10));
    });

    test('an edit mints no id a glissando names', () {
      final score = showcase();
      final line = score.spanners[7];
      final session = EditSession.start(
        score.copyWith(
          spanners: score.spanners.replaceAt(
            7,
            Spanner(
              id: line.id,
              kind: const Glissando(from: NoteId(46), to: NoteId(5000)),
              staff: line.staff,
              voice: line.voice,
              first: line.first,
              last: line.last,
            ),
          ),
        ),
      );

      final next = applied(
        session.run(
          AddSpanner(
            kind: const PedalLine(),
            staff: session.score.staves.first.id,
            first: session.score.spanners[7].first,
            last: session.score.spanners[7].first,
          ),
        ),
      );

      expect(next.score.spanners.last.id.value, greaterThan(5000));
    });

    test('fills meter, key and clef into bars that leave them out', () {
      final loaded = reloaded(showcase());

      expect(
        [for (final c in loaded.measures) '${c.meter} ${c.meter.symbol.name}'],
        ['4/4 common', '4/4 common', '6/8 numeric', '3+2+2/8 numeric'],
      );
      expect(
        [for (final c in loaded.measures) '${c.key} ${c.key.mode.name}'],
        ['2# major', '2# major', '3b minor', '3b minor'],
      );
      expect(
        [for (final c in loaded.measures) c.staves.first.clef],
        [Clef.treble, Clef.treble, Clef.alto, Clef.treble],
      );
    });

    test('leaves out every value at its default', () {
      expect(scoreToJson(plain()), {
        'schema': 1,
        'parts': [
          {
            'id': 1,
            'name': 'Flute',
            'instrument': {'key': 'flute', 'program': 73},
            'staves': [
              {'id': 2},
            ],
          },
        ],
        'measures': [
          {
            'id': 3,
            'meter': '4/4',
            'key': 0,
            'staves': [
              {
                'clef': 'treble',
                'directions': [
                  {'at': '0', 'chord': 'C'},
                ],
                'voices': [
                  {
                    'voice': 1,
                    'items': [
                      {'measureRest': 4},
                    ],
                  },
                ],
              },
            ],
          },
          {
            'id': 5,
            'navigation': [
              {'jump': 'start'},
            ],
            'staves': [
              {
                'voices': [
                  {
                    'voice': 1,
                    'items': [
                      {'measureRest': 6},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      expect(saved(reloaded(plain())), saved(plain()));
    });

    test('writes single-note dynamics only where the program does not '
        'imply it', () {
      Instrument reloadedAs(Instrument instrument) => reloaded(
        blankScore(
          parts: [PartTemplate(name: 'Part', instrument: instrument)],
        ),
      ).parts.single.instrument;
      Object? written(Instrument instrument) =>
          (scoreToJson(
                    blankScore(
                      parts: [
                        PartTemplate(name: 'Part', instrument: instrument),
                      ],
                    ),
                  )['parts']!
                  as List)
              .cast<Map<String, Object?>>()
              .single['instrument'];

      const drone = Instrument(
        key: 'drone',
        program: 0,
        singleNoteDynamics: true,
      );
      const plucked = Instrument(
        key: 'plucked',
        program: 40,
        singleNoteDynamics: false,
      );
      const violin = Instrument(
        key: 'violin',
        program: 40,
        singleNoteDynamics: true,
      );

      expect(written(drone), containsPair('singleNoteDynamics', true));
      expect(written(plucked), containsPair('singleNoteDynamics', false));
      expect(written(violin), isNot(contains('singleNoteDynamics')));
      expect(reloadedAs(drone).singleNoteDynamics, isTrue);
      expect(reloadedAs(plucked).singleNoteDynamics, isFalse);
      expect(reloadedAs(violin).singleNoteDynamics, isTrue);
    });

    test('reads values at the ends of their ranges', () {
      Object? json = jsonDecode(golden.readAsStringSync());
      for (final (path, value) in [
        (r'$.parts[0].instrument.program', 127),
        (r'$.parts[2].instrument.bank', 0),
        (r'$.measures[0].key', 7),
        (r'$.measures[2].key', -7),
        (r'$.measures[1].repeatEnd', 2),
        (r'$.measures[0].tempos[0].beat', 'quarter...'),
        ('$chord0.tremolo', 4),
        ('$chord0.notes[0].fingering', 0),
        ('$chord0.notes[0].id', 11),
        (r'$.spanners[0].id', 10),
      ]) {
        json = put(json, path, value);
      }
      final loaded = scoreFromJson(json);
      final chord =
          loaded.measures[0].staves[0].voices[0].items[0] as ChordEvent;
      final note = chord.notes[0] as PitchedNote;

      expect(loaded.parts[0].instrument.program, 127);
      expect(loaded.parts[2].instrument.bank, 0);
      expect([for (final c in loaded.measures) c.key.fifths], [7, 7, -7, -7]);
      expect(loaded.measures[1].repeatEnd?.times, 2);
      expect(
        loaded.measures[0].tempos[0].tempo.beat,
        const NoteValue(DurationBase.quarter, dots: 3),
      );
      expect(chord.tremolo, 4);
      expect((note.id, note.fingering), (const NoteId(11), 0));
      expect(loaded.spanners[0].id, const SpannerId(10));
    });

    test('reads every meter it writes, however many beats in a group', () {
      for (final meter in [
        Meter.simple(1000, 128),
        Meter.simple(2048, 32),
        const Meter([999, 1], 128),
        const Meter([1000, 24], 16),
        Meter.simple(8192, 128),
      ]) {
        final score = blankScore(bars: 1, meter: meter);
        final loaded = reloaded(score).measures.single.meter;

        expect(loaded.groups, meter.groups);
        expect(loaded.unit, meter.unit);
      }
    });

    test('round-trips every score the edits make', () {
      for (final seed in [1, 2, 3]) {
        final random = Random(seed);
        var score = blankScore(parts: const [morinKhuur, clarinet], bars: 4);
        for (var step = 0; step < 100; step++) {
          score = randomEditOrMore(score, random);
          final loaded = reloaded(score);
          final where = 'seed $seed, step $step';

          expect(saved(loaded), saved(score), reason: where);
          expect(views(loaded), views(score), reason: where);
        }
      }
    });

    group('refuses a broken file at its path', () {
      for (final (:set, :at, :rule) in broken) {
        test('$at: $rule', () {
          Object? json = jsonDecode(jsonEncode(scoreToJson(showcase())));
          for (final MapEntry(key: path, :value) in set.entries) {
            json = put(json, path, value);
          }

          expect(
            () => scoreFromJson(json),
            throwsA(
              isA<ScoreFormatException>()
                  .having((e) => e.path, 'path', at)
                  .having((e) => e.message, 'message', rule),
            ),
          );
        });
      }
    });
  });
}
