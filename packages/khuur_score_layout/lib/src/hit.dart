import 'package:khuur_score_model/khuur_score_model.dart';

import 'drawable.dart';
import 'system_layout.dart';

/// What a tap on the sheet means in the score.
///
/// Every field is a model value, so an app can run an edit straight from a
/// hit. `score.toneForStaffStep(hit.staff, hit.at, hit.staffStep)` gives
/// the tone, and `VoicePoint(staff: hit.staff, voice: hit.voice, at:
/// hit.at)` the place. When [target] is a note or an event, [staff],
/// [voice] and [at] are its event's, so they agree with it wherever its
/// ink lies. Otherwise [at] is snapped in [voice].
final class SheetHit {
  /// A hit at [at] on [staffStep] of [staff] in [voice], over [target] if
  /// the tap reached one.
  const SheetHit({
    required this.staff,
    required this.voice,
    required this.at,
    required this.staffStep,
    this.side = GraceSide.before,
    this.target,
  });

  /// The staff of [target]'s event, else the visible staff nearest the tap.
  /// So [staffStep] is the step of a tapped head.
  final StaffId staff;

  /// The voice of [target]'s event, else the voice the hit test was asked
  /// about. So a tap on a voice-two note selects in voice two without the
  /// app looking it up.
  final VoiceSlot voice;

  /// The onset of [target]'s event, else a start the model allows for an
  /// entry in [voice], by [snapTime]. Never the end of a bar. Whether a
  /// given note value fits there is the edit's question. Inside a tuplet
  /// `EnterNote` refuses a value that runs past the tuplet's end, at this
  /// point as at any other.
  final ScorePoint at;

  /// In the convention of `Score.toneForStaffStep`: 0 is the bottom line of
  /// a five-line staff, 1 the space above it. Steps above and below the
  /// staff continue the count, so ledger positions are reachable. A
  /// one-line staff uses the same steps, with its line at step 4.
  final int staffStep;

  /// The side of a note at [at] the tap is on: after it right of the middle
  /// of its head, else before it. [at] alone cannot tell, because a tap near
  /// a note, or on it, has the note's onset. An `AddGrace` can take it.
  final GraceSide side;

  /// The note, event or spanner drawn within a finger's reach of the tap,
  /// if any. A notehead gives a NoteRef, a rest, stem or flag gives an
  /// EventRef, and a grace head, beam or slur gives its principal's
  /// EventRef. An element wins over a spanner drawn at the same place. A
  /// slur or a tie is hit near its line only, so a tap on the staff under a
  /// slur's arc has no target and enters a note.
  final Owner? target;
}

/// What a clef, a key signature, a time signature or a tempo mark drawn on
/// the sheet stands for. Each kind names the edit that changes it.
enum SignatureKind {
  /// A clef. `SetClef(staff: hit.staff, at: hit.at, clef: ...)` changes it.
  clef,

  /// A key signature. `SetKey(from: hit.at.measure, key: ...)` changes it.
  key,

  /// A time signature. `SetMeter(from: hit.at.measure, meter: ...)` changes
  /// it.
  meter,

  /// A tempo mark, its words and its metronome mark both. `SetTempoMarks` on
  /// `hit.at.measure`, with the bar's mark at `hit.at.offset` replaced and
  /// its other marks kept, changes it.
  tempo,
}

/// A clef, a key signature, a time signature or a tempo mark under a tap,
/// as model values, so an app can run the edit of [kind] straight from it.
final class SignatureHit {
  /// The sign of [kind] drawn on [staff], which takes effect at [at].
  const SignatureHit({
    required this.staff,
    required this.kind,
    required this.at,
  });

  /// The staff the sign is drawn on. Every staff of a part draws its own
  /// key and meter, so a tap on the lower staff of a piano names that
  /// staff. A tempo mark belongs to every staff and is drawn above the
  /// system's top staff, which it names.
  final StaffId staff;

  /// Whether the sign is a clef, a key signature, a time signature or a
  /// tempo mark.
  final SignatureKind kind;

  /// Where the sign takes effect. For a sign before the music of a bar it
  /// is the start of that bar. That holds for the clef and key every system
  /// restates at its start, which name the system's first bar, and for the
  /// courtesy signs at the end of a system, which name the first bar of the
  /// next system. For a clef that changes inside a bar it is that bar and
  /// the clef's offset, and for a tempo mark its bar and `TempoMark.offset`.
  /// A tempo mark is drawn only where it stands, never restated.
  final ScorePoint at;

  @override
  bool operator ==(Object other) =>
      other is SignatureHit &&
      other.staff == staff &&
      other.kind == kind &&
      other.at == at;

  @override
  int get hashCode => Object.hash(staff, kind, at);

  @override
  String toString() => 'SignatureHit($staff, ${kind.name}, $at)';
}

/// A note that is not in the score, drawn where an entry would put it.
///
/// An app makes one from a [SheetHit] while a finger is down on the sheet,
/// and enters the note when the finger lifts.
final class NotePreview {
  /// A note of [base] and [head] at [at] on [staffStep] of [staff].
  const NotePreview({
    required this.staff,
    required this.at,
    required this.staffStep,
    this.base = DurationBase.quarter,
    this.head = NoteHead.normal,
  });

