import 'dart:convert';

import 'package:khuur_score_model/khuur_score_model.dart';
import 'package:test/test.dart';

import 'support.dart';

const _ours =
    '<identification><encoding><software>khuur_sheet_music</software>'
    '</encoding></identification>';

/// A one-bar flute part of three quarters and a rest, with a slur from the
/// first note to the third whose start carries [attributes].
String slurred(String attributes, {String identification = ''}) {
  String note(String step, [String notations = '']) =>
      '<note><pitch><step>$step</step><octave>5</octave></pitch>'
      '<duration>1</duration><type>quarter</type>$notations</note>';
  return '<?xml version="1.0" encoding="UTF-8"?>'
      '<score-partwise version="4.0">$identification'
      '<part-list><score-part id="P1"><part-name>Flute</part-name>'
      '</score-part></part-list><part id="P1"><measure number="1">'
      '<attributes><divisions>1</divisions><key><fifths>0</fifths></key>'
      '<time><beats>4</beats><beat-type>4</beat-type></time>'
      '<clef><sign>G</sign><line>2</line></clef></attributes>'
      '${note('C', '<notations><slur type="start"$attributes/></notations>')}'
      '${note('E')}'
      '${note('D', '<notations><slur type="stop"/></notations>')}'
      '<note><rest/><duration>1</duration><type>quarter</type></note>'
      '</measure></part></score-partwise>';
}

Map<String, Object?> _json(Score score) =>
    jsonDecode(jsonEncode(scoreToJson(score))) as Map<String, Object?>;

/// The only spanner of [score] as its JSON file holds it, without its id,
/// which import gives anew.
Map<String, Object?> slurJson(Score score) =>
    ((_json(score)['spanners']! as List).single as Map<String, Object?>)
      ..remove('id');

/// [score] with the side of its only slur set as a JSON file sets it.
Score sided(Score score, {required bool above}) {
  final json = _json(score);
  ((json['spanners']! as List).single as Map<String, Object?>)['above'] = above;
  return scoreFromJson(json);
}

/// The `<slur>` start that the export of [score] writes.
String startOf(Score score) =>
    RegExp('<slur type="start"[^>]*>').firstMatch(scoreToMusicXml(score))![0]!;

/// Voice one with two halves, and voice two silent under the first and
/// with two quarters under the second.
Score twoVoices() {
  final bar = fill(blankScore(bars: 1), 0, [
    chordOf(1, 'C5', value: NoteValue.half),
    chordOf(2, 'D5', value: NoteValue.half),
  ]);
  return fill(bar, 0, slot: VoiceSlot.two, [
    Gap(len(1, 2)),
    chordOf(3, 'E4'),
    chordOf(4, 'F4'),
  ]);
}

/// [twoVoices] with a slur of the second voice that starts where that voice
/// is silent, on the note of voice one.
Score silentStart() {
  final bar = twoVoices();
  return withSlur(
    bar,
    pointAt(bar, 0, Moment.zero),
    pointAt(bar, 0, at(1, 2)),
    voice: VoiceSlot.two,
  );
}

