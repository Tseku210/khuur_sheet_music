/// Ties, spanners and volta brackets. Everything that can cross a barline. Not
/// exported.
///
/// A cross-bar piece is drawn by the system, because only the system knows
/// where it starts and ends on the line. It is decided by the bar. Each bar
/// a piece passes through stores a stub with its resolved anchors and
/// reserves the piece's room in its own skyline, so the bar's extents, and
/// through them the system's planned height, already hold the piece. The
/// system then draws inside that room and never outside it.
library;

import 'dart:math' as math;

import 'package:khuur_score_model/khuur_score_model.dart';

import 'bar_space.dart';
import 'beams.dart';
import 'chords.dart';
import 'drawable.dart';
import 'geometry.dart';
import 'glyphs.dart';
import 'ink.dart';
import 'slurs.dart';
import 'smufl_font.dart';
import 'spacing.dart';
import 'style.dart';
import 'text.dart';

/// The most a tie's arc rises from its ends, in staff spaces.
const double tieRise = 0.75;

/// The room a bar reserves outside its notes and marks for a slur passing
/// over it, in staff spaces. A slur's arc is kept inside it, so a long slur
/// is flatter than an engraver would draw it and never leaves its band.
const double slurRise = 2;

/// The length of a let-ring tie, which has no head to land on.
const double letRingLength = 1.5;

/// Clear space between a head's edge and the end of a tie or a glissando.
const double _tieGap = 0.2;

/// Clear space between a slur's end and the outline of its chord.
const double _slurGap = 0.5;

/// Clear space between a line or a volta and what it clears.
const double _lineGap = 0.5;

/// How far apart a hairpin's lines are at its open end.
const double _hairpinOpening = 1.2;

/// Clear space after the glyph or text a line starts with.
const double _startGap = 0.3;

/// How far a line's end stays before the slice it ends at.
const double _endPad = 0.5;

/// The least height of a volta bracket's hooks.
const double _voltaHook = 2;

/// Clear space between a volta's line and its label.
const double _voltaPad = 0.3;

/// The side [slur] has in every bar whatever the stems under it, or null
/// when its stems decide. A slur that names its side (`Slur.above`) is on
/// that side. Of the others, a slur in voice two or four is below, and one
/// in voice three is above. A slur in voice one, or in no voice, follows
/// its stems by [slurWish].
Side? slurOwnSide(Spanner slur) => switch (slur) {
  Spanner(kind: Slur(:final above?)) => above ? Side.above : Side.below,
  Spanner(voice: null || VoiceSlot.one) => null,
  Spanner(:final voice?) => voice.stemsUp ? Side.above : Side.below,
};

/// The side the chords of one bar ask of the slur of [segment], whose
/// stems decide ([slurOwnSide]), as MuseScore 4 places a slur.
///
/// Below, at the heads, when the stem of every chord the slur covers in
/// the bar points up. Above when one points down, and when two or more
/// voices of the staff have a chord under the slur, where voice one keeps
/// its slurs over its up stems. Null when the slur covers no chord here. A
/// rest has no stem and asks nothing, so a voice with only rests under the
/// slur does not count. Neither do the grace notes of a chord, which the
/// slur passes with the chord.
///
/// A stem is read from the plan of its chord in [chords], the planned
/// chords of the bar. Without them it is worked out as `layoutBar` sets
/// it: a beam's side for a beamed chord, and `stemSideFor` otherwise.
Side? slurWish(
  SpannerSegment segment,
  MeasureView view, [
  Map<EventId, PlacedChord>? chords,
]) {
  final spanner = segment.spanner;
  final staff = view.staves
      .where((staff) => staff.source.staff == spanner.staff)
      .firstOrNull;
  if (staff == null) {
    return null;
  }
  final from = pieceStart(segment).at;
  final until = pieceEnd(segment, view.column.length).at;
  Side? wish;
  for (final voice in staff.voices) {
    final asked = _voiceWish(voice, staff, chords, from: from, until: until);
    if (asked == null) {
      continue;
    }
    if (asked == Side.above || wish != null) {
      return Side.above;
    }
    wish = asked;
  }
  return wish;
}

/// What the chords of [voice] with an onset from [from] to [until] ask of
/// a slur over them, as [slurWish] reads one voice. Null when it has none.
Side? _voiceWish(
  VoiceView voice,
  StaffView staff,
  Map<EventId, PlacedChord>? chords, {
  required Moment from,
  required Moment until,
}) {
  Map<EventId, StemSide>? beamed;
  Side? wish;
  for (final timed in voice.events) {
    final event = timed.event;
    if (event is! ChordEvent || timed.onset < from || timed.onset > until) {
      continue;
    }
    final stem =
        chords?[event.id]?.plan.stem ??
        (beamed ??= beamStemSides(voice, staff))[event.id] ??
        stemSideFor(event, staff, voice.slot, at: timed.onset);
    if (stem == StemSide.down) {
      return Side.above;
    }
    wish = Side.below;
  }
  return wish;
}

/// What two bars together ask of a slur that crosses both, from what each
/// asks by [slurWish]. Above when either asks for it, so a slur over stems
/// that point both ways is above.
Side? bothWishes(Side? a, Side? b) =>
    a == Side.above || b == Side.above ? Side.above : a ?? b;

/// The side of a slur whose bars together ask for [wish]. A slur that
/// covers no chord is above.
Side slurSideFor(Side? wish) => wish ?? Side.above;

/// One end of a tie, or both, as one bar sees it.
sealed class TieEnd {
  const TieEnd({required this.owner, required this.side});

  /// The note the tie starts from, or for [TieArriving] the note it lands
  /// on.
  final Owner owner;

  /// The side the tie's arc bulges to.
  final Side side;
}

/// Both heads are in this bar.
final class TieWithin extends TieEnd {
  /// Makes a tie between two heads of this bar.
  const TieWithin({
    required this.from,
    required this.to,
    required super.owner,
    required super.side,
  });

  /// Where the tie starts, beside its first head.
  final BarAnchor from;

  /// Where the tie ends, beside its second head.
  final BarAnchor to;

  @override
  bool operator ==(Object other) =>
      other is TieWithin &&
      other.from == from &&
      other.to == to &&
      other.owner == owner &&
      other.side == side;

  @override
  int get hashCode => Object.hash(from, to, owner, side);
}

/// The tie leaves for note [to] in the next bar (`TieView.crossesBarline`).
final class TieLeaving extends TieEnd {
  /// Makes a tie that leaves this bar.
  const TieLeaving({
    required this.from,
    required this.to,
    required super.owner,
    required super.side,
  });

  /// Where the tie starts, beside its head in this bar.
  final BarAnchor from;

  /// The note in the next bar that the tie lands on.
  final NoteId to;

  @override
  bool operator ==(Object other) =>
      other is TieLeaving &&
      other.from == from &&
      other.to == to &&
      other.owner == owner &&
      other.side == side;

  @override
  int get hashCode => Object.hash(from, to, owner, side);
}

/// A tie from the previous bar lands on [note] (`StaffView.tiedIn`).
final class TieArriving extends TieEnd {
  /// Makes a tie that arrives in this bar.
  const TieArriving({
    required this.note,
    required this.to,
    required super.owner,
    required super.side,
  });

  /// The note the tie lands on.
  final NoteId note;

  /// Where the tie ends, beside [note]'s head.
  final BarAnchor to;

  @override
  bool operator ==(Object other) =>
      other is TieArriving &&
      other.note == note &&
      other.to == to &&
      other.owner == owner &&
      other.side == side;

  @override
  int get hashCode => Object.hash(note, to, owner, side);
}

/// No head to land on, which is a let-ring tie of [letRingLength].
final class TieOpen extends TieEnd {
  /// Makes a let-ring tie.
  const TieOpen({
    required this.from,
    required super.owner,
    required super.side,
  });

  /// Where the tie starts, beside its head.
  final BarAnchor from;

  @override
  bool operator ==(Object other) =>
      other is TieOpen &&
      other.from == from &&
      other.owner == owner &&
      other.side == side;

  @override
  int get hashCode => Object.hash(from, owner, side);
}

