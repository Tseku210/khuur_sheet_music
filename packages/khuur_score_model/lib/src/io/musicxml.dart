/// MusicXML 4.0 export, as a `score-partwise` document.
///
/// Each part is written bar by bar. Inside a bar, each staff is written
/// voice by voice, with `<backup>` to the bar start before each voice and a
/// secondary voice's [Gap]s as `<forward>`. Directions, chord symbols and
/// mid-bar clef changes go in voice one's stream at their times, reached
/// with `<forward>` and `<backup>` when they fall inside a note. A staff
/// whose bar holds a glissando that this order would stop before it starts
/// is written in time order instead, event by event.
///
/// Pitches are written as the part reads them, so a transposing part
/// carries `<transpose>`. Accidentals, ties, beams and tuplet brackets come
/// from the measure views, as layout draws them. Tempo, rehearsal and
/// navigation marks are written once, on the top staff of the first shown
/// part. A jump whose words say another ending than its own writes its
/// standard words beside them, unprinted. A hidden part is kept, with its
/// staves marked unprinted.
///
/// A slur or trill line is written on the first note of the event at each
/// end, and a glissando on the note each end names, in that note's voice. A
/// glissando from a note to a rest is numbered above the part's glissandi
/// of any other shape. It is left out when that passes MusicXML's limit of
/// 16, or when its first note has a let-ring tie. A slur that starts where its own voice is silent and stops in that
/// voice has its start on another voice's event, with a placement and no
/// orientation. A hairpin, octave line, pedal line or tempo line is a
/// direction at its first point and a stop after the event its last point
/// falls in. Numbers are reused once a spanner of the same element in the
/// part has stopped.
///
/// A string instrument's open strings are its staves' tunings.
///
/// A bar under a measure-repeat sign is written with the notes of the bar
/// it plays, as MusicXML asks, beamed as there. Ties, accidentals and
/// tuplets are resolved where the copy stands. The copy leaves out what
/// belongs to the events it copies: their lyrics, and the slurs and other
/// spanners on them. A spanner whose end the score puts in the covered bar
/// ends on the copy.
///
/// Some of the model has no MusicXML home and is left out: an instrument's
/// key, range and clef, a tempo line's factor, and a
/// [SignatureDisplay.noCourtesy]. An [AccidentalRequest.never] is kept. The
/// file declares that it writes every accidental, and the note has none.
library;

import 'dart:math';

import 'package:xml/xml.dart';

import '../events.dart';
import '../measure.dart';
import '../measure_repeats.dart';
import '../pitch.dart';
import '../refs.dart';
import '../score.dart';
import '../score_ids.dart';
import '../seq.dart';
import '../spanner_ends.dart';
import '../stable_sort.dart';
import '../time.dart';
import '../views.dart';
import 'musicxml_names.dart';

/// [score] as a MusicXML 4.0 partwise document.
String scoreToMusicXml(Score score) {
  final root = _Export(score).document();
  final text = root.toXmlString(
    pretty: true,
    indent: '  ',
    preserveWhitespace: (node) =>
        node is XmlElement && node.children.every((child) => child is XmlText),
  );
  return '$_prologue$text\n';
}

const _prologue =
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<!DOCTYPE score-partwise PUBLIC '
    '"-//Recordare//DTD MusicXML 4.0 Partwise//EN" '
    '"http://www.musicxml.org/dtds/partwise.dtd">\n';

/// The highest number MusicXML gives a spanner. MuseScore 4 indexes its open
/// glissandi by number without a bounds check.
const _highestNumber = 16;

/// Whether [line] is a glissando from a note to a rest, whose stop MuseScore
/// 4 does not read.
bool _staysOpen(_Ends line) =>
    line.spanner.kind is Glissando &&
    line.fromNote != null &&
    line.toNote == null;

/// A spanner end: its bar, its time there, and the stream it is written in
/// within the bar's part, staff by staff and voice by voice.
typedef _At = ({int bar, int stream, Moment at});

int _compare(_At a, _At b) =>
    a.bar != b.bar ? a.bar - b.bar : a.at.compareTo(b.at);

bool _beforeByVoice(_At a, _At b) => a.bar != b.bar
    ? a.bar < b.bar
    : a.stream != b.stream
    ? a.stream < b.stream
    : a.at < b.at;

_At _firstByVoice(_Ends line) =>
    _beforeByVoice(line.stop, line.start) ? line.stop : line.start;

_At _lastByVoice(_Ends line) =>
    _beforeByVoice(line.stop, line.start) ? line.start : line.stop;

/// Where a spanner's ends are written. A spanner written on notes has the
/// events that carry its ends in `from` and `to`; a direction spanner has
/// neither. A glissando end on a chord also has the note that carries it,
/// and every other end is written on its event's first note.
typedef _Ends = ({
  Spanner spanner,
  _At start,
  _At stop,
  EventId? from,
  EventId? to,
  NoteId? fromNote,
  NoteId? toNote,
});

final class _Export {
  _Export(this.score)
    : shown = score.copyWith(
        parts: Seq([
          for (final part in score.parts) part.copyWith(hidden: false),
        ]),
      );

  final Score score;

  /// [score] with every part shown, so the views hold every staff.
  final Score shown;

  /// [shown] with each staff under a standing measure-repeat sign holding a
  /// copy of the voices of the bar it plays, so the views write its notes,
  /// and those copies by bar and staff.
  late final ({Score score, Map<(int, StaffId), PlayedCopy> copies}) _written =
      _withCopies();

  Score get written => _written.score;

  late final List<MeasureView> views = [
    for (final column in written.measures) written.measureView(column.id),
  ];

  /// The notes written with a let-ring tie.
  late final Set<NoteId> _letRing = {
    for (final view in views)
      for (final staff in view.staves)
        for (final tie in staff.ties)
          if (tie.to == null) tie.from,
  };

  /// The spanners that can be written. MuseScore 4 clears a glissando left
  /// with no end after import, except on a note with a let-ring tie, and its
  /// MIDI render reads the end of a portamento line without a check.
  late final List<_Ends> _lines = [
    for (final spanner in score.spanners)
      if (_endsOf(spanner) case final line
          when !_staysOpen(line) || !_letRing.contains(line.fromNote))
        line,
  ];