void main() {
  group('JSON', () {
    for (final above in [true, false]) {
      test('keeps a slur ${above ? 'above' : 'below'} through a save and a '
          'load', () {
        final score = sided(scoreFromMusicXml(slurred('')), above: above);

        expect(slurJson(score)['above'], above);
        expect(_json(reloaded(score)), _json(score));
      });
    }

    test('reads a slur without a side as one whose side layout decides, and '
        'saves it without one', () {
      final score = scoreFromMusicXml(slurred(''));

      expect(slurJson(score).containsKey('above'), isFalse);
      expect(_json(reloaded(score)), _json(score));
    });

    test('refuses a side that is not true or false', () {
      final json = _json(scoreFromMusicXml(slurred('')));
      ((json['spanners']! as List).single as Map<String, Object?>)['above'] =
          'below';

      expect(() => scoreFromJson(json), throwsA(isA<ScoreFormatException>()));
    });
  });

  group('MusicXML import', () {
    for (final (attributes, above) in [
      (' orientation="under" placement="below"', false),
      (' orientation="over" placement="above"', true),
      (' orientation="under"', false),
      (' orientation="over"', true),
    ]) {
      test('reads a slur start with$attributes from another app as a slur '
          '${above ? 'above' : 'below'}', () {
        final score = scoreFromMusicXml(slurred(attributes));

        expect(slurJson(score)['above'], above);
      });
    }

    for (final placement in ['above', 'below']) {
      test('reads a slur start with only placement="$placement" from '
          'another app as a slur whose side layout decides, since MuseScore '
          'before 4.2 writes one on every slur', () {
        final score = scoreFromMusicXml(slurred(' placement="$placement"'));

        expect(slurJson(score).containsKey('above'), isFalse);
      });
    }

    test('reads a slur start with neither attribute as a slur whose side '
        'layout decides', () {
      final score = scoreFromMusicXml(slurred(''));

      expect(slurJson(score).containsKey('above'), isFalse);
    });

    test('reads a placement alone in a file this library wrote as the mark '
        "of the stop's voice and not as a side, as 0.7.0 wrote it", () {
      final score = scoreFromMusicXml(
        slurred(' placement="below"', identification: _ours),
      );

      expect(slurJson(score).containsKey('above'), isFalse);
    });
  });

  group('MusicXML export', () {
    test('writes a slur with a side as both attributes, as MuseScore 4.2 '
        'writes a forced direction', () {
      final score = scoreFromMusicXml(slurred(''));

      expect(
        startOf(sided(score, above: false)),
        '<slur type="start" number="1" placement="below" '
        'orientation="under"/>',
      );
      expect(
        startOf(sided(score, above: true)),
        '<slur type="start" number="1" placement="above" orientation="over"/>',
      );
    });

    test('writes a slur without a side with neither attribute', () {
      expect(
        startOf(scoreFromMusicXml(slurred(''))),
        '<slur type="start" number="1"/>',
      );
    });

    for (final above in [true, false]) {
      test('reads back a slur ${above ? 'above' : 'below'} equal to the one '
          'it wrote', () {
        final score = sided(scoreFromMusicXml(slurred('')), above: above);
        final back = scoreFromMusicXml(scoreToMusicXml(score));

        expect(slurJson(back), slurJson(score));
        expect(scoreToMusicXml(back), scoreToMusicXml(score));
      });
    }

    test('reads back a slur without a side without one, where its start '
        "carries a placement to mark its stop's voice", () {
      final score = silentStart();
      final back = scoreFromMusicXml(scoreToMusicXml(score));

      expect(
        startOf(score),
        '<slur type="start" number="1" placement="below"/>',
      );
      expect(slurJson(back), slurJson(score));
      expect(slurJson(back).containsKey('above'), isFalse);
      expect(slurJson(back)['voice'], 2);
    });

    for (final above in [true, false]) {
      test('reads back a slur ${above ? 'above' : 'below'} whose start is on '
          "another voice's note in its own voice and on its side", () {
        final score = sided(silentStart(), above: above);
        final back = scoreFromMusicXml(scoreToMusicXml(score));

        expect(
          startOf(score),
          '<slur type="start" number="1" '
          'orientation="${above ? 'over' : 'under'}"/>',
        );
        expect(slurJson(back), slurJson(score));
        expect(slurJson(back)['above'], above);
        expect(slurJson(back)['voice'], 2);
      });
    }

    test('reads back a slur of voice one below that ends on a note of the '
        'second voice in voice one', () {
      final bar = twoVoices();
      final score = sided(
        withSpanner(
          bar,
          const Slur(endVoice: VoiceSlot.two),
          pointAt(bar, 0, Moment.zero),
          pointAt(bar, 0, at(1, 2)),
          voice: VoiceSlot.one,
        ),
        above: false,
      );
      final back = scoreFromMusicXml(scoreToMusicXml(score));

      expect(slurJson(back), slurJson(score));
      expect(slurJson(back)['above'], isFalse);
      expect(slurJson(back)['voice'], 1);
    });
  });

  group('edits', () {
    test('an edit that stores the ends of a slur keeps its side', () {
      final bar = fill(blankScore(bars: 1), 0, [
        chordOf(1, 'C5', value: NoteValue.half),
        chordOf(2, 'D5', value: NoteValue.half),
      ]);
      final score = sided(
        withSlur(
          bar,
          pointAt(bar, 0, Moment.zero),
          pointAt(bar, 0, at(3, 4)),
          voice: VoiceSlot.one,
        ),
        above: false,
      );
      final session = EditSession.start(score);

      final edited = applied(
        session.run(
          Transpose(
            RangeSelection(
              from: pointAt(score, 0, Moment.zero),
              to: pointAt(score, 0, at(3, 4)),
              top: score.staves.first.id,
              bottom: score.staves.first.id,
            ),
            const Transposition.interval(Interval.majorSecond),
          ),
        ),
      ).score;

      expect(slurJson(edited)['to'], isNot(slurJson(score)['to']));
      expect(slurJson(edited)['above'], isFalse);
    });
  });
}
