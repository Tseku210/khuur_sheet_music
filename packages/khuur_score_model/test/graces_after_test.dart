import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:test/test.dart';

import 'support.dart';

GraceChord grace(int id, String pitch, {NoteValue value = sixteenth}) =>
    GraceChord(
      id: EventId(id),
      kind: GraceKind.appoggiatura,
      value: value,
      notes: Seq([PitchedNote(id: NoteId(id * 10), pitch: Pitch.parse(pitch))]),
    );

const NoteValue sixteenth = NoteValue.sixteenth;
const NoteValue half = NoteValue.half;

/// The pitches of [graces], each chord's joined.
String pitches(Iterable<GraceChord> graces) => [
  for (final grace in graces)
    grace.notes.map((note) => (note as PitchedNote).pitch).join('+'),
].join(' ');

Iterable<ChordEvent> chordsOf(Score score) => [
  for (final measure in score.measures)
    for (final item in measure.staves.first.voice(VoiceSlot.one)!.items)
      if (item is ChordEvent) item,
];

/// Each chord of [score] with the graces before and after it.
List<(String, String, String)> graced(Score score) => [
  for (final chord in chordsOf(score))
    (
      pitches(chord.graces),
      chord.notes.map((note) => (note as PitchedNote).pitch).join('+'),
      pitches(chord.gracesAfter),
    ),
];

/// The start in milliseconds, the MIDI key and the event of each note.
List<(int, int, int)> played(Score score) => [
  for (final note
      in PlaybackCompiler().compile(score).notesBetween(0, double.infinity))
    ((note.start * 1000).round(), note.key, note.source.id.value),
];

/// A bar of the notes [body] in 4/4, a quarter as 4 divisions.
String file(String body) =>
    '<score-partwise version="4.0"><part-list><score-part id="P1">'
    '<part-name>P</part-name></score-part></part-list><part id="P1">'
    '<measure number="1"><attributes><divisions>4</divisions>'
    '<key><fifths>0</fifths></key><time><beats>4</beats>'
    '<beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef>'
    '</attributes>$body</measure></part></score-partwise>';

String written(String step, [String notations = '']) =>
    '<note><pitch><step>$step</step><octave>5</octave></pitch>'
    '<duration>8</duration><type>half</type>'
    '${notations.isEmpty ? '' : '<notations>$notations</notations>'}</note>';

String graceNote(String step, [String notations = '']) =>
    '<note><grace/><pitch><step>$step</step><octave>5</octave></pitch>'
    '<type>16th</type>'
    '${notations.isEmpty ? '' : '<notations>$notations</notations>'}</note>';

const slurStart = '<slur type="start" number="1"/>';
const slurStop = '<slur type="stop" number="1"/>';
const halfRest = '<note><rest/><duration>8</duration><type>half</type></note>';