  /// The spanners written. A line from a note to a rest that [numbers] puts
  /// past [_highestNumber] is not.
  late final List<_Ends> ends = [
    for (final line in _lines)
      if (!_staysOpen(line) || numbers[line.spanner.id]! <= _highestNumber)
        line,
  ];

  /// The notes a glissando end is written on.
  late final Set<NoteId> glided = {
    for (final line in ends) ...[?line.fromNote, ?line.toNote],
  };
  late final Map<SpannerId, int> numbers = _numbers();

  /// The ends of [ends] written on notes, by the event that carries them, in
  /// the order of [ends] with each spanner's start before its stop.
  late final Map<EventId, List<(_Ends, bool)>> _endsOnEvents = () {
    final byEvent = <EventId, List<(_Ends, bool)>>{};
    for (final line in ends) {
      if (line.from case final from?) {
        (byEvent[from] ??= []).add((line, true));
      }
      if (line.to case final to?) {
        (byEvent[to] ??= []).add((line, false));
      }
    }
    return byEvent;
  }();

  /// The lines of [ends] written as directions, by the bar and staff of
  /// their stop, in the order of [ends].
  late final Map<(int, StaffId), List<_Ends>> _stopsIn = _directionLines(
    (line) => line.stop.bar,
  );

  /// The same lines by the bar and staff of their start.
  late final Map<(int, StaffId), List<_Ends>> _startsIn = _directionLines(
    (line) => line.start.bar,
  );

  Map<(int, StaffId), List<_Ends>> _directionLines(int Function(_Ends) barOf) {
    final byPlace = <(int, StaffId), List<_Ends>>{};
    for (final line in ends) {
      if (line.from == null) {
        (byPlace[(barOf(line), line.spanner.staff)] ??= []).add(line);
      }
    }
    return byPlace;
  }

  /// The bars and staves written in time order, because MuseScore 4 ignores
  /// a glissando stop with nothing open.
  late final Set<(int, StaffId)> inTimeOrder = {
    for (final line in ends)
      if (line.fromNote != null &&
          line.toNote != null &&
          line.start.at < line.stop.at &&
          _beforeByVoice(line.stop, line.start))
        (line.start.bar, line.spanner.staff),
  };

  /// The slurs whose start is on an event of another voice, each with the
  /// side its voice curves on. MuseScore 4 reads a slur in the voice of its
  /// start, so the start of one without a side of its own says that side.
  /// MuseScore draws the slur there when it imports layout, and import here
  /// reads the slur in the voice of its stop ([_slurSide]).
  late final Map<SpannerId, String> silentStarts = {
    for (final spanner in score.spanners)
      if (spanner.kind is Slur)
        if (spanner.voice case final voice? when voice != VoiceSlot.one)
          if (written.anchorOf(spanner, last: false)?.voice != voice &&
              written.anchorOf(spanner, last: true)?.voice == voice)
            spanner.id: voice.stemsUp ? 'above' : 'below',
  };

  /// Divisions of a quarter note that make every time and length a whole
  /// number.
  late final int divisions = _divisions();

  /// Notes a tie lands on.
  late final Set<NoteId> tieStops = {
    for (final view in views)
      for (final staff in view.staves)
        for (final tie in staff.ties) ?tie.to?.note,
  };

  /// The part that carries tempo, rehearsal and navigation marks.
  late final PartId marksPart =
      (score.parts.where((part) => !part.hidden).firstOrNull ??
              score.parts.first)
          .id;

  XmlElement document() {
    final meta = score.meta;
    return _el(
      'score-partwise',
      [
        if (meta.title.isNotEmpty)
          _el('work', [_text('work-title', meta.title)]),
        _el('identification', [
          if (meta.composer.isNotEmpty)
            _text('creator', meta.composer, {'type': 'composer'}),
          if (meta.lyricist.isNotEmpty)
            _text('creator', meta.lyricist, {'type': 'lyricist'}),
          if (meta.copyright.isNotEmpty) _text('rights', meta.copyright),
          _el('encoding', [
            _text('software', softwareName),
            _el('supports', const [], {'element': 'accidental', 'type': 'yes'}),
            _el('supports', const [], {'element': 'beam', 'type': 'yes'}),
            _el('supports', const [], letRingSupport),
            for (final attribute in ['new-page', 'new-system'])
              _el('supports', const [], {
                'element': 'print',
                'attribute': attribute,
                'type': 'yes',
                'value': 'yes',
              }),
          ]),
        ]),
        if (meta.subtitle.isNotEmpty)
          _el(
            'credit',
            [
              _text('credit-type', 'subtitle'),
              _text('credit-words', meta.subtitle),
            ],
            {'page': '1'},
          ),
        _el('part-list', [
          for (final (p, part) in score.parts.indexed) _scorePart(part, _id(p)),
        ]),
        for (final p in Iterable<int>.generate(score.parts.length))
          _el(
            'part',
            [
              for (final bar in Iterable<int>.generate(views.length))
                _measure(p, bar),
            ],
            {'id': _id(p)},
          ),
      ],
      {'version': '4.0'},
    );
  }

  static String _id(int part) => 'P${part + 1}';

  XmlElement _scorePart(Part part, String id) {
    final instrument = part.instrument;
    final sounds = instrument.isPercussion
        ? [for (final drum in instrument.drums) (drum.name, drum.midiKey)]
        : [(part.name, null)];
    return _el(
      'score-part',
      [
        _text('part-name', part.name),
        if (part.shortName.isNotEmpty)
          _text('part-abbreviation', part.shortName),
        for (final (i, (name, _)) in sounds.indexed)
          _el(
            'score-instrument',
            [
              _text('instrument-name', name),
            ],
            {'id': '$id-I${i + 1}'},
          ),
        for (final (i, (_, key)) in sounds.indexed)
          _el(
            'midi-instrument',
            [
              if (key != null) _text('midi-channel', '10'),
              if (instrument.bank != 0)
                _text('midi-bank', '${instrument.bank + 1}'),
              _text('midi-program', '${instrument.program + 1}'),
              if (key != null) _text('midi-unpitched', '${key + 1}'),
            ],
            {'id': '$id-I${i + 1}'},
          ),
      ],
      {'id': id},
    );
  }