/// The tie ends of one staff of a bar, from `StaffView.ties` and
/// `StaffView.tiedIn`. Each anchor is the head's edge at its vertical
/// middle, a little outside it. A tie that lands on a chord with grace
/// notes stops before them instead, at the height of its head: the graces
/// and their slur stand where it would run, between the two heads. Each end reserves [tieRise] in [skyline]
/// from its head to the bar's edge, or between its two heads. [left] is the
/// bar's content start in bar space, where an arriving half tie begins.
List<TieEnd> tieEnds(
  StaffView view,
  Map<EventId, PlacedChord> chords,
  Skyline skyline, {
  required int staff,
  required List<double> xs,
  required double left,
}) {
  if (view.ties.isEmpty && view.tiedIn.isEmpty) {
    return const [];
  }
  final holders = _holders(view, chords);

  double x(BarAnchor anchor) => xs[anchor.slice] + anchor.dx;
  void reserve(double x0, double x1, double y, Side side) {
    skyline.reserve(
      side,
      x0,
      x1,
      clear: y,
      limit: side == Side.above ? y - tieRise : y + tieRise,
    );
  }

  final ends = <TieEnd>[];
  for (final tie in view.ties) {
    final placed = holders[tie.from]!;
    final side = _tieSide(placed.plan, tie.from);
    final owner = ElementOwner(NoteRef(placed.plan.timed.ref, tie.from));
    final from = _tieAnchor(placed, tie.from, staff: staff, leaving: true);
    if (_letsRing(tie, chords)) {
      ends.add(TieOpen(from: from, owner: owner, side: side));
      reserve(x(from), x(from) + letRingLength, from.dy, side);
      continue;
    }
    final target = tie.to!;
    if (tie.crossesBarline) {
      ends.add(
        TieLeaving(from: from, to: target.note, owner: owner, side: side),
      );
      reserve(x(from), xs.last, from.dy, side);
      continue;
    }
    final to = _tieAnchor(
      chords[target.event.id]!,
      target.note,
      staff: staff,
      leaving: false,
    );
    ends.add(TieWithin(from: from, to: to, owner: owner, side: side));
    final y = switch (side) {
      Side.above => math.min(from.dy, to.dy),
      Side.below => math.max(from.dy, to.dy),
    };
    reserve(x(from), x(to), y, side);
  }
  for (final note in view.tiedIn) {
    final placed = holders[note]!;
    final to = _tieAnchor(placed, note, staff: staff, leaving: false);
    ends.add(
      TieArriving(
        note: note,
        to: to,
        owner: ElementOwner(NoteRef(placed.plan.timed.ref, note)),
        side: _tieSide(placed.plan, note),
      ),
    );
    for (final side in Side.values) {
      reserve(left, x(to), to.dy, side);
    }
  }
  return ends;
}

/// The slice and right reach of every let-ring tie of [view]. The stub is
/// content to the right of its chord, like a dot or a flag, so spacing makes
/// room for it before the next slice.
List<({int slice, double right})> letRingReach(
  StaffView view,
  Map<EventId, PlacedChord> chords,
) {
  if (view.ties.isEmpty) {
    return const [];
  }
  final holders = _holders(view, chords);
  return [
    for (final tie in view.ties)
      if (_letsRing(tie, chords))
        if (holders[tie.from] case final placed?)
          (
            slice: placed.slice,
            right:
                placed.plan.headBoxes[tie.from]!.right +
                _tieGap +
                letRingLength,
          ),
  ];
}

/// The slice and left reach of every tie of [view] that ends in the bar it
/// started in, before the grace notes of the chord it lands on (see
/// [tieEnds]). The tie is content left of that chord, like its graces, so
/// spacing keeps it [letRingLength] long.
List<({int slice, double left})> gracedTieReach(
  StaffView view,
  Map<EventId, PlacedChord> chords,
) => [
  for (final tie in view.ties)
    if (tie.to case final target?
        when !tie.crossesBarline && _holds(chords, target))
      if (chords[target.event.id] case final placed?
          when placed.plan.graces.isNotEmpty)
        (
          slice: placed.slice,
          left: placed.plan.reach.left + _tieGap + letRingLength,
        ),
];

/// The slice and right reach of what every line starting in [view] starts
/// with: a tempo line's text, a pedal line's "Ped.", an octave line's glyph
/// and a trill line's sign. It is content right of the line's start, like a
/// dot or a flag, so spacing makes room for it before the next slice, and a
/// line that starts on a system's last beat has room for its text inside
/// the system.
List<({int slice, double right})> lineStartReach(
  MeasureView view,
  Map<EventId, PlacedChord> chords, {
  required List<Moment> times,
  required EngravingStyle style,
  required TextMeasurer text,
}) => [
  for (final segment in view.spanners)
    if (segment.startsHere &&
        view.staves.any(
          (staff) => staff.source.staff == segment.spanner.staff,
        ))
      ?_startReach(segment, chords, times: times, style: style, text: text),
];

/// The slice and right reach of what the line of [segment] starts with, or
/// null for a kind that starts with nothing.
({int slice, double right})? _startReach(
  SpannerSegment segment,
  Map<EventId, PlacedChord> chords, {
  required List<Moment> times,
  required EngravingStyle style,
  required TextMeasurer text,
}) {
  final kind = segment.spanner.kind;
  final width = switch (kind) {
    TempoLine(text: final label) =>
      text.measure(label, style.specOf(TextRole.expression)).width,
    OctaveLine() || PedalLine() || TrillLine() => _rowWidth(
      _startGlyphs(kind),
      style.font,
    ),
    Slur() || Glissando() || Hairpin() => null,
  };
  if (width == null) {
    return null;
  }
  final start = pieceStart(segment);
  final chord = start.event == null ? null : chords[start.event];
  final (:slice, :dx) = _lineStart(start, chord, times);
  return (slice: slice, right: dx + width);
}

/// The width the system head grows by when a tie, slur or octave line
/// arrives in the bar from an earlier system. An arriving tie or slur gets
/// a stub at least [letRingLength] long before the head it lands on. An
/// arriving octave line restates its glyph in parentheses, which ends at or
/// before the bar's first slice. Both start where the head glyphs end and
/// run through the bar's [lead] in front of its first slice.
double arrivingRoom(
  List<TieEnd> ends,
  List<SpannerPiece> pieces, {
  required List<double> xs,
  required double lead,
  required EngravingStyle style,
}) {
  final defaults = style.font.defaults;
  double shortfall(BarAnchor to, double inset) =>
      letRingLength - (xs[to.slice] + to.dx + lead - inset);
  return [
    0.0,
    for (final end in ends)
      if (end case TieArriving(:final to)) shortfall(to, _tieInset(defaults)),
    for (final piece in pieces)
      if (!piece.startsHere)
        switch (piece.kind) {
          Slur() => shortfall(piece.until, _inset(piece.kind, defaults)),
          OctaveLine() =>
            _inset(piece.kind, defaults) +
                _rowWidth(_restatedGlyphs(piece.kind), style.font) -
                lead,
          Hairpin() ||
          PedalLine() ||
          TrillLine() ||
          TempoLine() ||
          Glissando() => 0.0,
        },
  ].reduce(math.max);
}

double _tieInset(EngravingDefaults defaults) =>
    (defaults.tieMidpointThickness + defaults.tieEndpointThickness) / 2;

/// Whether [tie] has no head to land on, which is when the model gives it
/// no target, or its target's chord is in this bar but has no head of that
/// note.
bool _letsRing(TieView tie, Map<EventId, PlacedChord> chords) =>
    switch (tie.to) {
      null => true,
      final target => !tie.crossesBarline && !_holds(chords, target),
    };

/// The chord of [view] holding each note.
Map<NoteId, PlacedChord> _holders(
  StaffView view,
  Map<EventId, PlacedChord> chords,
) {
  final holders = <NoteId, PlacedChord>{};
  for (final voice in view.voices) {
    for (final timed in voice.events) {
      if (timed.event case ChordEvent(:final id, :final notes)) {
        final placed = chords[id];
        if (placed != null) {
          for (final note in notes) {
            holders[note.id] = placed;
          }
        }
      }
    }
  }
  return holders;
}

/// Whether the chord of [target] is in this bar and has its head.
bool _holds(Map<EventId, PlacedChord> chords, NoteRef target) =>
    chords[target.event.id]?.plan.headBoxes.containsKey(target.note) ?? false;

BarAnchor _tieAnchor(
  PlacedChord placed,
  NoteId note, {
  required int staff,
  required bool leaving,
}) {
  final plan = placed.plan;
  final head = plan.headBoxes[note]!;
  return (
    slice: placed.slice,
    dx: leaving
        ? head.right + _tieGap
        : (plan.graces.isEmpty ? head.left : -plan.reach.left) - _tieGap,
    staff: staff,
    dy: (head.top + head.bottom) / 2,
  );
}