  /// A note of [base] and [head] entered where [hit] is.
  NotePreview.at(
    SheetHit hit, {
    DurationBase base = DurationBase.quarter,
    NoteHead head = NoteHead.normal,
  }) : this(
         staff: hit.staff,
         at: hit.at,
         staffStep: hit.staffStep,
         base: base,
         head: head,
       );

  /// The staff the note is drawn on.
  final StaffId staff;

  /// The onset the note would be entered at.
  final ScorePoint at;

  /// In the convention of [SheetHit.staffStep].
  final int staffStep;

  /// The value of the note. It gives the head, the stem of a value that
  /// has one, and the flag of an eighth and of every shorter value.
  final DurationBase base;

  /// The kind of the head. A drum's note has its kit sound's.
  final NoteHead head;

  @override
  bool operator ==(Object other) =>
      other is NotePreview &&
      other.staff == staff &&
      other.at == at &&
      other.staffStep == staffStep &&
      other.base == base &&
      other.head == head;

  @override
  int get hashCode => Object.hash(staff, at, staffStep, base, head);
}

/// One voice of one bar in time. `onsets` holds its events' onsets in time
/// order. Grace chords ride on their principal and are not in it.
typedef VoiceTimes = ({List<Moment> onsets, List<TupletSpan> tuplets});

/// A tuplet in sounding time. It sounds from `onset` for `duration`, and
/// its members are written over `written`, which is
/// `unit.length * ratio.actual`.
typedef TupletSpan = ({
  Moment onset,
  Length duration,
  Length written,
  int depth,
});

/// [voice] of [staff] in [view], or null when the bar has no such voice.
///
/// Built when a tap asks, from the score, so laying out a bar does not pay
/// for it.
VoiceTimes? voiceTimes(MeasureView view, StaffId staff, VoiceSlot voice) {
  final voiceView = [
    for (final staffView in view.staves)
      if (staffView.source.staff == staff) ...staffView.voices,
  ].where((voiceView) => voiceView.slot == voice).firstOrNull;
  if (voiceView == null) {
    return null;
  }
  return (
    onsets: [for (final timed in voiceView.events) timed.onset],
    tuplets: [
      for (final tuplet in voiceView.tuplets)
        (
          onset: tuplet.onset,
          duration: tuplet.duration,
          written:
              tuplet.tuplet.unit.length * Fraction(tuplet.tuplet.ratio.actual),
          depth: tuplet.depth,
        ),
    ],
  );
}

/// The moments of a bar at which the model allows a note to start in a
/// voice, on [grid], in time order.
///
/// The model takes a start that lies a whole number of 128ths into its bar
/// or, inside a tuplet, into the tuplet's written time (`startProblem`,
/// applied per tuplet by the lane writer). So outside every tuplet the
/// points are the multiples of [grid] in the bar. Inside a tuplet they are
/// the multiples of [grid] in its written time, mapped to sounding time by
/// `duration / written`. A triplet of eighths on a sixteenth grid gives
/// six points, a twenty-fourth of a whole note apart. Where a tuplet holds
/// a deeper one, the deeper one's points replace its own over that
/// stretch.
///
/// [voice] is null for a voice the bar does not have, which has no tuplet.
List<Moment> entryPoints(
  Length barLength,
  VoiceTimes? voice,
  DurationBase grid,
) {
  final tuplets = voice?.tuplets ?? const <TupletSpan>[];
  final spans = <TupletSpan>[
    (onset: Moment.zero, duration: barLength, written: barLength, depth: -1),
    ...tuplets,
  ];
  return [
    for (final span in spans)
      for (var at = Length.zero; at < span.written; at += grid.length)
        if (span.onset + at * (span.duration / span.written) case final point
            when !tuplets.any(
              (inner) =>
                  inner.depth == span.depth + 1 &&
                  inner.onset <= point &&
                  point < inner.onset + inner.duration,
            ))
          point,
  ]..sort((a, b) => a.compareTo(b));
}

/// The side of a note at [at] in [bar] that a tap at [x] is on (see
/// [SheetHit.side]). A black head's middle stands for that of every head.
GraceSide sideAt(PlacedBar bar, Moment at, double x) =>
    x > bar.time.xAt(at) + _halfHead ? GraceSide.after : GraceSide.before;

/// Half the width of a black notehead, in staff spaces.
const double _halfHead = 0.6;

/// The moment a tap at [x] in [bar] means for entry in [voice].
///
/// An onset of the voice within one staff space of the tap wins, so a tap
/// above or below a note, where a chord tone goes, lands on that note
/// whatever the grid. Otherwise the nearest of [entryPoints] wins, so a tap
/// between the notes of a triplet lands on a point the triplet can take.
Moment snapTime(PlacedBar bar, VoiceTimes? voice, double x, DurationBase grid) {
  final onsets = voice?.onsets ?? const <Moment>[];
  if (onsets.isNotEmpty) {
    final onset = bar.time.nearest(onsets, x);
    if ((bar.time.xAt(onset) - x).abs() <= 1) {
      return onset;
    }
  }
  return bar.time.nearest(entryPoints(bar.length, voice, grid), x);
}