  /// [shown] with every staff that plays another bar holding a copy of
  /// that bar's voices, with new ids and no lyrics, and its own clef and
  /// directions. The copy has no sign, which a bar holding notes may not
  /// have, so the signs are read from [score]. A bar that plays a
  /// whole-bar rest keeps its own.
  ({Score score, Map<(int, StaffId), PlayedCopy> copies}) _withCopies() {
    final measures = shown.measures;
    var next = largestId(score);
    int mint() => ++next;
    final copies = <(int, StaffId), PlayedCopy>{};
    final played = [
      for (var k = 0; k < shown.staves.length; k++) playedBars(measures, k),
    ];
    List<MeasureColumn>? columns;
    for (final (bar, column) in measures.indexed) {
      var copied = column;
      for (final (k, slice) in column.staves.indexed) {
        final source = played[k][bar];
        final copy = source == bar
            ? null
            : copiedVoices(measures, source, k, mint);
        if (copy == null) {
          continue;
        }
        copies[(bar, slice.staff)] = copy;
        copied = copied.withStaff(
          slice.copyWith(voices: copy.voices, measureRepeat: () => null),
        );
      }
      if (!identical(copied, column)) {
        (columns ??= measures.toList())[bar] = copied;
      }
    }
    return (
      score: columns == null ? shown : shown.copyWith(measures: Seq(columns)),
      copies: copies,
    );
  }

  XmlElement _measure(int p, int bar) {
    final part = written.parts[p];
    final view = views[bar];
    final staves = [
      for (final staff in part.staves)
        view.staves.firstWhere((s) => s.source.staff == staff.id),
    ];
    final number = score.barNumberOf(view.column.id);
    return _el(
      'measure',
      [
        if (view.column.breakBefore case final LayoutBreak layoutBreak)
          _el('print', const [], {
            layoutBreak == LayoutBreak.page ? 'new-page' : 'new-system': 'yes',
          }),
        ?_leftBarline(view),
        ?_attributes(p, bar, view, staves),
        ..._music(p, bar, view, staves),
        ?_rightBarline(view),
      ],
      {'number': '$number', 'implicit': number == 0 ? 'yes' : null},
    );
  }

  XmlElement? _attributes(
    int p,
    int bar,
    MeasureView view,
    List<StaffView> staves,
  ) {
    final part = score.parts[p];
    final multi = part.staves.length > 1;
    final transposition = part.instrument.transposition;
    final strings = part.instrument.strings;
    final children = [
      if (bar == 0) _text('divisions', '$divisions'),
      if (view.printsKey)
        _key(staves.first.writtenKey)
      else if (bar > 0 &&
          score.measures[bar - 1].key.mode != view.column.key.mode)
        _key(staves.first.writtenKey, printed: false),
      if (view.printsMeter) _time(view.column.meter),
      if (bar == 0 && multi) _text('staves', '${part.staves.length}'),
      for (final (k, staff) in staves.indexed)
        if (staff.clefChanged) _clef(staff.clef, multi ? k + 1 : null),
      if (bar == 0)
        for (final (k, staff) in part.staves.indexed)
          if (staff.lines != 5 || part.hidden || strings.isNotEmpty)
            _el(
              'staff-details',
              [
                if (staff.lines != 5) _text('staff-lines', '${staff.lines}'),
                for (final (i, string) in strings.indexed)
                  _el(
                    'staff-tuning',
                    [
                      ..._spelled('tuning-', string.step, string.alter),
                      _text('tuning-octave', '${string.octave}'),
                    ],
                    {'line': '${i + 1}'},
                  ),
              ],
              {
                'number': multi ? '${k + 1}' : null,
                'print-object': part.hidden ? 'no' : null,
              },
            ),
      if (bar == 0 && transposition != Interval.unison)
        _transpose(transposition),
      for (final (k, staff) in staves.indexed)
        ..._measureRepeat(bar, staff, multi ? k + 1 : null),
    ];
    return children.isEmpty ? null : _el('attributes', children);
  }

  /// The `<measure-style>` elements that open and close runs of
  /// measure-repeat signs on [staff] at [bar]. A run of one-bar or of
  /// two-bar repeats starts at its first bar, with the bars it repeats, and
  /// stops at the first bar after it, which the file shows as usual.
  List<XmlElement> _measureRepeat(int bar, StaffView staff, int? number) {
    final sign = score.measures[bar].staff(staff.source.staff).measureRepeat;
    final before = bar == 0
        ? null
        : score.measures[bar - 1].staff(staff.source.staff).measureRepeat;
    XmlElement style(String type, [String count = '']) => _el(
      'measure-style',
      [
        _el(
          'measure-repeat',
          [if (count.isNotEmpty) XmlText(count)],
          {
            'type': type,
          },
        ),
      ],
      {'number': number?.toString()},
    );
    return [
      if (before != null && sign?.bars != before.bars) style('stop'),
      if (sign != null && sign.bars != before?.bars)
        style('start', '${sign.bars}'),
    ];
  }

  /// The staves of one bar of part [p], in time order per voice, with each
  /// staff's directions woven in at their times.
  List<XmlNode> _music(
    int p,
    int bar,
    MeasureView view,
    List<StaffView> staves,
  ) {
    final nodes = <XmlNode>[];
    var cursor = Moment.zero;
    void moveTo(Moment target, [List<XmlElement> gap = const []]) {
      if (target > cursor) {
        nodes.add(_el('forward', [_duration(cursor.until(target)), ...gap]));
      } else if (target < cursor) {
        nodes.add(_el('backup', [_duration(target.until(cursor))]));
      }
      cursor = target;
    }

    for (final (k, staff) in staves.indexed) {
      final items = _staffItems(p, bar, view, staff, k);
      if (inTimeOrder.contains((bar, staff.source.staff))) {
        for (final entry in _inTimeOrder(p, bar, staff, k, items)) {
          moveTo(entry.at);
          nodes.addAll(entry.nodes);
          cursor = entry.end;
        }
        continue;
      }
      var next = 0;
      void flush(Moment until) {
        for (; next < items.length && items[next].$1 <= until; next++) {
          moveTo(items[next].$1);
          nodes.add(items[next].$2);
        }
      }

      for (final voice in staff.voices) {
        final write = _writer(p, bar, staff, k, voice);
        moveTo(Moment.zero);
        for (final timed in voice.events) {
          if (voice.slot == VoiceSlot.one) {
            flush(timed.onset);
            moveTo(timed.onset);
          } else {
            moveTo(timed.onset, [
              _text('voice', '${_voice(k, voice)}'),
              ?_staff(staff, k),
            ]);
          }
          nodes.addAll(write(timed));
          cursor = timed.onset + timed.duration;
        }
        if (voice.slot == VoiceSlot.one) {
          flush(Moment.zero + view.column.length);
        }
      }
    }
    return nodes;
  }