/// The side a tie from [note] curves to. A single note curves away from its
/// stem. In a chord the lower half of the heads curve down, the upper half
/// up, and an odd middle head away from the stem.
Side _tieSide(ChordPlan plan, NoteId note) {
  final count = plan.heads.length;
  final index = plan.heads.indexWhere((head) => head.id == note);
  if (index < count ~/ 2) {
    return Side.below;
  }
  if (index > (count - 1) ~/ 2) {
    return Side.above;
  }
  return plan.stem == StemSide.up ? Side.below : Side.above;
}

/// Where a tie from [start] stops when its anchor is [stop]: there, and
/// never left of [start]. Spacing keeps the anchor right of [start]. Only
/// in a squeezed system, which is below its rods, can a tie that stops
/// before grace notes have its anchor left of the head it comes from, where
/// the graces then stand over that head.
SpPoint _tieStop(SpPoint start, SpPoint stop) =>
    SpPoint(math.max(stop.x, start.x), stop.y);

/// The ties of one system. A tie leaving it stops at [right] of its staff.
List<Drawable> placeTies(
  List<Framed<List<TieEnd>>> bars, {
  required double left,
  required List<double> right,
  required EngravingStyle style,
}) {
  final inset = _tieInset(style.font.defaults);
  final drawables = <Drawable>[];
  for (final (index, (:of, :frame)) in bars.indexed) {
    for (final end in of) {
      switch (end) {
        case TieWithin(:final from, :final to):
          final start = frame.at(from);
          drawables.add(
            _tie(
              start,
              _tieStop(start, frame.at(to)),
              side: end.side,
              owner: end.owner,
              style: style,
            ),
          );
        case TieLeaving(:final from, :final to):
          final start = frame.at(from);
          var stop = SpPoint(right[from.staff] - inset, start.y);
          if (bars.elementAtOrNull(index + 1) case (
            of: final nextEnds,
            frame: final nextFrame,
          )) {
            final arriving = nextEnds
                .whereType<TieArriving>()
                .where((end) => end.note == to)
                .firstOrNull;
            if (arriving != null) {
              stop = _tieStop(start, nextFrame.at(arriving.to));
            }
          }
          drawables.add(
            _tie(start, stop, side: end.side, owner: end.owner, style: style),
          );
        case TieArriving(:final to) when index == 0:
          final stop = frame.at(to);
          drawables.add(
            _tie(
              SpPoint(left + inset, stop.y),
              stop,
              side: end.side,
              owner: end.owner,
              style: style,
            ),
          );
        case TieArriving():
          break;
        case TieOpen(:final from):
          final start = frame.at(from);
          drawables.add(
            _tie(
              start,
              SpPoint(start.x + letRingLength, start.y),
              side: end.side,
              owner: end.owner,
              style: style,
            ),
          );
      }
    }
  }
  return drawables;
}

/// The tie of a grace note from its head [from] to the head [to] of the
/// same tone, or a let-ring tie when [to] is null. Both boxes are in one
/// space. It curves to [side], the one away from the grace stems, at the
/// style's grace scale.
CurveDraw graceTie(
  Box from,
  Box? to, {
  required Side side,
  required Owner owner,
  required EngravingStyle style,
}) {
  final scale = style.graceScale;
  final start = SpPoint(from.right + _tieGap * scale, _middle(from));
  final stop = to == null
      ? SpPoint(start.x + letRingLength * scale, start.y)
      : SpPoint(to.left - _tieGap * scale, _middle(to));
  return _tie(
    start,
    stop,
    side: side,
    owner: owner,
    style: style,
    scale: scale,
  );
}

/// The slur from the first grace chord of a principal to the principal,
/// on [side], the one away from the grace stems, drawn as LilyPond engraves
/// an acciaccatura's: a short, shallow arc from under the first grace that
/// ends against the principal's head and never runs under it.
///
/// What follows describes a slur below, where [from] and [to] are lowest
/// heads. A slur above is its mirror image: [from] and [to] are highest
/// heads, and every "under" and "lower" reads "over" and "higher".
///
/// It starts [_graceSlurDrop] spaces under [from], the first grace's lowest
/// head, a little right of its middle, and lower where that would put its
/// start within [_graceSlurClearance] of a ledger line, one of [ledgers],
/// which lie under that head, or of [ink]: then it starts that far under the
/// line. It ends
/// [_graceSlurEndGap] left of [to], the principal's lowest head, or of what
/// stands at that head's left or under it: a down stem whose left edge is
/// [stemLeft], or accidentals or ledger lines whose left edge is [before].
/// It ends a little below the head's middle, or, to a higher principal,
/// rising no more than the pitch does.
///
/// Its arc bulges square to the line between its ends, as LilyPond and
/// MuseScore bend a slur along its own slant, [_graceSlurArc] of that line's
/// length high and at most [_graceSlurRise], so a slur between heads far
/// apart in pitch is a shallow arc along its slant. It stays between its
/// ends' x, so a steep one cannot bulge past the first grace into the note
/// before.
///
/// Its end goes lower, as LilyPond tries lower ends until a slur clears
/// what it spans, while it passes closer than [_graceSlurClearance] to one
/// of three things. The first is the round of one of [heads], the heads of
/// the graces after the first, an ellipse in its box, which it passes
/// under. The second is a box of [under], their accidentals, which it
/// passes under too. The third is a drawable of [ink], the graces' stems,
/// flags, slashes and beams and the ledger lines through or over their
/// heads, which it clears on every side. So a slur from a grace below its
/// principal passes under the grace's flag and does not climb through it.
/// A grace more than a fourth from its principal stands further left for
/// that (`planChord`), so the slur still reaches the principal's head. From
/// a grace more than an octave below it ends under the principal instead.
/// Beside one of [heads] it stays [_graceSlurBeside] clear.
///
/// When [arching], which is when graces stand between the first and the
/// last, the arc can get deeper instead, by up to [_graceSlurDeepest]. Then
/// the slur dips under a low grace in the middle of the group and still
/// ends beside the principal. The deeper arc is taken when its depth costs
/// less than the drop of the end it saves.
CurveDraw graceSlur(
  Box from,
  Box to, {
  required Side side,
  required double? stemLeft,
  required double? before,
  required List<Box> heads,
  required List<Box> under,
  required List<Drawable> ink,
  required List<LineDraw> ledgers,
  required bool arching,
  required Owner owner,
  required EngravingStyle style,
}) {
  // A slur above is planned below in the mirror image and turned back
  // over.
  final above = side == Side.above;
  SpPoint turned(SpPoint at) => above ? SpPoint(at.x, -at.y) : at;
  Box box(Box of) => above ? Box(of.left, -of.bottom, of.right, -of.top) : of;
  final below = _graceSlurBelow(
    box(from),
    box(to),
    stemLeft: stemLeft,
    before: before,
    heads: heads.map(box).toList(),
    under: under.map(box).toList(),
    ink: ink,
    ledgers: ledgers,
    turned: turned,
    arching: arching,
    owner: owner,
    style: style,
  );
  return CurveDraw(
    start: turned(below.start),
    control1: turned(below.control1),
    control2: turned(below.control2),
    end: turned(below.end),
    endThickness: below.endThickness,
    midThickness: below.midThickness,
    ink: below.ink,
    owner: below.owner,
  );
}