void main() {
  EditSession twoHalves({
    List<GraceChord> graces = const [],
    List<GraceChord> after = const [],
    List<GraceChord> next = const [],
  }) => sessionWith([
    [
      chordOf(1, 'C5', value: half, graces: graces, gracesAfter: after),
      chordOf(2, 'E5', value: half, graces: next),
    ],
  ]);

  group('edits', () {
    test('AddGrace adds after the chord, last, and leaves those before', () {
      final session = twoHalves(graces: [grace(5, 'B4')]);
      final ref = eventRef(session, 1);
      AddGrace add(String pitch) => AddGrace(
        event: ref,
        tone: Pitch.parse(pitch),
        side: GraceSide.after,
      );

      final next = applied(applied(session.run(add('B4'))).run(add('C5')));

      expect(graced(next.score).first, ('B4', 'C5', 'B4 C5'));
    });

    test('RemoveGraces takes one side off, or both', () {
      final session = twoHalves(
        graces: [grace(5, 'B4')],
        after: [grace(6, 'D5')],
      );
      final ref = eventRef(session, 1);
      (String, String) left(GraceSide? side) {
        final next = applied(session.run(RemoveGraces(ref, side: side)));
        final (before, _, after) = graced(next.score).first;
        return (before, after);
      }

      expect(left(GraceSide.before), ('', 'D5'));
      expect(left(GraceSide.after), ('B4', ''));
      expect(left(null), ('', ''));
    });

    test('a chord split across a barline keeps them on its last piece', () {
      final session = sessionWith([
        [
          rest(9, const NoteValue(DurationBase.half, dots: 1)),
          chordOf(
            1,
            'C5',
            graces: [grace(5, 'B4')],
            gracesAfter: [grace(6, 'D5')],
          ),
        ],
        [rest(10, NoteValue.whole)],
      ]);

      final next = applied(
        session.run(SetValue(eventRef(session, 1), half)),
      );

      expect(graced(next.score), [
        ('B4', 'C5', ''),
        ('', 'C5', 'D5'),
      ]);
    });

    test('a transposition moves them', () {
      final session = twoHalves(after: [grace(6, 'D5')]);
      final next = applied(
        session.run(
          Transpose(
            Selection.event(eventRef(session, 1)),
            const Transposition.diatonic(1),
          ),
        ),
      );

      expect(graced(next.score).first, ('', 'D5', 'E5'));
    });
  });

  test('an accidental after a chord follows the chord it holds from', () {
    final score = twoHalves(after: [grace(6, 'C#5')]).score;
    final printed = score
        .measureView(score.measures.first.id)
        .staves
        .single
        .accidentals;

    expect(printed.keys, [const NoteId(60)]);
  });

  test('JSON keeps them, and writes no key without them', () {
    final score = twoHalves(after: [grace(6, 'D5'), grace(7, 'B4')]).score;

    expect(graced(scoreFromJson(scoreToJson(score))), graced(score));
    expect('${scoreToJson(twoHalves().score)}', isNot(contains('gracesAfter')));
  });

  group('playback', () {
    test('they end the chord, a 64th each, and the next chord is on time', () {
      final plain = played(twoHalves().score);
      final next = plain[1].$1;
      final sixtyFourth = next / 32;
      final notes = played(
        twoHalves(after: [grace(6, 'D5'), grace(7, 'B4')]).score,
      );

      expect(notes.map((note) => (note.$2, note.$3)), [
        (72, 1),
        (74, 6),
        (71, 7),
        (76, 2),
      ]);
      expect(notes[1].$1, closeTo(next - 2 * sixtyFourth, 1));
      expect(notes[2].$1, closeTo(next - sixtyFourth, 1));
      expect(notes[3].$1, next);
    });

    test('a trill ends with them and not with the graces of the next', () {
      final session = twoHalves(
        after: [grace(6, 'B4'), grace(7, 'C5')],
        next: [grace(8, 'D5'), grace(9, 'F5')],
      );
      final trilled = applied(
        session.run(SetOrnament(eventRef(session, 1), Ornament.trill)),
      );

      expect(
        [
          for (final (_, _, id) in played(trilled.score))
            if (id != 1) id,
        ],
        [6, 7, 8, 9, 2],
      );
    });
  });

  group('MusicXML', () {
    test('export and import keep each side', () {
      final score = twoHalves(
        graces: [grace(5, 'B4')],
        after: [grace(6, 'D5'), grace(7, 'B4')],
        next: [grace(8, 'D5')],
      ).score;
      final back = scoreFromMusicXml(scoreToMusicXml(score));

      expect(graced(back), graced(score));
      expect(back.spanners, isEmpty);
    });

    test('graces up to a slur stop end the chord the slur is from', () {
      final score = scoreFromMusicXml(
        file(
          written('C', slurStart) +
              graceNote('D') +
              graceNote('B', slurStop) +
              graceNote('F') +
              written('E'),
        ),
      );

      expect(graced(score), [
        ('', 'C5', 'D5 B5'),
        ('F5', 'E5', ''),
      ]);
      expect(score.spanners, isEmpty);
    });

    test('a grace that ends a slur from an earlier chord, or another slur than '
        'the one its chord starts, leads into the next chord', () {
      String quarter(String step, [String notations = '']) => written(
        step,
        notations,
      ).replaceAll('<duration>8', '<duration>4').replaceAll('half', 'quarter');
      const otherStart = '<slur type="start" number="2"/>';
      for (final notations in ['', otherStart]) {
        final score = scoreFromMusicXml(
          file(
            quarter('C', slurStart) +
                quarter('D', notations) +
                graceNote('F', slurStop) +
                quarter('E'),
          ),
        );

        expect(graced(score).take(3), [
          ('', 'C5', ''),
          ('', 'D5', ''),
          ('F5', 'E5', ''),
        ]);
      }
    });

    test('graces with a slur of their own lead into the next chord', () {
      final score = scoreFromMusicXml(
        file(
          written('C') +
              graceNote('D', slurStart) +
              graceNote('B', slurStop) +
              written('E'),
        ),
      );

      expect(graced(score).last, ('D5 B5', 'E5', ''));
    });

    test('graces before a rest or the end of the bar end the chord before '
        'them', () {
      final rested = scoreFromMusicXml(
        file(written('C') + graceNote('D') + halfRest),
      );
      final last = scoreFromMusicXml(
        file(halfRest + written('C') + graceNote('D')),
      );

      expect(graced(rested), [
        ('', 'C5', 'D5'),
      ]);
      expect(graced(last), [
        ('', 'C5', 'D5'),
      ]);
    });
  });
}