  List<_Timed> _inTimeOrder(
    int p,
    int bar,
    StaffView staff,
    int k,
    List<(Moment, XmlElement)> items,
  ) => stableSorted<_Timed>(
    [
      for (final (at, item) in items) (at: at, end: at, nodes: [item]),
      for (final voice in staff.voices)
        if (_writer(p, bar, staff, k, voice) case final write)
          for (final timed in voice.events)
            (
              at: timed.onset,
              end: timed.onset + timed.duration,
              nodes: write(timed),
            ),
    ],
    (a, b) => a.at.compareTo(b.at),
  );

  static int _voice(int staffIndex, VoiceView voice) =>
      voiceNumber(staffIndex, voice.slot);

  static XmlElement? _staff(StaffView staff, int k) =>
      staff.part.staves.length > 1 ? _text('staff', '${k + 1}') : null;

  /// What staff [k] of part [p] shows at times of its own in [bar]: spanner
  /// stops, clef changes, score marks, directions and spanner starts, in
  /// that order where they share a time.
  List<(Moment, XmlElement)> _staffItems(
    int p,
    int bar,
    MeasureView view,
    StaffView staff,
    int k,
  ) {
    final column = view.column;
    final marks = k == 0 && score.parts[p].id == marksPart;
    final place = (bar, staff.source.staff);
    final items = [
      for (final line in _stopsIn[place] ?? const <_Ends>[])
        (line.stop.at, _line(line, start: false, staff: _staff(staff, k))),
      for (final change in staff.source.clefChanges)
        (
          change.offset,
          _el('attributes', [
            _clef(change.clef, staff.part.staves.length > 1 ? k + 1 : null),
          ]),
        ),
      if (marks) ...[
        if (column.rehearsal case final String text)
          (
            Moment.zero,
            _direction(
              [_text('rehearsal', text)],
              above: true,
              staff: _staff(staff, k),
            ),
          ),
        for (final mark in column.navigation)
          if (mark.atBarStart)
            (Moment.zero, _navigation(mark, _staff(staff, k))),
        for (final tempo in column.tempos)
          (tempo.offset, _tempo(tempo, _staff(staff, k))),
      ],
      for (final direction in staff.source.directions)
        (direction.offset, _staffDirection(direction, _staff(staff, k))),
      for (final line in _startsIn[place] ?? const <_Ends>[])
        (line.start.at, _line(line, start: true, staff: _staff(staff, k))),
      if (marks)
        for (final mark in column.navigation)
          if (!mark.atBarStart)
            (Moment.zero + column.length, _navigation(mark, _staff(staff, k))),
    ];
    return stableSorted(items, (a, b) => a.$1.compareTo(b.$1));
  }