/// The grace slur below [from] and [to] (see [graceSlur]). [ink] and
/// [ledgers] are read through [turned], which mirrors a point when the slur
/// drawn is the mirror image of this one.
CurveDraw _graceSlurBelow(
  Box from,
  Box to, {
  required double? stemLeft,
  required double? before,
  required List<Box> heads,
  required List<Box> under,
  required List<Drawable> ink,
  required List<LineDraw> ledgers,
  required SpPoint Function(SpPoint) turned,
  required bool arching,
  required Owner owner,
  required EngravingStyle style,
}) {
  final scale = style.graceScale;
  final defaults = style.font.defaults;
  final endThickness = defaults.slurEndpointThickness * scale;
  final midThickness = defaults.slurMidpointThickness * scale;
  final startX = from.left + from.width * _graceSlurStartAcross;
  var startY = from.bottom + _graceSlurDrop;
  final nearestFirst = [
    for (final ledger in [
      ...ledgers,
      for (final drawable in ink)
        if (drawable is LineDraw && drawable.ink == InkRole.ledgerLine)
          drawable,
    ])
      (line: ledger, y: turned(ledger.from).y),
  ]..sort((a, b) => a.y.compareTo(b.y));
  for (final (:line, :y) in nearestFirst) {
    final room = _graceSlurClearance + (line.thickness + endThickness) / 2;
    if ((y - startY).abs() < room &&
        startX > line.bounds.left - room &&
        startX < line.bounds.right + room) {
      startY = y + room;
    }
  }
  final start = SpPoint(startX, startY);
  final endX =
      [to.left, ?stemLeft, ?before].reduce(math.min) - _graceSlurEndGap;
  CurveDraw curve(double endY, double deeper) {
    final end = SpPoint(endX, endY);
    final dx = end.x - start.x;
    final dy = end.y - start.y;
    final length = math.sqrt(dx * dx + dy * dy);
    final height = math.min(_graceSlurArc * length, _graceSlurRise) + deeper;
    // Square to the line, toward larger y while the slur runs right. A
    // cubic's middle moves three quarters of its control points' move.
    final pull = height / 0.75 / length;
    // Kept between the ends, the curve never reaches past the first grace
    // into the note before it, nor under the principal past its end.
    double between(double x) => x.clamp(start.x, end.x);
    return CurveDraw(
      start: start,
      control1: SpPoint(
        between(start.x + dx / 4 - dy * pull),
        start.y + dy / 4 + dx * pull,
      ),
      control2: SpPoint(
        between(start.x + 3 * dx / 4 - dy * pull),
        start.y + 3 * dy / 4 + dx * pull,
      ),
      end: end,
      endThickness: endThickness,
      midThickness: midThickness,
      ink: InkRole.slur,
      owner: owner,
    );
  }

  final inner = (endThickness + midThickness) / 2;
  // Whether some point of [shape] comes closer than the clearance to the
  // round of one of [heads], an ellipse in its box, beside it or under it,
  // or passes over it, or does so to a box of [under], or comes that close
  // to a drawable of [ink].
  bool meets(CurveDraw shape) {
    for (var i = 1; i < _graceSlurPoints; i++) {
      final point = shape.pointAt(i / _graceSlurPoints);
      for (final (box, oval) in [
        for (final box in heads) (box, true),
        for (final box in under) (box, false),
      ]) {
        if (oval) {
          final room = _graceSlurBeside + inner;
          final nx =
              (2 * point.x - box.left - box.right) / (box.width + 2 * room);
          final ny =
              (2 * point.y - box.top - box.bottom) / (box.height + 2 * room);
          if (nx * nx + ny * ny < 1) {
            return true;
          }
        }
        if (point.x < box.left || point.x > box.right) {
          continue;
        }
        final across = (2 * point.x - box.left - box.right) / box.width;
        final bottom = oval
            ? _middle(box) + box.height / 2 * math.sqrt(1 - across * across)
            : box.bottom;
        if (point.y < bottom + _graceSlurClearance + inner) {
          return true;
        }
      }
      for (final drawable in ink) {
        if (drawable.distanceTo(turned(point)) < _graceSlurClearance + inner) {
          return true;
        }
      }
    }
    return false;
  }

  // To a higher principal it rises no more than the pitch does.
  final endY = math.max(
    _middle(to) + to.height * _graceSlurEndDepth,
    start.y + math.min(0, _middle(to) - _middle(from)),
  );
  // What an arc [deeper] than usual costs with its end as few steps lower
  // as clears everything, or null when that is [under] or more.
  ({double deeper, int steps, double cost})? fit(double deeper, double under) {
    for (var steps = 0; steps <= _graceSlurSteps; steps++) {
      final cost = steps * _graceSlurStep + deeper * _graceSlurDeepCost;
      if (cost >= under) {
        return null;
      }
      if (steps == _graceSlurSteps ||
          !meets(curve(endY + steps * _graceSlurStep, deeper))) {
        return (deeper: deeper, steps: steps, cost: cost);
      }
    }
    return null;
  }

  var best = fit(0, double.infinity)!;
  if (arching && best.cost > _graceSlurDeepGain) {
    final shallow = best;
    best = (deeper: 0, steps: best.steps, cost: best.cost - _graceSlurDeepGain);
    for (var i = 1; i * _graceSlurDeepen <= _graceSlurDeepest; i++) {
      best = fit(i * _graceSlurDeepen, best.cost) ?? best;
    }
    if (best.deeper == 0) {
      best = shallow;
    }
  }
  return curve(endY + best.steps * _graceSlurStep, best.deeper);
}

/// How much deeper a grace slur's arc gets at a time to pass under the
/// graces between its first and its last, and at most how much. A space of
/// depth costs [_graceSlurDeepCost] of what a space lower at the end costs,
/// and the cheapest arc is taken when it saves more than
/// [_graceSlurDeepGain] against the usual arc.
const double _graceSlurDeepen = 0.25;
const double _graceSlurDeepest = 2.5;
const double _graceSlurDeepCost = 0.5;
const double _graceSlurDeepGain = 0.5;

/// How far below a grace head a grace slur starts. LilyPond starts one
/// about half a space below.
const double _graceSlurDrop = 0.4;

/// Where across the first grace head a grace slur starts, from its left.
const double _graceSlurStartAcross = 0.6;

/// How far left of the principal's head, or of its down stem, accidentals
/// or ledger lines, a grace slur ends.
const double _graceSlurEndGap = 0.2;

/// How far below the middle of the principal's head a grace slur ends,
/// against the head's height.
const double _graceSlurEndDepth = 0.3;

/// A grace slur's arc height against its length, and its most.
const double _graceSlurArc = 0.15;
const double _graceSlurRise = 0.35;

/// How many points along a grace slur are tested against what it passes
/// under.
const int _graceSlurPoints = 32;

/// How far a grace slur's end is lowered at a time to pass under the graces
/// between, and at most how many times.
const double _graceSlurStep = 0.1;
const int _graceSlurSteps = 80;

/// Clear space between a grace slur's ink and the heads it passes under,
/// the stems, flags, slashes and beams it passes, and a ledger line it
/// starts under.
const double _graceSlurClearance = 0.2;

/// Clear space between a grace slur's ink and a head it passes beside,
/// where it climbs to its end.
const double _graceSlurBeside = 0.1;

double _middle(Box box) => (box.top + box.bottom) / 2;

/// A tie from [from] to [to], outside its own anchors by at most [tieRise]
/// at [scale].
CurveDraw _tie(
  SpPoint from,
  SpPoint to, {
  required Side side,
  required Owner owner,
  required EngravingStyle style,
  double scale = 1,
}) {
  final defaults = style.font.defaults;
  final rise = tieRise * scale;
  final clear = switch (side) {
    Side.above => math.min(from.y, to.y),
    Side.below => math.max(from.y, to.y),
  };
  return curveBetween(
    from,
    to,
    side: side,
    rise: rise,
    clear: clear,
    limit: side == Side.above ? clear - rise : clear + rise,
    endThickness: defaults.tieEndpointThickness * scale,
    midThickness: defaults.tieMidpointThickness * scale,
    ink: InkRole.tie,
    owner: owner,
  );
}

/// The part of one spanner inside one bar, resolved from the bar's
/// `SpannerSegment` alone.
final class SpannerPiece {
  /// Makes a piece.
  const SpannerPiece({
    required this.owner,
    required this.kind,
    required this.from,
    required this.until,
    required this.startsHere,
    required this.endsHere,
    required this.side,
    required this.clear,
    required this.limit,
    required this.textExtent,
    this.ground = const [],
  });

  /// The spanner the piece is part of.
  final SpannerOwner owner;

  /// The spanner's kind, which says how the piece is drawn.
  final SpannerKind kind;

  /// Where the piece starts in this bar, by [pieceStart].
  final BarAnchor from;

  /// Where the piece ends in this bar, by [pieceEnd].
  final BarAnchor until;

  /// Whether the spanner starts in this bar. Otherwise it runs in from the
  /// bar before.
  final bool startsHere;

  /// Whether the spanner ends in this bar. Otherwise it runs on past the
  /// barline.
  final bool endsHere;

  /// The same in every bar the spanner crosses.
  final Side side;

  /// The y, from the top line of the piece's staff, of the inner edge of
  /// the room this bar reserved for the piece. Everything the bar has on
  /// [side] over the piece's x range lies inside it, so a curve that stays
  /// outside it touches no note and no mark of this bar.
  final double clear;

  /// The y of the outer edge of that room. Nothing of the piece is drawn
  /// past it.
  final double limit;