  /// Writes the `<note>`s of each event of [voice] on staff [k] of part
  /// [p] in [bar]. A copy under a measure-repeat sign takes its beams from
  /// the bar it copies, whose meter may group them otherwise.
  List<XmlElement> Function(TimedEvent) _writer(
    int p,
    int bar,
    StaffView staff,
    int k,
    VoiceView voice,
  ) {
    final part = staff.part;
    final number = '${_voice(k, voice)}';
    final copy = _written.copies[(bar, staff.source.staff)];
    final beamed = copy == null
        ? voice
        : views[copy.source].staves
              .firstWhere((s) => s.source.staff == staff.source.staff)
              .voices
              .firstWhere((v) => v.slot == voice.slot);
    final beams = {
      for (final group in beamed.beams)
        for (final (i, id) in group.events.indexed)
          copy?.ids[id] ?? id: group.joins[i],
    };
    final tuplets = {for (final view in voice.tuplets) view.tuplet.id: view};
    final tupletMarks = <EventId, List<XmlElement>>{};
    for (final view in [...voice.tuplets]..sort((a, b) => a.depth - b.depth)) {
      (tupletMarks[view.events.first] ??= []).add(_tuplet(view, start: true));
    }
    for (final view in [...voice.tuplets]..sort((a, b) => b.depth - a.depth)) {
      (tupletMarks[view.events.last] ??= []).add(_tuplet(view, start: false));
    }
    final ties = {for (final tie in staff.ties) tie.from: tie};

    List<XmlElement> head(Note note) => switch (note) {
      PitchedNote(:final pitch) => [
        _pitch(
          pitch.transpose(
            -part.instrument.transposition,
            key: staff.writtenKey,
          ),
        ),
      ],
      DrumNote(:final drum) => [
        _el('unpitched', [
          _text(
            'display-step',
            part.instrument.soundOf(drum)!.position.step.name.toUpperCase(),
          ),
          _text(
            'display-octave',
            '${part.instrument.soundOf(drum)!.position.octave}',
          ),
        ]),
      ],
    };

    XmlElement? instrument(Note note) => switch (note) {
      PitchedNote() => null,
      DrumNote(:final drum) => _el('instrument', const [], {
        'id':
            '${_id(p)}-I'
            '${part.instrument.drums.indexOf(part.instrument.soundOf(drum)!) + 1}',
      }),
    };

    XmlElement? modification(TimedEvent timed, NoteValue value) {
      if (timed.tuplets.isEmpty) {
        return null;
      }
      final enclosing = [for (final id in timed.tuplets) tuplets[id]!.tuplet];
      final unit = enclosing.last.unit;
      return _el('time-modification', [
        _text(
          'actual-notes',
          '${enclosing.fold(1, (n, t) => n * t.ratio.actual)}',
        ),
        _text(
          'normal-notes',
          '${enclosing.fold(1, (n, t) => n * t.ratio.normal)}',
        ),
        if (unit != value) ..._value('normal-type', 'normal-dot', unit),
      ]);
    }

    List<XmlElement> fingered(Note? note) => [
      if (note case PitchedNote(:final fingering?))
        _text('fingering', '$fingering'),
      if (note case PitchedNote(:final string?))
        _text('string', '${part.instrument.strings.length - string}'),
    ];

    /// One end of the slur from a chord to the last grace after it. MusicXML
    /// has no other sign that a grace belongs to the chord before it.
    XmlElement afterSlur(String type) => _el('slur', const [], {
      'type': type,
      'number': '${_afterGraceSlur(part)}',
    });

    List<XmlElement> graceNotes(
      Seq<GraceChord> graces, {
      bool after = false,
    }) => [
      for (final (g, grace) in graces.indexed)
        for (final (i, note) in grace.notes.indexed)
          () {
            final stops = after && g == graces.length - 1 && i == 0;
            final technical = fingered(note);
            return _el('note', [
              _el('grace', const [], {
                'slash': grace.kind == GraceKind.acciaccatura ? 'yes' : null,
              }),
              if (i > 0) _el('chord'),
              ...head(note),
              ?instrument(note),
              _text('voice', number),
              ..._value('type', 'dot', grace.value),
              ?_accidental(staff.accidentals[note.id]),
              ?_notehead(staff.headOf(note)),
              ?_staff(staff, k),
              if (stops || technical.isNotEmpty)
                _el('notations', [
                  if (stops) afterSlur('stop'),
                  if (technical.isNotEmpty) _el('technical', technical),
                ]),
            ]);
          }(),
    ];

    /// Notations on the first note of [event] (or on a rest) and on each
    /// note of a chord.
    XmlElement? notations(Event event, {Note? note, required bool first}) {
      final chord = event is ChordEvent ? event : null;
      final tie = note == null ? null : ties[note.id];
      final onEvent = first || glided.contains(note?.id)
          ? _onNote(event.id, note?.id, first: first)
          : const <_Mark>[];
      final trillStarts = onEvent.any(
        (mark) => mark.$1.kind is TrillLine && mark.$2,
      );
      final ornaments = [
        if (chord?.ornament case final Ornament ornament when first) ...[
          _el(ornamentName(ornament)),
          if (chord?.ornamentAbove case final above?)
            _text('accidental-mark', accidentalNames[above.quarterTones + 4], {
              'placement': 'above',
            }),
          if (chord?.ornamentBelow case final below?)
            _text('accidental-mark', accidentalNames[below.quarterTones + 4], {
              'placement': 'below',
            }),
        ],
        if (trillStarts && chord?.ornament != Ornament.trill) _el('trill-mark'),
        for (final (spanner, start) in onEvent)
          if (spanner.kind is TrillLine) _spannerMark(spanner, start: start),
        if (first && chord != null && chord.tremolo > 0)
          _text('tremolo', '${chord.tremolo}', {'type': 'single'}),
      ];
      final technical = [
        if (chord?.bowing case final Bowing bowing when first)
          _el(bowingName(bowing)),
        if (first && event.articulations.contains(Articulation.harmonic))
          _el('harmonic'),
        ...fingered(note),
      ];
      final articulations = [
        if (first)
          for (final articulation in Articulation.values)
            if (event.articulations.contains(articulation))
              if (articulationName(articulation) case final String name)
                _el(name),
      ];
      final children = [
        if (note != null && tieStops.contains(note.id))
          _el('tied', const [], {'type': 'stop'}),
        if (tie != null)
          _el('tied', const [], {
            'type': tie.to == null ? 'let-ring' : 'start',
          }),
        for (final (spanner, start) in onEvent)
          if (spanner.kind is Slur) _spannerMark(spanner, start: start),
        if (first && chord != null && chord.gracesAfter.isNotEmpty)
          afterSlur('start'),
        if (first) ...?tupletMarks[event.id],
        for (final (spanner, start) in onEvent)
          if (spanner.kind is Glissando) _spannerMark(spanner, start: start),
        if (ornaments.isNotEmpty) _el('ornaments', ornaments),
        if (technical.isNotEmpty) _el('technical', technical),
        if (articulations.isNotEmpty) _el('articulations', articulations),
        if (first && event.articulations.contains(Articulation.fermata))
          _el('fermata'),
      ];
      return children.isEmpty ? null : _el('notations', children);
    }

    return (timed) => switch (timed.event) {
      final ChordEvent chord => [
        ...graceNotes(chord.graces),
        for (final (i, note) in chord.notes.indexed)
          _el('note', [
            if (i > 0) _el('chord'),
            ...head(note),
            _duration(timed.duration),
            if (tieStops.contains(note.id))
              _el('tie', const [], {'type': 'stop'}),
            // Beside the let-ring `<tied>` of a tie to no note, this keeps
            // the tie plain on import. MuseScore still reads a let-ring tie.
            if (note.tie) _el('tie', const [], {'type': 'start'}),
            ?instrument(note),
            _text('voice', number),
            ..._value('type', 'dot', chord.value),
            ?_accidental(staff.accidentals[note.id]),
            ?modification(timed, chord.value),
            if (chord.stem != StemDirection.auto)
              _text('stem', chord.stem.name),
            ?_notehead(staff.headOf(note)),
            ?_staff(staff, k),
            if (i == 0)
              for (final (level, join)
                  in (beams[chord.id] ?? const <BeamJoin>[]).indexed)
                _text('beam', _beamType(join), {'number': '${level + 1}'}),
            ?notations(chord, note: note, first: i == 0),
            if (i == 0) ...chord.lyrics.map(_lyric),
          ]),
        ...graceNotes(chord.gracesAfter, after: true),
      ],
      final RestEvent rest => [
        _el(
          'note',
          [
            _el('rest'),
            _duration(timed.duration),
            _text('voice', number),
            ..._value('type', 'dot', rest.value),
            ?modification(timed, rest.value),
            ?_staff(staff, k),
            ?notations(rest, first: true),
          ],
          {'print-object': rest.hidden ? 'no' : null},
        ),
      ],
      final MeasureRest rest => [
        _el('note', [
          _el('rest', const [], {'measure': 'yes'}),
          _duration(timed.duration),
          _text('voice', number),
          ?_staff(staff, k),
          ?notations(rest, first: true),
        ]),
      ],
    };
  }

  /// The slur, glissando and trill line ends written on [note] of [event],
  /// each spanner's start before its stop. [first] is whether that is the
  /// event's first note or a rest.
  List<_Mark> _onNote(EventId event, NoteId? note, {required bool first}) => [
    for (final (line, start) in _endsOnEvents[event] ?? const <(_Ends, bool)>[])
      if (start ? line.fromNote : line.toNote case final named
          when named == null ? first : named == note)
        (line.spanner, start),
  ];

  /// The attributes of a slur start that say its side and its voice.
  ///
  /// | The slur | Is written with |
  /// | --- | --- |
  /// | has no side | neither attribute |
  /// | has no side, and is of its stop's voice | `placement`, the side of that voice ([voiceSide]) |
  /// | has a side | `placement` and `orientation`, both its side, as MuseScore 4.2 writes a forced direction |
  /// | has a side, and is of its stop's voice | `orientation`, its side |
  ///
  /// Import tells the four apart in a file this library wrote. MuseScore 4
  /// draws a slur on the side either attribute names.
  static Map<String, String?> _slurSide(bool? above, String? voiceSide) => {
    'placement': above == null
        ? voiceSide
        : voiceSide == null
        ? (above ? 'above' : 'below')
        : null,
    'orientation': above == null ? null : (above ? 'over' : 'under'),
  };

  XmlElement _spannerMark(Spanner spanner, {required bool start}) {
    final type = start ? 'start' : 'stop';
    final number = '${numbers[spanner.id]}';
    return switch (spanner.kind) {
      Slur(:final dashed, :final above) => _el('slur', const [], {
        'type': type,
        'number': number,
        'line-type': start && dashed ? 'dashed' : null,
        if (start) ..._slurSide(above, silentStarts[spanner.id]),
      }),
      Glissando() => _el('glissando', const [], {
        'type': type,
        'number': number,
      }),
      TrillLine() => _el('wavy-line', const [], {
        'type': type,
        'number': number,
      }),
      Hairpin(:final crescendo) => _el('wedge', const [], {
        'type': start ? (crescendo ? 'crescendo' : 'diminuendo') : 'stop',
        'number': number,
      }),
      OctaveLine(:final shift) => _el('octave-shift', const [], {
        'type': start ? (shift.octaves > 0 ? 'down' : 'up') : 'stop',
        'size': '${octaveShiftSize(shift)}',
        'number': number,
      }),
      PedalLine() => _el('pedal', const [], {
        'type': type,
        'line': 'yes',
        'number': number,
      }),
      TempoLine() => _el('dashes', const [], {
        'type': type,
        'number': number,
      }),
    };
  }

  /// A hairpin, octave line, pedal line or tempo line end, as a direction.
  XmlElement _line(_Ends line, {required bool start, XmlElement? staff}) {
    final kind = line.spanner.kind;
    return _direction(
      [
        if (kind case TempoLine(:final text) when start) _text('words', text),
        _spannerMark(line.spanner, start: start),
      ],
      above: switch (kind) {
        OctaveLine(:final shift) => shift.octaves > 0,
        TempoLine() => true,
        _ => false,
      },
      staff: staff,
    );
  }

  _Ends _endsOf(Spanner spanner) {
    final staves = score.partOf(spanner.staff).staves;
    final staffIndex = staves.indexWhere((staff) => staff.id == spanner.staff);
    int stream(VoiceSlot voice) => voiceNumber(staffIndex, voice);
    final firstBar = score.indexOf(spanner.first.measure);
    final lastBar = score.indexOf(spanner.last.measure);
    switch (spanner.kind) {
      case Slur() || Glissando() || TrillLine():
        // An end in a covered bar lands on the copy written there.
        final ends = written.spannerEnds(spanner);
        final from = ends.startsOn!;
        final to = ends.endsOn!;
        return (
          spanner: spanner,
          start: (bar: firstBar, stream: stream(from.voice), at: from.onset),
          stop: (bar: lastBar, stream: stream(to.voice), at: to.onset),
          from: from.event.id,
          to: to.event.id,
          fromNote: ends.startNote?.id,
          toNote: ends.endNote?.id,
        );
      case Hairpin() || OctaveLine() || PedalLine() || TempoLine():
        return (
          spanner: spanner,
          start: (
            bar: firstBar,
            stream: stream(VoiceSlot.one),
            at: spanner.first.offset,
          ),
          stop: (
            bar: lastBar,
            stream: stream(VoiceSlot.one),
            at: score.lineEnd(spanner),
          ),
          from: null,
          to: null,
          fromNote: null,
          toNote: null,
        );
    }
  }

  /// Numbers each spanner with the lowest number no spanner of its kind
  /// and part still holds when it starts. A spanner holds its number until
  /// it has stopped and both its marks are written, so a reader that pairs
  /// the marks of a number in document order meets one spanner at a time.
  /// A slur's stop can be written before its start, which is why its
  /// marks are compared and not only its ends.
  ///
  /// MuseScore 4 reads a glissando mark only on a note, so a line from a
  /// note to a rest stays open there to the end of its part. It holds its
  /// number, and any stop on a note under that number would close it. These
  /// lines take numbers above the part's other glissandi. They can share
  /// one, because MuseScore drops a start on a number still open.
  Map<SpannerId, int> _numbers() {
    final numbers = <SpannerId, int>{};
    final groups = <(PartId, Type), List<_Ends>>{};
    final staysOpen = <PartId, List<_Ends>>{};
    for (final line in _lines) {
      final part = score.partOf(line.spanner.staff).id;
      if (_staysOpen(line)) {
        (staysOpen[part] ??= []).add(line);
      } else {
        (groups[(part, line.spanner.kind.runtimeType)] ??= []).add(line);
      }
    }
    for (final group in groups.values) {
      _assignNumbers(group, numbers);
    }
    for (final MapEntry(key: part, value: group) in staysOpen.entries) {
      var above = 0;
      for (final line in groups[(part, Glissando)] ?? const <_Ends>[]) {
        above = max(above, numbers[line.spanner.id]!);
      }
      _assignNumbers(group, numbers, above: above);
    }
    return numbers;
  }