  /// A tempo line's text as the bar measured it.
  final TextExtent? textExtent;

  /// What the bar has under a slur, for each slice from [from]'s to
  /// [until]'s. Empty for any other kind.
  final List<SlurGround> ground;

  @override
  bool operator ==(Object other) =>
      other is SpannerPiece &&
      other.owner == owner &&
      other.kind == kind &&
      other.from == from &&
      other.until == until &&
      other.startsHere == startsHere &&
      other.endsHere == endsHere &&
      other.side == side &&
      other.clear == clear &&
      other.limit == limit &&
      other.textExtent == textExtent &&
      _sameGround(other.ground, ground);

  @override
  int get hashCode => Object.hash(
    owner,
    kind,
    from,
    until,
    startsHere,
    endsHere,
    side,
    clear,
    limit,
    textExtent,
    Object.hashAll(ground),
  );
}

/// Whether [a] and [b] hold the same ground, slice by slice.
bool _sameGround(List<SlurGround> a, List<SlurGround> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

/// The spanner pieces of a bar, one per `SpannerSegment` on a visible
/// staff, in reservation order. Each reserves its room in the skyline of
/// its staff.
///
/// A slur takes its side from [slurSides] when it is there, and from this
/// bar's own stems otherwise.
List<SpannerPiece> spannerPieces(
  MeasureView view,
  List<Skyline> skylines,
  Map<EventId, PlacedChord> chords, {
  required Map<SpannerId, Side> slurSides,
  required List<Moment> times,
  required List<double> xs,
  required List<SliceReach> reach,
  required EngravingStyle style,
  required TextMeasurer text,
}) {
  final segments = <(SpannerSegment, int)>[];
  for (final segment in view.spanners) {
    final staff = view.staves.indexWhere(
      (staff) => staff.source.staff == segment.spanner.staff,
    );
    if (staff >= 0) {
      segments.add((segment, staff));
    }
  }
  final order = [
    for (var i = 0; i < segments.length; i++)
      (_rank(segments[i].$1.spanner.kind), i),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  return [
    for (final (_, index) in order)
      _piece(
        segments[index].$1,
        skylines[segments[index].$2],
        chords,
        side: _sideOf(segments[index].$1, view, chords, slurSides),
        staff: segments[index].$2,
        barLength: view.column.length,
        times: times,
        xs: xs,
        reach: reach,
        style: style,
        text: text,
      ),
  ];
}

/// The reservation order of the kinds.
int _rank(SpannerKind kind) => switch (kind) {
  Slur() => 0,
  Hairpin() => 1,
  OctaveLine() => 2,
  PedalLine() => 3,
  TrillLine() => 4,
  TempoLine() => 5,
  Glissando() => 6,
};

SpannerPiece _piece(
  SpannerSegment segment,
  Skyline sky,
  Map<EventId, PlacedChord> chords, {
  required Side side,
  required int staff,
  required Length barLength,
  required List<Moment> times,
  required List<double> xs,
  required List<SliceReach> reach,
  required EngravingStyle style,
  required TextMeasurer text,
}) {
  final spanner = segment.spanner;
  final kind = spanner.kind;
  final s = side == Side.above ? -1.0 : 1.0;
  final start = pieceStart(segment);
  final end = pieceEnd(segment, barLength);
  final startChord = start.event == null ? null : chords[start.event];
  final endChord = end.event == null ? null : chords[end.event];
  double free(double x0, double x1) =>
      sky.free(side, math.min(x0, x1), math.max(x0, x1));
  void reserve(double x0, double x1, double clear, double limit) =>
      sky.reserve(side, x0, x1, clear: clear, limit: limit);

  SpannerPiece piece({
    required BarAnchor from,
    required BarAnchor until,
    required double clear,
    required double limit,
    TextExtent? textExtent,
    List<SlurGround> ground = const [],
  }) => SpannerPiece(
    owner: SpannerOwner(spanner.id),
    kind: kind,
    from: from,
    until: until,
    startsHere: segment.startsHere,
    endsHere: segment.endsHere,
    side: side,
    clear: clear,
    limit: limit,
    textExtent: textExtent,
    ground: ground,
  );

  switch (kind) {
    case Slur():
      final (slice: fromSlice, dx: fromDx) = _lineStart(
        start,
        startChord,
        times,
      );
      final untilSlice = endChord?.slice ?? times.indexOf(end.at);
      final untilDx = endChord == null ? 0.0 : _centre(endChord.plan);
      final x0 = xs[fromSlice] + fromDx;
      final x1 = xs[untilSlice] + untilDx;
      Box? headsOf(PlacedChord? chord) =>
          chord?.plan.headsBox.shift(xs[chord.slice], 0);
      final ends = [?headsOf(startChord), ?headsOf(endChord)];
      // An end stands clear of its chord's whole heads box, which reaches
      // past the head's centre to a stem on its far side. The room covers
      // both boxes, so no end lies past its limit.
      final clear = free(
        ends.fold(math.min(x0, x1), (x, box) => math.min(x, box.left)),
        ends.fold(math.max(x0, x1), (x, box) => math.max(x, box.right)),
      );
      // An end stands [_slurGap] out from its chord, and its ink reaches
      // half the slur's thickness further.
      final limit =
          clear +
          s * math.max(slurRise, _slurGap + _inset(kind, style.font.defaults));
      double dy(PlacedChord? chord) {
        final heads = headsOf(chord);
        return heads == null
            ? clear + s * _slurGap
            : free(heads.left, heads.right) + s * _slurGap;
      }

      final from = (
        slice: fromSlice,
        dx: fromDx,
        staff: staff,
        dy: dy(startChord),
      );
      final until = (
        slice: untilSlice,
        dx: untilDx,
        staff: staff,
        dy: dy(endChord),
      );
      final ground = _groundOf(
        sky,
        side,
        fromSlice: fromSlice,
        untilSlice: untilSlice,
        from: segment.startsHere ? x0 : null,
        until: segment.endsHere ? x1 : null,
        xs: xs,
        reach: reach,
      );
      reserve(x0, x1, clear, limit);
      return piece(
        from: from,
        until: until,
        clear: clear,
        limit: limit,
        ground: ground,
      );
    case Glissando():
      final from = startChord == null
          ? (
              slice: times.indexOf(start.at),
              dx: 0.0,
              staff: staff,
              dy: yOfStep(4),
            )
          : (
              slice: startChord.slice,
              dx: startChord.plan.headsBox.right + _tieGap,
              staff: staff,
              dy: _middle(startChord.plan.headBoxes[segment.startNote]!),
            );
      final until = endChord == null
          ? (
              slice: times.indexOf(end.at),
              dx: 0.0,
              staff: staff,
              dy: yOfStep(4),
            )
          : (
              slice: endChord.slice,
              dx: endChord.plan.headsBox.left - _tieGap,
              staff: staff,
              dy: _middle(endChord.plan.headBoxes[segment.endNote]!),
            );
      return piece(from: from, until: until, clear: from.dy, limit: from.dy);
    case Hairpin() || OctaveLine() || PedalLine() || TrillLine() || TempoLine():
      final extent = kind is TempoLine
          ? text.measure(kind.text, style.specOf(TextRole.expression))
          : null;
      final room = _roomOf(kind, style, extent)!;
      final (slice: fromSlice, dx: fromDx) = _lineStart(
        start,
        startChord,
        times,
      );
      final untilSlice = segment.endsHere
          ? endChord?.slice ?? times.indexOf(end.at)
          : times.length - 1;
      final untilDx = endChord != null
          ? _centre(endChord.plan)
          : segment.endsHere
          ? -_endPad
          : 0.0;
      final x0 = xs[fromSlice] + fromDx;
      final x1 = xs[untilSlice] + untilDx;
      final clear = free(x0, x1);
      final limit = clear + s * (_lineGap + room.bottom - room.top);
      reserve(x0, x1, clear, limit);
      return piece(
        from: (slice: fromSlice, dx: fromDx, staff: staff, dy: clear),
        until: (slice: untilSlice, dx: untilDx, staff: staff, dy: clear),
        clear: clear,
        limit: limit,
        textExtent: extent,
      );
  }
}

/// What [sky] has on [side] at each slice from [fromSlice] to [untilSlice]
/// and between them. The outline starts at [from] and ends at [until]
/// where the slur does, and takes the whole of its first or last slice
/// otherwise.
List<SlurGround> _groundOf(
  Skyline sky,
  Side side, {
  required int fromSlice,
  required int untilSlice,
  required double? from,
  required double? until,
  required List<double> xs,
  required List<SliceReach> reach,
}) {
  final edges = <double>[];
  for (var slice = fromSlice; slice <= untilSlice; slice++) {
    final left = slice == fromSlice && from != null
        ? from
        : xs[slice] - reach[slice].left;
    final right = slice == untilSlice && until != null
        ? until
        : xs[slice] + reach[slice].right;
    final start = edges.isEmpty ? left : math.max(left, edges.last);
    edges
      ..add(start)
      ..add(math.max(right, start));
  }
  if (edges.isEmpty) {
    return const [];
  }
  final frees = sky.frees(side, edges);
  return [
    for (var slice = fromSlice; slice <= untilSlice; slice++)
      (
        left: edges[2 * (slice - fromSlice)] - xs[slice],
        right: edges[2 * (slice - fromSlice) + 1] - xs[slice],
        at: frees[2 * (slice - fromSlice)],
        after: frees[math.min(2 * (slice - fromSlice) + 1, frees.length - 1)],
      ),
  ];
}

/// Where a piece starts in its bar, as its slice and the offset from that
/// slice's line, from where [pieceStart] put it and the [chord] it anchors
/// on. A piece anchored on a chord starts at the chord's centre. The others
/// start on the line.
({int slice, double dx}) _lineStart(
  ({Moment at, EventId? event}) start,
  PlacedChord? chord,
  List<Moment> times,
) => (
  slice: chord?.slice ?? times.indexOf(start.at),
  dx: chord == null ? 0.0 : _centre(chord.plan),
);

/// The side the piece of [segment] in the bar of [view] reserves on and is
/// drawn on. It is the same in every bar the spanner crosses.
///
/// A slur's side comes from the slur or its voice ([slurOwnSide]), or else
/// from the stems of every chord it covers. A bar sees only its own stems,
/// and a slur given one side in a stems-up bar and the other in a
/// stems-down bar would have room on neither. So a slur that crosses a
/// barline takes the side [slurSides] holds for it, which `SheetLayout`
/// decides over all its bars before it lays out any of them. A slur inside
/// one bar is not in [slurSides] and takes the side its bar asks for.
Side _sideOf(
  SpannerSegment segment,
  MeasureView view,
  Map<EventId, PlacedChord> chords,
  Map<SpannerId, Side> slurSides,
) {
  final spanner = segment.spanner;
  return switch (spanner.kind) {
    Slur() =>
      slurOwnSide(spanner) ??
          slurSides[spanner.id] ??
          slurSideFor(slurWish(segment, view, chords)),
    OctaveLine(:final shift) => shift.octaves > 0 ? Side.above : Side.below,
    Hairpin() || PedalLine() => Side.below,
    TrillLine() || TempoLine() || Glissando() => Side.above,
  };
}

/// The x of the middle of a chord's heads against its slice line.
double _centre(ChordPlan plan) =>
    (plan.headsBox.left + plan.headsBox.right) / 2;

/// The vertical extent of everything a line of [kind] can draw, from its
/// baseline. Every piece of the kind reserves it, so a continuation's
/// restated glyph has room too.
({double top, double bottom})? _roomOf(
  SpannerKind kind,
  EngravingStyle style,
  TextExtent? extent,
) {
  final font = style.font;
  final defaults = font.defaults;
  switch (kind) {
    case Slur() || Glissando():
      return null;
    case Hairpin():
      final height = _hairpinOpening + defaults.hairpinThickness;
      return (top: -height / 2, bottom: height / 2);
    case OctaveLine(:final shift):
      return _glyphRoom(font, [
        _octaveGlyph(shift),
        Glyph.octaveParensLeft,
        Glyph.octaveParensRight,
      ], lineThickness: defaults.octaveLineThickness);
    case PedalLine():
      return _glyphRoom(font, [
        Glyph.keyboardPedalPed,
      ], lineThickness: defaults.pedalLineThickness);
    case TrillLine():
      return _glyphRoom(font, [Glyph.ornamentTrill, Glyph.wiggleTrill]);
    case TempoLine():
      return (top: -extent!.ascent, bottom: extent.descent);
  }
}

/// The vertical union of [glyphs] on one baseline, and of a line
/// [lineThickness] thick on it.
({double top, double bottom}) _glyphRoom(
  SmuflFont font,
  List<Glyph> glyphs, {
  double lineThickness = 0,
}) {
  var top = -lineThickness / 2;
  var bottom = lineThickness / 2;
  for (final glyph in glyphs) {
    top = math.min(top, font[glyph].box.top);
    bottom = math.max(bottom, font[glyph].box.bottom);
  }
  return (top: top, bottom: bottom);
}

Glyph _octaveGlyph(OctaveShift shift) => switch (shift) {
  OctaveShift.up8 => Glyph.ottavaAlta,
  OctaveShift.down8 => Glyph.ottavaBassaVb,
  OctaveShift.up15 => Glyph.quindicesimaAlta,
  OctaveShift.down15 => Glyph.quindicesimaBassaMb,
  OctaveShift.up22 => Glyph.ventiduesimaAlta,
  OctaveShift.down22 => Glyph.ventiduesimaBassaMb,
};

/// The glyphs a line of [kind] starts with at its own start. A tempo line
/// starts with text instead.
List<Glyph> _startGlyphs(SpannerKind kind) => switch (kind) {
  OctaveLine(:final shift) => [_octaveGlyph(shift)],
  PedalLine() => const [Glyph.keyboardPedalPed],
  TrillLine() => const [Glyph.ornamentTrill],
  Slur() || Hairpin() || TempoLine() || Glissando() => const [],
};

/// The glyphs a line of [kind] restates when it continues onto a new system.
List<Glyph> _restatedGlyphs(SpannerKind kind) => switch (kind) {
  OctaveLine(:final shift) => [
    Glyph.octaveParensLeft,
    _octaveGlyph(shift),
    Glyph.octaveParensRight,
  ],
  Slur() ||
  Hairpin() ||
  PedalLine() ||
  TrillLine() ||
  TempoLine() ||
  Glissando() => const [],
};

/// Where the piece of [segment] starts in its bar, and on which event.
///
/// A segment's `to` is already `Score.endOf` its spanner.
({Moment at, EventId? event}) pieceStart(SpannerSegment segment) {
  if (!segment.startsHere) {
    return (at: Moment.zero, event: null);
  }
  final on = segment.startsOn;
  return (at: on?.onset ?? segment.from, event: on?.event.id);
}

/// Where the piece of [segment] ends in its bar, and on which event.
({Moment at, EventId? event}) pieceEnd(
  SpannerSegment segment,
  Length barLength,
) {
  if (!segment.endsHere) {
    return (at: Moment.zero + barLength, event: null);
  }
  final on = segment.endsOn;
  return (at: on?.onset ?? segment.to, event: on?.event.id);
}

/// The spanners of one system.
///
/// Pieces of one spanner in consecutive bars form one run. A run starts at
/// its first piece's `from` when that piece `startsHere`, else at [left],
/// and ends at its last piece's `until` when that piece `endsHere`, else
/// at [right] of its staff.
///
/// A line is straight across its run, at the outermost baseline its pieces
/// ask for, which is inside the room every one of them reserved or further
/// out and never past the system's band. Every x stays inside [left] to
/// [right] of its staff, and a cut end stops inside them by its ink's half
/// thickness.
List<Drawable> placeSpanners(
  List<Framed<List<SpannerPiece>>> bars, {
  required double left,
  required List<double> right,
  required EngravingStyle style,
}) => [
  for (final run in _runs(bars))
    ..._placeRun(
      run,
      left: left,
      right: right[run.first.piece.from.staff],
      style: style,
    ),
];

typedef _Placed = ({SpannerPiece piece, BarFrame frame});

/// The pieces of [bars] grouped by spanner. A piece continues the run of
/// the same spanner in the bar before, and starts one otherwise.
List<List<_Placed>> _runs(List<Framed<List<SpannerPiece>>> bars) {
  final runs = <List<_Placed>>[];
  var open = <SpannerOwner, List<_Placed>>{};
  for (final (:of, :frame) in bars) {
    final next = <SpannerOwner, List<_Placed>>{};
    for (final piece in of) {
      final run = open[piece.owner] ?? <_Placed>[];
      if (run.isEmpty) {
        runs.add(run);
      }
      run.add((piece: piece, frame: frame));
      next[piece.owner] = run;
    }
    open = next;
  }
  return runs;
}

List<Drawable> _placeRun(
  List<_Placed> run, {
  required double left,
  required double right,
  required EngravingStyle style,
}) {
  final first = run.first;
  final last = run.last;
  final piece = first.piece;
  final kind = piece.kind;
  final owner = piece.owner;
  final side = piece.side;
  final font = style.font;
  final defaults = font.defaults;
  final top = first.frame.tops[piece.from.staff];

  final inset = _inset(kind, defaults);
  final lo = left + inset;
  final hi = math.max(lo, right - inset);
  double within(double x) => math.max(lo, math.min(hi, x));
  final startX = within(
    piece.startsHere
        ? first.frame.hold(first.frame.at(piece.from).x, (
            start: 0,
            end: _startWidth(piece, font),
          ))
        : lo,
  );
  final endX = math.max(
    startX,
    within(last.piece.endsHere ? last.frame.at(last.piece.until).x : hi),
  );

  var limit = piece.limit;
  for (final (:piece, frame: _) in run) {
    limit = side == Side.above
        ? math.min(limit, piece.limit)
        : math.max(limit, piece.limit);
  }
  limit += top;

  switch (kind) {
    case Slur(:final dashed):
      return [
        slurOver(
          SpPoint(startX, first.frame.at(piece.from).y),
          SpPoint(endX, last.frame.at(last.piece.until).y),
          side: side,
          rise: slurRise,
          limit: limit,
          under: [
            for (final (:piece, :frame) in run)
              ..._obstacles(piece, frame, top),
          ],
          fromCut: !piece.startsHere,
          toCut: !last.piece.endsHere,
          endThickness: defaults.slurEndpointThickness,
          midThickness: defaults.slurMidpointThickness,
          owner: owner,
          dashed: dashed,
        ),
      ];
    case Glissando():
      return [
        LineDraw(
          SpPoint(startX, first.frame.at(piece.from).y),
          SpPoint(endX, last.frame.at(last.piece.until).y),
          thickness: defaults.stemThickness,
          ink: InkRole.glissando,
          owner: owner,
        ),
      ];
    case Hairpin(:final crescendo):
      final room = _roomOf(kind, style, null)!;
      final centre = limit - room.bottom;
      double half({required bool point, required bool cut}) => cut
          ? _hairpinOpening / 4
          : point
          ? 0.0
          : _hairpinOpening / 2;
      final startHalf = half(point: crescendo, cut: !piece.startsHere);
      final endHalf = half(point: !crescendo, cut: !last.piece.endsHere);
      return [
        for (final sign in const [-1, 1])
          LineDraw(
            SpPoint(startX, centre + sign * startHalf),
            SpPoint(endX, centre + sign * endHalf),
            thickness: defaults.hairpinThickness,
            ink: InkRole.hairpin,
            owner: owner,
          ),
      ];
    case OctaveLine():
      final room = _roomOf(kind, style, null)!;
      final baseline = _baselineOf(room, side, limit);
      final (glyphs, edge) = _glyphRow(
        piece.startsHere ? _startGlyphs(kind) : _restatedGlyphs(kind),
        x: startX,
        baseline: baseline,
        font: font,
        ink: InkRole.octaveLine,
        owner: owner,
      );
      final lineY = baseline + (room.top + room.bottom) / 2;
      final lineStart = edge + _startGap;
      return [
        ...glyphs,
        if (lineStart < endX)
          LineDraw(
            SpPoint(lineStart, lineY),
            SpPoint(endX, lineY),
            thickness: defaults.octaveLineThickness,
            ink: InkRole.octaveLine,
            dash: LineDash.dashed,
            owner: owner,
          ),
        if (last.piece.endsHere)
          LineDraw(
            SpPoint(endX, lineY),
            SpPoint(
              endX,
              baseline + (side == Side.above ? room.bottom : room.top),
            ),
            thickness: defaults.octaveLineThickness,
            ink: InkRole.octaveLine,
            owner: owner,
          ),
      ];
    case PedalLine():
      final room = _roomOf(kind, style, null)!;
      final baseline = _baselineOf(room, side, limit);
      var lineStart = startX;
      final glyphs = <GlyphDraw>[];
      if (piece.startsHere) {
        final (row, edge) = _glyphRow(
          _startGlyphs(kind),
          x: startX,
          baseline: baseline,
          font: font,
          ink: InkRole.pedal,
          owner: owner,
        );
        glyphs.addAll(row);
        lineStart = edge + _startGap;
      }
      return [
        ...glyphs,
        if (lineStart < endX)
          LineDraw(
            SpPoint(lineStart, baseline),
            SpPoint(endX, baseline),
            thickness: defaults.pedalLineThickness,
            ink: InkRole.pedal,
            owner: owner,
          ),
        if (last.piece.endsHere)
          LineDraw(
            SpPoint(endX, baseline),
            SpPoint(endX, baseline + room.top),
            thickness: defaults.pedalLineThickness,
            ink: InkRole.pedal,
            owner: owner,
          ),
      ];
    case TrillLine():
      final room = _roomOf(kind, style, null)!;
      final baseline = _baselineOf(room, side, limit);
      var runStart = startX;
      final glyphs = <GlyphDraw>[];
      if (piece.startsHere) {
        final (row, edge) = _glyphRow(
          _startGlyphs(kind),
          x: startX,
          baseline: baseline,
          font: font,
          ink: InkRole.ornament,
          owner: owner,
        );
        glyphs.addAll(row);
        runStart = edge + _startGap;
      }
      final wiggle = font[Glyph.wiggleTrill];
      runStart = math.max(runStart, left - wiggle.box.left);
      final count =
          ((endX - runStart - wiggle.box.right) / wiggle.advance).floor() + 1;
      return [
        ...glyphs,
        if (count >= 1)
          GlyphRunDraw(
            Glyph.wiggleTrill,
            from: SpPoint(runStart, baseline),
            to: SpPoint(runStart + count * wiggle.advance, baseline),
            count: count,
            bounds: Box(
              runStart + wiggle.box.left,
              baseline + wiggle.box.top,
              runStart + (count - 1) * wiggle.advance + wiggle.box.right,
              baseline + wiggle.box.bottom,
            ),
            ink: InkRole.ornament,
            owner: owner,
          ),
      ];
    case TempoLine(:final text):
      final extent = piece.textExtent!;
      final baseline = limit + extent.ascent;
      var lineStart = startX;
      TextDraw? label;
      if (piece.startsHere && text.isNotEmpty) {
        label = TextDraw(
          text,
          SpPoint(startX, baseline),
          spec: style.specOf(TextRole.expression),
          bounds: extent.boxAt(startX, baseline),
          ink: InkRole.tempo,
          owner: owner,
        );
        lineStart = startX + extent.width + _startGap;
      }
      final lineY = baseline - extent.ascent / 2;
      return [
        ?label,
        if (lineStart < endX)
          LineDraw(
            SpPoint(lineStart, lineY),
            SpPoint(endX, lineY),
            thickness: defaults.octaveLineThickness,
            ink: InkRole.tempo,
            dash: LineDash.dashed,
            owner: owner,
          ),
      ];
  }
}

/// What [piece]'s bar has under a slur, at the x [frame] gives its slices,
/// on the staff whose top line is at [top].
Iterable<SlurObstacle> _obstacles(
  SpannerPiece piece,
  BarFrame frame,
  double top,
) sync* {
  final ground = piece.ground;
  for (final (index, here) in ground.indexed) {
    final x = frame.xs[piece.from.slice + index];
    yield (left: x + here.left, right: x + here.right, edge: top + here.at);
    if (index + 1 < ground.length) {
      yield (
        left: x + here.right,
        right: frame.xs[piece.from.slice + index + 1] + ground[index + 1].left,
        edge: top + here.after,
      );
    }
  }
}

/// Half the thickness of a run's ink, which a cut end stays inside the
/// band by.
double _inset(SpannerKind kind, EngravingDefaults defaults) => switch (kind) {
  Slur() =>
    (defaults.slurMidpointThickness + defaults.slurEndpointThickness) / 2,
  Glissando() => defaults.stemThickness / 2,
  Hairpin() => defaults.hairpinThickness / 2,
  OctaveLine() || TempoLine() => defaults.octaveLineThickness / 2,
  PedalLine() => defaults.pedalLineThickness / 2,
  TrillLine() => 0,
};

/// The width of what the line of [piece] starts with, which a squeezed bar
/// holds inside it. 0 for a kind that starts with nothing.
double _startWidth(SpannerPiece piece, SmuflFont font) => switch (piece.kind) {
  TempoLine() => piece.textExtent!.width,
  OctaveLine() ||
  PedalLine() ||
  TrillLine() => _rowWidth(_startGlyphs(piece.kind), font),
  Slur() || Glissando() || Hairpin() => 0,
};

/// The baseline that puts [room]'s outer edge at [limit].
double _baselineOf(
  ({double top, double bottom}) room,
  Side side,
  double limit,
) => side == Side.above ? limit - room.top : limit - room.bottom;

/// The width of [glyphs] laid out by their advances, to the right edge of
/// the last one's ink.
double _rowWidth(List<Glyph> glyphs, SmuflFont font) {
  var width = 0.0;
  for (final (index, glyph) in glyphs.indexed) {
    final metrics = font[glyph];
    width += index == glyphs.length - 1 ? metrics.box.right : metrics.advance;
  }
  return width;
}

/// [glyphs] laid out by their advances from [x] on [baseline], and the
/// right edge of their ink. The bar made room for the row where it starts,
/// through [lineStartReach] or [arrivingRoom], so nothing moves it.
(List<GlyphDraw>, double) _glyphRow(
  List<Glyph> glyphs, {
  required double x,
  required double baseline,
  required SmuflFont font,
  required InkRole ink,
  required Owner owner,
}) {
  var at = x;
  final row = <GlyphDraw>[];
  for (final glyph in glyphs) {
    final metrics = font[glyph];
    final origin = SpPoint(at, baseline);
    row.add(glyphAt(font, glyph, origin, ink: ink, owner: owner));
    at += metrics.advance;
  }
  return (row, row.last.bounds.right);
}

/// A bar under a volta bracket.
typedef VoltaStub = ({
  /// "1.", "1, 2." and so on, from `Volta.endings`.
  String label,

  /// The label as the bar measured it.
  TextExtent extent,

  /// From `MeasureView.voltaStarts`. The bracket's left hook and label go
  /// here.
  bool starts,

  bool ends,

  /// From `Volta.open`. No right hook where the bracket ends.
  bool open,

  /// The y of the bracket's line from the top staff's top line, clear of
  /// everything else the bar has above that staff.
  double dy,

  /// How far the hooks reach down from the line. Enough for the label.
  double hook,
});

/// The label of a volta, "1.", "1, 2." and so on, as the bar measured it.
typedef VoltaLabel = ({String text, TextExtent extent});

/// The label of the volta [view] is under, or null when it is under none.
VoltaLabel? voltaLabel(
  MeasureView view,
  EngravingStyle style,
  TextMeasurer text,
) {
  final volta = view.column.volta;
  if (volta == null) {
    return null;
  }
  final label = '${volta.endings.join(', ')}.';
  return (
    text: label,
    extent: text.measure(label, style.specOf(TextRole.volta)),
  );
}

/// The least width of the bar a volta starts in that holds [label] between
/// the bracket's hooks, or 0 when no volta starts in [view]. The bracket of
/// a volta one bar long ends with the bar, so the label has no other room.
double voltaLabelRoom(MeasureView view, VoltaLabel? label) =>
    label == null || !view.voltaStarts ? 0 : label.extent.width + 2 * _voltaPad;

/// The bar's volta stub, or null when [label] is null, which is when the
/// bar is under no volta. Reserves the bracket and its label above [top],
/// outside everything placed before and outside the bar's heads, which
/// reach [headAbove] above the staff and are not in the skyline. [left] is
/// the bar's content start in bar space.
VoltaStub? voltaStub(
  MeasureView view,
  Skyline top, {
  required List<double> xs,
  required double left,
  required double headAbove,
  required VoltaLabel? label,
  required EngravingStyle style,
}) {
  if (label == null) {
    return null;
  }
  final extent = label.extent;
  final hook = math.max(
    _voltaHook,
    extent.ascent + extent.descent + 2 * _voltaPad,
  );
  final free = math.min(top.freeAbove(left, xs.last), -headAbove);
  final dy = free - _lineGap - hook;
  top.add(
    Box(
      left,
      dy - style.font.defaults.repeatEndingLineThickness / 2,
      xs.last,
      free,
    ),
  );
  return (
    label: label.text,
    extent: extent,
    starts: view.voltaStarts,
    ends: view.voltaEnds,
    open: view.column.volta!.open,
    dy: dy,
    hook: hook,
  );
}

/// The volta brackets of one system, above its top staff.
List<Drawable> placeVoltas(
  List<Framed<VoltaStub?>> bars, {
  required EngravingStyle style,
}) {
  final thickness = style.font.defaults.repeatEndingLineThickness;
  final drawables = <Drawable>[];
  var bracket = <Framed<VoltaStub>>[];

  void close() {
    if (bracket.isEmpty) {
      return;
    }
    final first = bracket.first;
    final last = bracket.last;
    final x0 = first.frame.left;
    final x1 = last.frame.barline;
    final dy =
        first.frame.tops.first +
        bracket.map((bar) => bar.of.dy).reduce(math.min);
    drawables.add(
      LineDraw(
        SpPoint(x0, dy),
        SpPoint(x1, dy),
        thickness: thickness,
        ink: InkRole.volta,
      ),
    );
    if (first.of.starts) {
      final hookX = x0 + thickness / 2;
      drawables.add(
        LineDraw(
          SpPoint(hookX, dy),
          SpPoint(hookX, dy + first.of.hook),
          thickness: thickness,
          ink: InkRole.volta,
        ),
      );
      final extent = first.of.extent;
      final x = x0 + _voltaPad;
      final baseline = dy + _voltaPad + extent.ascent;
      drawables.add(
        TextDraw(
          first.of.label,
          SpPoint(x, baseline),
          spec: style.specOf(TextRole.volta),
          bounds: extent.boxAt(x, baseline),
          ink: InkRole.volta,
        ),
      );
    }
    if (last.of.ends && !last.of.open) {
      final hookX = x1 - thickness / 2;
      drawables.add(
        LineDraw(
          SpPoint(hookX, dy),
          SpPoint(hookX, dy + last.of.hook),
          thickness: thickness,
          ink: InkRole.volta,
        ),
      );
    }
    bracket = [];
  }

  for (final (:of, :frame) in bars) {
    if (of == null) {
      close();
      continue;
    }
    if (of.starts) {
      close();
    }
    bracket.add((of: of, frame: frame));
  }
  close();
  return drawables;
}

/// The crescent from [from] to [to], bulging to [side].
///
/// The arc's rise grows with its length up to [rise]. It is then raised
/// until the middle half of the curve lies outside [clear], and clamped so
/// its outer edge never passes [limit]. Both are a y in the points' space.
/// [clear] is the inner edge of the room the bars under the curve reserved,
/// and [limit] its outer edge.
CurveDraw curveBetween(
  SpPoint from,
  SpPoint to, {
  required Side side,
  required double rise,
  required double clear,
  required double limit,
  required double endThickness,
  required double midThickness,
  required InkRole ink,
  required Owner owner,
  bool dashed = false,
}) {
  final s = side == Side.above ? -1.0 : 1.0;
  double o(double y) => s * y;
  final allowance = (midThickness + endThickness) / 2;
  final span = (to.x - from.x).abs();
  double base(double t) {
    final u = 1 - t;
    return (u * u * u + 3 * u * u * t) * from.y +
        (3 * u * t * t + t * t * t) * to.y;
  }

  final d0 = math.min(rise, span / 4) / _pull(0.5);
  final dClear = math.max(
    0,
    (o(clear) + allowance - math.min(o(base(0.25)), o(base(0.75)))) /
        _pull(0.25),
  );
  final dMax = math.max(
    0,
    (o(limit) - allowance - math.max(o(from.y), o(to.y))) / _pull(0.5),
  );
  final d = math.min(math.max(d0, dClear), dMax);
  return CurveDraw(
    start: from,
    control1: SpPoint(from.x + (to.x - from.x) / 4, from.y + s * d),
    control2: SpPoint(from.x + 3 * (to.x - from.x) / 4, to.y + s * d),
    end: to,
    endThickness: endThickness,
    midThickness: midThickness,
    ink: ink,
    dashed: dashed,
    owner: owner,
  );
}

/// How far the curve at [t] moves when both control points move one unit,
/// `3t(1 - t)`. It peaks at the middle and is least over the middle half at
/// its ends.
double _pull(double t) => 3 * t * (1 - t);