  /// Gives each line of [group] the lowest number over [above] that no line
  /// of the group still holds when it starts.
  void _assignNumbers(
    List<_Ends> group,
    Map<SpannerId, int> numbers, {
    int above = 0,
  }) {
    final open = <_Ends>[];
    for (final line in stableSorted(
      group,
      (a, b) => _compare(a.start, b.start),
    )) {
      open.removeWhere((other) => other.stop.bar < line.start.bar);
      final held = {
        for (final other in open)
          if (_compare(other.stop, line.start) >= 0 ||
              !_beforeByVoice(_lastByVoice(other), _firstByVoice(line)))
            numbers[other.spanner.id],
      };
      var number = above + 1;
      while (held.contains(number)) {
        number++;
      }
      numbers[line.spanner.id] = number;
      open.add(line);
    }
  }

  /// The number of the slurs from the chords of [part] to the graces after
  /// them: one above every slur of the part, as far as MusicXML numbers go.
  int _afterGraceSlur(Part part) {
    var highest = 0;
    for (final line in _lines) {
      if (line.spanner.kind is Slur &&
          score.partOf(line.spanner.staff).id == part.id) {
        highest = max(highest, numbers[line.spanner.id]!);
      }
    }
    return min(highest + 1, _highestNumber);
  }

  int _divisions() {
    var divisions = 1;
    void fit(Fraction wholeNotes) {
      final denominator = (wholeNotes * Fraction(4)).denominator;
      divisions = divisions * denominator ~/ divisions.gcd(denominator);
    }

    for (final view in views) {
      fit(view.column.length.wholeNotes);
      for (final tempo in view.column.tempos) {
        fit(tempo.offset.wholeNotes);
      }
      for (final staff in view.staves) {
        for (final change in staff.source.clefChanges) {
          fit(change.offset.wholeNotes);
        }
        for (final direction in staff.source.directions) {
          fit(direction.offset.wholeNotes);
        }
        for (final voice in staff.voices) {
          for (final timed in voice.events) {
            fit(timed.onset.wholeNotes);
            fit(timed.duration.wholeNotes);
          }
        }
      }
    }
    for (final line in ends) {
      fit(line.start.at.wholeNotes);
      fit(line.stop.at.wholeNotes);
    }
    return divisions;
  }

  XmlElement _duration(Length length) {
    final quarters = length.wholeNotes * Fraction(4 * divisions);
    return _text('duration', '${quarters.numerator}');
  }
}

typedef _Timed = ({Moment at, Moment end, List<XmlElement> nodes});

/// A slur, glissando or trill line end on an event: the spanner, and
/// whether it starts there.
typedef _Mark = (Spanner, bool);

XmlElement _navigation(NavigationMark mark, XmlElement? staff) {
  final (types, sound) = switch (mark) {
    Segno() => ([_el('segno')], {'segno': 'segno'}),
    Coda() => ([_el('coda')], {'coda': 'coda'}),
    ToCoda(:final label) => ([_text('words', label)], {'tocoda': 'coda'}),
    Fine(:final label) => ([_text('words', label)], {'fine': 'yes'}),
    Jump(:final target, :final then, :final label) => (
      [
        _text('words', label),
        if (jumpEndingIn(label) != then)
          _text('other-direction', Jump(target, then: then).label, {
            'print-object': 'no',
          }),
      ],
      target == JumpTarget.start ? {'dacapo': 'yes'} : {'dalsegno': 'segno'},
    ),
  };
  return _direction(
    types,
    above: true,
    staff: staff,
    sound: _el('sound', const [], sound),
  );
}

XmlElement _tempo(TempoMark mark, XmlElement? staff) {
  final beat = mark.tempo.beat;
  final quarters = beat.length.wholeNotes * Fraction(4);
  // The sound's tempo is of the beat as written, so that a file read back
  // writes the same sound.
  final bpm = _number(mark.tempo.bpm);
  return _direction(
    [
      if (mark.text case final String text) _text('words', text),
      _el(
        'metronome',
        [
          ..._value('beat-unit', 'beat-unit-dot', beat),
          _text('per-minute', bpm),
        ],
        {'print-object': mark.showMetronome ? null : 'no'},
      ),
    ],
    above: true,
    staff: staff,
    sound: _el('sound', const [], {
      'tempo': _number(double.parse(bpm) * quarters.toDouble()),
    }),
  );
}

XmlElement _staffDirection(StaffDirection direction, XmlElement? staff) =>
    switch (direction) {
      DynamicMark(:final level) => _direction(
        [
          _el('dynamics', [_el(level.name)]),
        ],
        above: false,
        staff: staff,
        sound: _el('sound', const [], {
          'dynamics': _number(level.velocity / 90 * 100),
        }),
      ),
      TextMark(:final text, :final above) => _direction(
        [_text('words', text)],
        above: above,
        staff: staff,
      ),
      ChordSymbol(:final root, :final quality, :final bass) => _el('harmony', [
        _el('root', _spelled('root-', root.step, root.alter)),
        _text('kind', chordKinds[quality] ?? 'other', {'text': quality}),
        if (bass != null) _el('bass', _spelled('bass-', bass.step, bass.alter)),
        ?staff,
      ]),
    };

XmlElement _direction(
  List<XmlElement> types, {
  required bool above,
  XmlElement? staff,
  XmlElement? sound,
}) => _el(
  'direction',
  [
    for (final type in types) _el('direction-type', [type]),
    ?staff,
    ?sound,
  ],
  {'placement': above ? 'above' : 'below'},
);

XmlElement? _leftBarline(MeasureView view) {
  final column = view.column;
  final children = [
    if (column.repeatStart) _text('bar-style', 'heavy-light'),
    if (column.volta case final Volta volta when view.voltaStarts)
      _text('ending', '${volta.endings.join(', ')}.', {
        'number': volta.endings.join(', '),
        'type': 'start',
      }),
    if (column.repeatStart) _el('repeat', const [], {'direction': 'forward'}),
  ];
  return children.isEmpty
      ? null
      : _el('barline', children, {'location': 'left'});
}

XmlElement? _rightBarline(MeasureView view) {
  final column = view.column;
  final style = barStyleName(
    column.barline,
    repeats: column.repeatEnd != null,
  );
  final children = [
    if (style != null) _text('bar-style', style),
    if (column.volta case final Volta volta when view.voltaEnds)
      _el('ending', const [], {
        'number': volta.endings.join(', '),
        'type': volta.open ? 'discontinue' : 'stop',
      }),
    if (column.repeatEnd case final RepeatEnd repeat)
      _el('repeat', const [], {
        'direction': 'backward',
        'times': repeat.times > 2 ? '${repeat.times}' : null,
      }),
  ];
  return children.isEmpty
      ? null
      : _el('barline', children, {'location': 'right'});
}

/// A key that is not [printed] changes the mode alone, which draws no new
/// signature.
XmlElement _key(KeySignature key, {bool printed = true}) => _el(
  'key',
  [
    _text('fifths', '${key.fifths}'),
    if (key.mode != KeyMode.none) _text('mode', key.mode.name),
  ],
  {'print-object': printed ? null : 'no'},
);

XmlElement _time(Meter meter) => _el(
  'time',
  [
    _text('beats', meter.groups.join('+')),
    _text('beat-type', '${meter.unit}'),
  ],
  {
    'symbol': meter.symbol == MeterSymbol.numeric ? null : meter.symbol.name,
  },
);

XmlElement _clef(Clef clef, int? number) => _el(
  'clef',
  [
    _text('sign', clefSignName(clef.sign)),
    if (clef.sign != ClefSign.percussion) _text('line', '${clef.line}'),
    if (clef.octave != 0) _text('clef-octave-change', '${clef.octave}'),
  ],
  {'number': number?.toString()},
);

/// Written to sounding, as MusicXML splits it: steps and semitones within
/// an octave, and whole octaves apart.
XmlElement _transpose(Interval interval) {
  final octaves = interval.steps ~/ 7;
  return _el('transpose', [
    _text('diatonic', '${interval.steps - 7 * octaves}'),
    _text('chromatic', '${interval.semitones - 12 * octaves}'),
    if (octaves != 0) _text('octave-change', '$octaves'),
  ]);
}

XmlElement _pitch(Pitch pitch) => _el('pitch', [
  ..._spelled('', pitch.step, pitch.alter),
  _text('octave', '${pitch.octave}'),
]);

/// The `<[prefix]step>` of [step] and, unless [alter] is natural, the
/// `<[prefix]alter>` of [alter] in semitones.
List<XmlElement> _spelled(String prefix, Step step, Alter alter) => [
  _text('${prefix}step', step.name.toUpperCase()),
  if (alter != Alter.natural)
    _text('${prefix}alter', _number(alter.quarterTones / 2)),
];

/// The [type] element naming [value]'s base, then one [dot] element for
/// each of its dots.
List<XmlElement> _value(String type, String dot, NoteValue value) => [
  _text(type, typeName(value.base)),
  for (var i = 0; i < value.dots; i++) _el(dot),
];

XmlElement? _accidental(AccidentalMark? mark) => mark == null
    ? null
    : _text('accidental', accidentalNames[mark.alter.quarterTones + 4], {
        'parentheses': mark.cautionary ? 'yes' : null,
      });

XmlElement? _notehead(NoteHead head) => switch (noteheadName(head)) {
  final String name => _text('notehead', name),
  null => null,
};

XmlElement _tuplet(TupletView view, {required bool start}) {
  final tuplet = view.tuplet;
  final number = '${view.depth + 1}';
  if (!start) {
    return _el('tuplet', const [], {'type': 'stop', 'number': number});
  }
  return _el(
    'tuplet',
    [
      _el('tuplet-actual', [
        _text('tuplet-number', '${tuplet.ratio.actual}'),
        ..._value('tuplet-type', 'tuplet-dot', tuplet.unit),
      ]),
      _el('tuplet-normal', [
        _text('tuplet-number', '${tuplet.ratio.normal}'),
        ..._value('tuplet-type', 'tuplet-dot', tuplet.unit),
      ]),
    ],
    {
      'type': 'start',
      'number': number,
      'bracket': switch (tuplet.bracket) {
        TupletBracket.auto => null,
        TupletBracket.shown => 'yes',
        TupletBracket.hidden => 'no',
      },
    },
  );
}

XmlElement _lyric(Lyric lyric) => _el(
  'lyric',
  [
    _text('syllabic', lyric.syllabic.name),
    _text('text', lyric.text),
    if (lyric.extend) _el('extend'),
  ],
  {'number': '${lyric.verse}'},
);

String _beamType(BeamJoin join) => switch (join) {
  BeamJoin.begin => 'begin',
  BeamJoin.continued => 'continue',
  BeamJoin.end => 'end',
  BeamJoin.forwardHook => 'forward hook',
  BeamJoin.backwardHook => 'backward hook',
};

/// [value] rounded to three decimals, or under one to its first three
/// digits that are not zero, so that a small tempo is not written as 0.
String _number(num value) => _digits(
  double.parse(
    value.abs() < 1 ? value.toStringAsPrecision(3) : value.toStringAsFixed(3),
  ),
);

/// [value] in plain digits, the fewest that read back as it. Dart writes a
/// number from 1e21 up or under 1e-6 with an exponent, which a MusicXML
/// decimal has no form for.
String _digits(double value) {
  final sign = value < 0 ? '-' : '';
  final text = '${value.abs()}';
  final e = text.indexOf('e');
  if (e < 0) {
    return '$sign${text.replaceFirst(RegExp(r'\.0$'), '')}';
  }
  final digits = text.substring(0, e).replaceFirst('.', '');
  final exponent = int.parse(text.substring(e + 1));
  return exponent < 0
      ? '${sign}0.${'0' * (-exponent - 1)}$digits'
      : '$sign$digits${'0' * (exponent + 1 - digits.length)}';
}

XmlElement _el(
  String name, [
  Iterable<XmlNode> children = const [],
  Map<String, String?> attributes = const {},
]) => XmlElement(
  XmlName.parts(name),
  [
    for (final MapEntry(:key, :value) in attributes.entries)
      if (value != null) XmlAttribute(XmlName.parts(key), _writable(value)),
  ],
  children,
);

XmlElement _text(
  String name,
  String text, [
  Map<String, String?> attributes = const {},
]) => _el(name, [XmlText(_writable(text))], attributes);

/// [text] without what XML 1.0 has no place for, even as a character
/// reference: a control character other than tab, line feed and carriage
/// return, half a surrogate pair, U+FFFE and U+FFFF. A reader refuses a
/// document that holds one.
String _writable(String text) => text.replaceAll(_unwritable, '');

final _unwritable = RegExp(
  r'[^\t\n\r\u0020-\uD7FF\uE000-\uFFFD\u{10000}-\u{10FFFF}]',
  unicode: true,
);
