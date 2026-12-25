/// Chords and rests. Heads, accidentals, dots, stems, flags, ledger lines and
/// grace notes. Not exported.
///
/// A chord is planned before spacing (which glyphs, on which steps, on
/// which side of the stem, how wide) and placed after it (against which
/// slice). The plan carries its reach, so spacing keeps slices apart
/// without knowing what a chord is.
library;

import 'dart:math' as math;

import 'package:khuur_score_model/khuur_score_model.dart';

import 'bar_space.dart';
import 'beams.dart';
import 'drawable.dart';
import 'geometry.dart';
import 'glyphs.dart';
import 'ink.dart';
import 'signatures.dart';
import 'smufl_font.dart';
import 'spacing.dart';
import 'spanners.dart';
import 'style.dart';
import 'value_glyphs.dart';

/// The way a stem points from its heads.
enum StemSide {
  /// Up, with the stem on the heads' right.
  up,

  /// Down, with the stem on the heads' left.
  down,
}

/// Length of a stem beyond its far head, in staff spaces.
const double stemLength = 3.5;

const double _accidentalGap = 0.25;
const double _accidentalClearance = 0.1;
const double _dotGap = 0.5;
const double _dotSpacing = 0.25;

/// Clear space between the last grace and its principal, and between
/// graces. LilyPond leaves about 0.45 between a grace's flag or stem and
/// its principal, as MuseScore's `graceToMainNoteDist` does, and the grace
/// slur ends beside the principal's head, so a grace within a fourth of its
/// principal needs no more room.
const double _graceGap = 0.5;
const double _graceSpacing = 0.5;

/// How far apart in pitch the first grace and its principal can be at
/// [_graceGap], a fourth, and at most how much further left the graces
/// stand for a wider leap, both in staff spaces. They stand a space further
/// left for each space of pitch past the fourth. The grace slur then has
/// about as much room across as it climbs or falls, so it slants at about
/// 45 degrees to the principal's head. At [_graceGap] it would stand
/// upright beside the grace's flag, or hang steeply from a grace above. The
/// slur of graces that stem down starts nearer the principal, so it is
/// steeper, at most about 60 degrees. The most is reached an octave apart,
/// and past it the slur gets steeper.
const double _graceLeapFree = 1.5;
const double _graceLeapRoom = 2;

/// The slash of the first acciaccatura of a beamed run. As in MuseScore's
/// `TLayout::layoutStemSlash`, it starts half a grace head left of the
/// stem's right edge and runs up to the right at `stemSlashAngle`,
/// [_slashAngle], less half the beam's slant. MuseScore starts it a fixed
/// 1.32 grace spaces from the tip and makes it 2 spaces long, which in this
/// layout's closer graces crosses the next stem and, under three or more
/// beams, starts inside them. So it starts [_slashUnder] grace spaces under
/// the beam's inner edge and ends [_slashOver] grace spaces over its outer
/// edge, and where that would reach the next stem it ends [_slashStemGap]
/// grace spaces short of it, steeper.
const double _slashUnder = 0.5;
const double _slashOver = 0.5;
const double _slashAngle = 40 * math.pi / 180;
const double _slashStemGap = 0.3;

/// How far a tremolo's strokes sit from the far head along the stem, and
/// how far the stem's tip, a flag or a beam stays clear of them.
const double _tremoloRise = 2;
const double _tremoloClearance = 0.5;

/// Whether a chord's value has a stem, and whether the chord draws it or
/// leaves it to its beam.
enum _Stemming { none, drawn, byBeam }

/// One notehead as planned.
final class HeadPlan {
  /// Plans one head. [accidental] defaults to none and [cautionary] to false.
  const HeadPlan({
    required this.id,
    required this.glyph,
    required this.step,
    required this.column,
    this.accidental,
    this.cautionary = false,
    required this.ink,
  });

  /// The note this head draws.
  final NoteId id;

  /// The notehead glyph.
  final Glyph glyph;

  /// Staff step, 0 at the bottom line. A pitched note takes it from
  /// `Clef.staffStepOf` of its written pitch (`StaffView.writtenPitches`,
  /// under the clef in effect at its onset). A drum note takes it from its
  /// kit sound's position.
  final int step;

  /// 0 for a head on its own side of the stem. A head a second or less from
  /// one there stands in column 1, across the stem, and one that close to a
  /// head in each of those in column 2, beyond column 1, and so on outward.
  final int column;

  /// The accidental printed before the head, or null for none.
  final Glyph? accidental;

  /// Print the accidental in parentheses.
  final bool cautionary;

  /// [InkRole.outOfRange] for a note outside its instrument's range.
  final InkRole ink;
}

/// A chord planned against its own slice line. The plan holds the chord's
/// drawables, made once. Placing wraps them against a slice, and a beam
/// reads the stem off them.
final class ChordPlan {
  const ChordPlan._(
    this._ink,
    this._before,
    this._after, {
    required this.timed,
    required this.chord,
    required this.stem,
    required this.heads,
    required this.reach,
    required this.graceStem,
  });

  /// The chord with its onset in its voice.
  final TimedEvent timed;

  /// The chord itself, which is [timed]'s event.
  final ChordEvent chord;

  /// The side the stem points to. A beam group sets one side for all its
  /// chords, and [stemSideFor] decides the rest.
  final StemSide stem;

  /// Sorted by step, lowest first.
  final List<HeadPlan> heads;

  /// Accidentals, grace notes and the further head columns of a downstem
  /// chord to the left of the slice line. Heads, the further head columns of
  /// an upstem chord, dots, the flag and the graces after it to the right.
  final SliceReach reach;

  /// The grace chords before it in order, planned at the style's grace scale.
  List<GracePlan> get graces => _before.graces;

  /// The grace chords after it in order, planned as [graces] are.
  List<GracePlan> get gracesAfter => _after.graces;

  /// The stem side of every grace chord: up, or, on a staff with two or
  /// more voices, the side of the chord's voice (`VoiceSlot.stemsUp`), as
  /// an engraver keeps each voice's graces on its own side of the staff.
  final StemSide graceStem;

  final _ChordInk _ink;
  final _GraceGroup _before;
  final _GraceGroup _after;

  /// Each head's box against the slice line, by note.
  Map<NoteId, Box> get headBoxes => _ink.headBoxes;

  /// The union of [headBoxes].
  Box get headsBox => _ink.headsBox;

  /// The head the stem leaves: the lowest of an upstem chord, the highest of
  /// a downstem one. It is never a head flipped across the stem.
  HeadPlan get footHead => stem == StemSide.up ? heads.first : heads.last;

  /// [footHead]'s box against the slice line.
  Box get footBox => headBoxes[footHead.id]!;
}

/// One grace chord before or after a principal.
final class GracePlan {
  const GracePlan._(
    this._ink, {
    required this.source,
    required this.x,
  });

  /// The grace chord from the model.
  final GraceChord source;

  /// Where the grace's own slice line sits against the principal's.
  final double x;

  final _ChordInk _ink;

  /// Each head's box against the grace's own slice line, before [x].
  Map<NoteId, Box> get headBoxes => _ink.headBoxes;
}

/// A planned chord with its place in the bar. Beams, ties, tuplets and
/// spanners find their ends through it.
typedef PlacedChord = ({ChordPlan plan, int slice, int staff});

/// The stem side of [chord]. A stored `ChordEvent.stem` wins. With two or
/// more voices on the staff the voice decides (`VoiceSlot.stemsUp`). With
/// one voice the mean step against the middle line decides, under the clef
/// in effect [at] the chord's onset, and a chord centred on it stems down.
/// A beam group overrides this with one side for all its chords (see
/// `beamStemSides`).
StemSide stemSideFor(
  ChordEvent chord,
  StaffView staff,
  VoiceSlot slot, {
  required Moment at,
}) {
  switch (chord.stem) {
    case StemDirection.up:
      return StemSide.up;
    case StemDirection.down:
      return StemSide.down;
    case StemDirection.auto:
      break;
  }
  if (staff.voices.length >= 2) {
    return slot.stemsUp ? StemSide.up : StemSide.down;
  }
  return _sideOfSteps(stepSum(chord, staff, at), chord.notes.length);
}

/// The staff steps of [chord]'s notes added up, under the clef in effect
/// [at] its onset.
int stepSum(ChordEvent chord, StaffView staff, Moment at) {
  final clef = staff.source.clefAt(at);
  var steps = 0;
  for (final note in chord.notes) {
    steps += clef.staffStepOf(staff.writtenPitches[note.id]!);
  }
  return steps;
}

/// The stem side of [heads] heads whose steps add up to [steps]. Up when
/// they centre below the middle line.
StemSide _sideOfSteps(int steps, int heads) =>
    steps < 4 * heads ? StemSide.up : StemSide.down;

/// Plans [chord]. The plan has head glyphs from its value and
/// `StaffView.headOf`, steps, a column for each head so that those of a
/// second or a unison stand side by side, accidentals from
/// `StaffView.accidentals` stacked right to left by descending step, dots in
/// the next space up, the flag from the value, and each grace chord at its
/// place left of the principal, or right of it when it comes after, further
/// away when the outermost grace is more than a fourth from it
/// ([_leapRoom]), with the beams of its graces' runs. A
/// [beamed] chord's reach leaves its flag out, because the beam replaces it.
/// The staff's [lines] decide its ledger lines.
ChordPlan planChord({
  required TimedEvent timed,
  required ChordEvent chord,
  required StaffView staff,
  required int lines,
  required StemSide stem,
  required bool beamed,
  required EngravingStyle style,
}) {
  final clef = staff.source.clefAt(timed.onset);
  final heads = _planHeads(
    chord.notes,
    chord.value.base,
    stem,
    staff,
    clef,
    style,
  );
  final flag = _flagOf(chord.value.base, stem);
  final ink = _ChordInk.of(
    heads: heads,
    lines: lines,
    stem: stem,
    dots: chord.value.dots,
    flag: flag,
    tremolo: chord.tremolo,
    stemming: beamed ? _Stemming.byBeam : _stemmingOf(chord.value.base),
    slashed: false,
    scale: 1,
    owner: ElementOwner(timed.ref),
    headOwner: (head) => ElementOwner(NoteRef(timed.ref, head.id)),
    style: style,
  );
  final graceStem = staff.voices.length >= 2 && !timed.voice.stemsUp
      ? StemSide.down
      : StemSide.up;
  _GraceGroup planGraces(GraceSide side) => _planGraces(
    chord,
    side,
    principal: ink,
    stem: graceStem,
    staff: staff,
    clef: clef,
    lines: lines,
    owner: ElementOwner(timed.ref),
    style: style,
  );
  final before = planGraces(GraceSide.before);
  final after = planGraces(GraceSide.after);
  return ChordPlan._(
    ink,
    before,
    after,
    timed: timed,
    chord: chord,
    stem: stem,
    heads: heads,
    reach: (left: math.max(0, -before.edge), right: math.max(0, after.edge)),
    graceStem: graceStem,
  );
}

/// The graces of one side of a chord, planned against its slice line, with
/// the stems, beams and slashes of their beamed runs. The `edge` is how far
/// they reach away from the chord, or the chord's own edge with none.
typedef _GraceGroup = ({
  List<GracePlan> graces,
  List<Drawable> beams,
  double edge,
});

/// Plans the graces on [side] of [chord], whose ink is [principal]. They
/// are placed one after another away from the chord.
_GraceGroup _planGraces(
  ChordEvent chord,
  GraceSide side, {
  required _ChordInk principal,
  required StemSide stem,
  required StaffView staff,
  required Clef clef,
  required int lines,
  required ElementOwner owner,
  required EngravingStyle style,
}) {
  final before = side == GraceSide.before;
  final sources = (before ? chord.graces : chord.gracesAfter).toList();
  var edge = before ? principal.left : principal.right;
  if (sources.isEmpty) {
    return (graces: const [], beams: const [], edge: edge);
  }
  final runs = _graceRuns(sources);
  final inRuns = <int>{
    for (final run in runs)
      for (var i = run.from; i < run.until; i++) i,
  };
  final outward = <({_ChordInk ink, GraceChord source, double x})>[];
  for (var n = 0; n < sources.length; n++) {
    final i = before ? sources.length - 1 - n : n;
    final grace = sources[i];
    final inRun = inRuns.contains(i);
    final ink = _ChordInk.of(
      heads: _planHeads(
        grace.notes,
        grace.value.base,
        stem,
        staff,
        clef,
        style,
      ),
      lines: lines,
      stem: stem,
      dots: grace.value.dots,
      flag: _flagOf(grace.value.base, stem),
      tremolo: 0,
      stemming: inRun ? _Stemming.byBeam : _stemmingOf(grace.value.base),
      slashed: !inRun && grace.kind == GraceKind.acciaccatura,
      scale: style.graceScale,
      owner: owner,
      headOwner: (_) => owner,
      style: style,
    );
    final gap = n == 0 ? _graceGap : _graceSpacing;
    final x = before ? edge - gap - ink.right : edge + gap - ink.left;
    outward.add((ink: ink, source: grace, x: x));
    edge = x + (before ? ink.left : ink.right);
  }
  final curves = stem == StemSide.up ? Side.below : Side.above;
  final room = _leapRoom(
    _outer(outward.last.ink.headBoxes.values, curves),
    _outer(principal.headBoxes.values, curves),
    have: (outward.last.x - outward.first.x).abs(),
  );
  final shift = before ? -room : room;
  edge += shift;
  final graces = [
    for (final (:ink, :source, :x) in before ? outward.reversed : outward)
      GracePlan._(ink, source: source, x: x + shift),
  ];
  final beams = <Drawable>[
    for (final run in runs)
      ..._beamedRun(
        graces.sublist(run.from, run.until),
        stem: stem,
        owner: owner,
        style: style,
      ),
  ];
  for (final drawable in beams) {
    edge = before
        ? math.min(edge, drawable.bounds.left)
        : math.max(edge, drawable.bounds.right);
  }
  return (graces: graces, beams: beams, edge: edge);
}

/// The runs of [graces] that beam together, each from index `from` up to
/// `until`. As MuseScore's `BeamLayout::beamGraceNotes` beams them, graces
/// of an eighth or shorter beam together, and a quarter or longer breaks the
/// run. A run of one keeps its flag, so it is not a run here.
List<({int from, int until})> _graceRuns(List<GraceChord> graces) {
  final runs = <({int from, int until})>[];
  var from = 0;
  for (var i = 0; i <= graces.length; i++) {
    if (i < graces.length && graces[i].value.base.beams > 0) {
      continue;
    }
    if (i - from >= 2) {
      runs.add((from: from, until: i));
    }
    from = i + 1;
  }
  return runs;
}

/// The stems and beam of [run], graces planned to be beamed, and the slash
/// across its first stem and the beam when that grace is an acciaccatura.
/// The other graces of the run have no slash, as in MuseScore, where a
/// beamed chord after the first draws none.
List<Drawable> _beamedRun(
  List<GracePlan> run, {
  required StemSide stem,
  required Owner owner,
  required EngravingStyle style,
}) {
  final beam = graceBeam(
    [
      for (final grace in run)
        (
          x: grace.x + grace._ink.stemX,
          start: grace._ink.stemStart,
          far: grace._ink.farY,
          keep: grace._ink.keep,
        ),
    ],
    runJoins([for (final grace in run) grace.source.value.base.beams]),
    stem: stem,
    owner: owner,
    style: style,
  );
  if (run.first.source.kind != GraceKind.acciaccatura) {
    return beam.drawables;
  }
  final scale = style.graceScale;
  final thickness = style.font.defaults.stemThickness * scale;
  final first = beam.first;
  final last = beam.last;
  final slant = last.x > first.x
      ? (last.y - first.y) / (last.x - first.x)
      : 0.0;
  double outer(double x) => first.y + slant * (x - first.x);
  // Toward the heads from the beam: down under up stems, up over down ones.
  final inward = stem == StemSide.up ? 1 : -1;
  final angle = _slashAngle - inward * math.atan(slant) / 2;
  final from = SpPoint(
    first.x +
        thickness / 2 -
        style.font[Glyph.noteheadBlack].box.width * scale / 2,
    first.y + inward * (beam.depth + _slashUnder * scale),
  );
  // For each unit the slash runs right, it nears and then passes the outer
  // edge by its own steepness plus the beam's slant against it.
  final reach =
      (inward * (from.y - outer(from.x)) + _slashOver * scale) /
      (math.tan(angle) + inward * slant);
  final next = run[1].x + run[1]._ink.stemX;
  final x = math.min(from.x + reach, next - _slashStemGap * scale);
  return [
    ...beam.drawables,
    LineDraw(
      from,
      SpPoint(x, outer(x) - inward * _slashOver * scale),
      thickness: thickness,
      ink: InkRole.flag,
      owner: owner,
    ),
  ];
}

/// The chord's items against [slice]. They are heads, accidentals, dots, ledger
/// lines (for steps below 0 or above 8, extended by `legerLineExtension`, each
/// spanning the heads on it or beyond it) and tremolo strokes. A one-line staff
/// has no ledger lines, since engravers write its heads above, on or below the
/// line. A chord planned unbeamed also has its stem, from the outer head's
/// `stemUpSE` or `stemDownNW` anchor to a tip [stemLength] beyond the far head
/// and never short of the middle line, and its flag at the tip. Dots that a
/// flag would reach move past the flag. A chord planned beamed has neither stem
/// nor flag. Its stem depends on the stretch, so `placeBeam` draws it at system
/// time.
///
/// A head is owned by its `NoteRef`. Everything else is owned by the
/// event's `EventRef`.
List<BarItem> placeChord(
  ChordPlan plan, {
  required int slice,
  required int staff,
}) => [
  for (final drawable in plan._ink.drawables) BarItem(slice, staff, drawable),
];

/// A note of [base] and [head] at [step] as it stands alone in its bar,
/// against its own slice line. The head comes first, then its ledger
/// lines, its stem and its flag. The stem is on the side its step gives a
/// note with no other voice on its staff. The note is in no score, so
/// nothing owns what it draws.
List<Drawable> loneNote({
  required DurationBase base,
  required NoteHead head,
  required int step,
  required int lines,
  required EngravingStyle style,
}) {
  final stem = _sideOfSteps(step, 1);
  return _ChordInk.of(
    heads: [
      HeadPlan(
        // Keys the ink's own table of head boxes, which nothing reads here.
        id: const NoteId(0),
        glyph: noteheadGlyph(base, head),
        step: step,
        column: 0,
        ink: InkRole.notehead,
      ),
    ],
    lines: lines,
    stem: stem,
    dots: 0,
    flag: _flagOf(base, stem),
    tremolo: 0,
    stemming: _stemmingOf(base),
    slashed: false,
    scale: 1,
    owner: null,
    headOwner: (_) => null,
    style: style,
  ).drawables;
}

/// The grace chords of [plan], left and right of the principal at the style's
/// grace scale, each with its stem to `ChordPlan.graceStem`. Graces of an
/// eighth or shorter next to each other share one beam, which a quarter or
/// longer grace breaks (`_graceRuns`). A grace outside such a run has its flag, and a slash
/// through stem and flag when it is an acciaccatura, where the font's eighth
/// flag puts it. In a run only the first chord can have a slash, across its
/// stem and the beam, when it is an acciaccatura.
///
/// A tied grace note joins the head of the same `Note.tone` in the next
/// grace chord, or in the principal when it is the last grace. With no
/// such head the tie is a short let-ring tie.
///
/// A grace's ties and the slur curve on the side away from the grace
/// stems: below up stems, above down ones.
///
/// A slur runs from the first grace to the principal (`graceSlur`), as an
/// engraver adds one, and the score stores nothing for it. It is left out
/// when the only grace is tied to the principal, where the tie already
/// joins them. For graces after the principal the slur is the mirror image,
/// from right of the principal's head to under the last grace. A written
/// slur that starts on the principal is drawn as well, and neither moves the other: the grace slur ends left of the
/// principal's head, and of its down stem, its accidentals and its ledger
/// lines, and the written one starts where it would with no graces.
///
/// Every curve lies inside the principal's slice, so it is a bar item and
/// never crosses a barline.
///
/// A grace chord has no reference of its own, so every grace drawable,
/// heads included, is owned by the principal's `EventRef`.
List<BarItem> graceItems(
  ChordPlan plan, {
  required int slice,
  required int staff,
  required EngravingStyle style,
}) => [
  for (final side in GraceSide.values)
    for (final drawable in _graceDrawables(plan, side, style))
      BarItem(slice, staff, drawable),
];

List<Drawable> _graceDrawables(
  ChordPlan plan,
  GraceSide side,
  EngravingStyle style,
) {
  final before = side == GraceSide.before;
  final (:graces, :beams, edge: _) = before ? plan._before : plan._after;
  if (graces.isEmpty) {
    return const [];
  }
  final owner = ElementOwner(plan.timed.ref);
  final curves = plan.graceStem == StemSide.up ? Side.below : Side.above;
  final drawables = <Drawable>[...beams];
  var tiedToPrincipal = false;
  for (final (index, grace) in graces.indexed) {
    for (final drawable in grace._ink.drawables) {
      drawables.add(drawable.shift(grace.x, 0));
    }
    final next = graces.elementAtOrNull(index + 1);
    for (final note in grace.source.notes) {
      if (!note.tie && !note.letRing) {
        continue;
      }
      final from = grace.headBoxes[note.id]!.shift(grace.x, 0);
      final to = note.letRing
          ? null
          : next != null
          ? _headOfTone(
              next.source.notes,
              next.headBoxes,
              note.tone,
            )?.shift(next.x, 0)
          : before
          ? _headOfTone(plan.chord.notes, plan.headBoxes, note.tone)
          : null;
      tiedToPrincipal = tiedToPrincipal || (next == null && to != null);
      drawables.add(
        graceTie(from, to, side: curves, owner: owner, style: style),
      );
    }
  }
  if (graces.length == 1 && tiedToPrincipal) {
    return drawables;
  }
  final outermost = before ? graces.first : graces.last;
  final others = graces.where((grace) => grace != outermost);
  // What stands between the principal's head and its graces.
  final beside = [
    for (final drawable in plan._ink.drawables)
      if (drawable.ink == InkRole.ledgerLine ||
          drawable.ink == (before ? InkRole.accidental : InkRole.dot))
        before ? drawable.bounds.left : drawable.bounds.right,
  ];
  // The stem on the graces' side of the head, when it points where the slur
  // curves.
  final stemInWay =
      curves == (before ? Side.below : Side.above) &&
      plan.stem == (before ? StemSide.down : StemSide.up) &&
      _stemmingOf(plan.chord.value.base) != _Stemming.none;
  final halfStem = style.font.defaults.stemThickness / 2;
  return drawables..add(
    graceSlur(
      _outer(outermost.headBoxes.values, curves).shift(outermost.x, 0),
      _outer(plan.headBoxes.values, curves),
      graces: side,
      side: curves,
      beside: [
        ...beside,
        if (stemInWay) plan._ink.stemX + (before ? -halfStem : halfStem),
      ],
      heads: [
        for (final grace in others)
          for (final box in grace.headBoxes.values) box.shift(grace.x, 0),
      ],
      under: [
        for (final grace in others)
          for (final drawable in grace._ink.drawables)
            if (drawable.ink == InkRole.accidental)
              drawable.bounds.shift(grace.x, 0),
        if (!before)
          for (final drawable in outermost._ink.drawables)
            if (drawable.ink == InkRole.accidental)
              drawable.bounds.shift(outermost.x, 0),
      ],
      ink: [
        ...beams,
        for (final grace in graces)
          for (final drawable in grace._ink.drawables)
            if (drawable.ink == InkRole.stem ||
                drawable.ink == InkRole.flag ||
                drawable.ink == InkRole.ledgerLine &&
                    !_beyondHeads(drawable, grace, curves))
              drawable.shift(grace.x, 0),
      ],
      ledgers: [
        for (final drawable in outermost._ink.drawables)
          if (drawable is LineDraw &&
              drawable.ink == InkRole.ledgerLine &&
              _beyondHeads(drawable, outermost, curves))
            drawable.shift(outermost.x, 0),
      ],
      arching: graces.length > 2,
      owner: owner,
      style: style,
    ),
  );
}

/// The top and the bottom of all that the grace notes on [side] of [plan]
/// draw, their slur and ties included, or null when it has none there. A
/// beam over the chord and its neighbour on that side stays clear of them
/// (`planBeam`).
({double top, double bottom})? graceSpan(
  ChordPlan plan,
  GraceSide side,
  EngravingStyle style,
) {
  final drawables = _graceDrawables(plan, side, style);
  if (drawables.isEmpty) {
    return null;
  }
  var top = double.infinity;
  var bottom = double.negativeInfinity;
  for (final drawable in drawables) {
    top = math.min(top, drawable.bounds.top);
    bottom = math.max(bottom, drawable.bounds.bottom);
  }
  return (top: top, bottom: bottom);
}

/// Whether [ledger], a ledger line of [grace], lies beyond the middle of the
/// grace's outer head on [side], where a slur on that side of the grace
/// crosses it.
bool _beyondHeads(Drawable ledger, GracePlan grace, Side side) {
  final outer = _outer(grace.headBoxes.values, side);
  final middle = (outer.top + outer.bottom) / 2;
  return switch (side) {
    Side.below => ledger.bounds.top > middle,
    Side.above => ledger.bounds.bottom < middle,
  };
}

/// How much further away than [_graceGap] puts them the graces of a chord
/// stand, so that their slur, which joins [from], the outermost grace's
/// outer head, and [to], the principal's, is not steep: as far as the two
/// heads are apart in pitch past [_graceLeapFree], at most [_graceLeapRoom],
/// less [have], the room the other graces already put between the
/// slur's ends.
double _leapRoom(Box from, Box to, {required double have}) {
  final leap = ((from.top + from.bottom) / 2 - (to.top + to.bottom) / 2).abs();
  return math.max(0, math.min(leap - _graceLeapFree, _graceLeapRoom) - have);
}

/// The head of [heads] furthest to [side].
Box _outer(Iterable<Box> heads, Side side) => heads.reduce(
  (a, b) => switch (side) {
    Side.below => a.bottom >= b.bottom ? a : b,
    Side.above => a.top <= b.top ? a : b,
  },
);

Box? _headOfTone(Iterable<Note> notes, Map<NoteId, Box> boxes, Tone tone) {
  final note = notes.where((note) => note.tone == tone).firstOrNull;
  return note == null ? null : boxes[note.id];
}

/// Where a chord's stem leaves its heads, the y of the head it reaches past,
/// and the y a beam's inner edge must stay beyond (`keep`), which is the far
/// head's y, or the far edge of the tremolo strokes plus their clearance.
/// All against the chord's slice line.
({double x, double start, double far, double keep}) stemOf(ChordPlan plan) => (
  x: plan._ink.stemX,
  start: plan._ink.stemStart,
  far: plan._ink.farY,
  keep: plan._ink.keep,
);

/// How far a rest's glyph and dots reach from its slice line. A
/// `MeasureRest` is centred in its bar, and reaches its glyph's width so
/// that a bar pressed to its rods still holds it.
SliceReach restReach(Event rest, EngravingStyle style) => switch (rest) {
  RestEvent(hidden: true) => noReach,
  MeasureRest() => (left: 0, right: style.font[Glyph.restWhole].box.width),
  RestEvent(:final value) => (
    left: 0,
    right: _dotsRight(
      style.font[restGlyph(value.base)].box.right,
      value.dots,
      style.font[Glyph.augmentationDot].box.width,
    ),
  ),
  ChordEvent() => throw ArgumentError.value(rest, 'rest', 'is a chord'),
};

/// A rest's glyph from its value, on the middle line, moved up for an
/// upstem voice and down for a downstem voice when the staff has
/// [voiceCount] of two or more. A hidden rest draws nothing. A
/// `MeasureRest` is a whole rest centred between its slice and the bar's
/// end (`BarItem.centred`), hung from step 6, or from the line of a
/// one-line staff ([lines]).
List<BarItem> placeRest({
  required TimedEvent timed,
  required int slice,
  required int staff,
  required int voiceCount,
  required int lines,
  required EngravingStyle style,
}) {
  final owner = ElementOwner(timed.ref);
  final font = style.font;
  final shift = voiceCount < 2 ? 0.0 : (timed.voice.stemsUp ? -1.0 : 1.0);
  switch (timed.event) {
    case RestEvent(hidden: true):
      return const [];
    case RestEvent(:final value):
      final glyph = restGlyph(value.base);
      final origin = SpPoint(0, _restLine(value.base, lines) + shift);
      final box = font[glyph].box.shift(origin.x, origin.y);
      final dot = font[Glyph.augmentationDot].box;
      return [
        BarItem(
          slice,
          staff,
          glyphAt(font, glyph, origin, ink: InkRole.rest, owner: owner),
        ),
        for (var i = 0; i < value.dots; i++)
          BarItem(
            slice,
            staff,
            _dot(dot, box.right, i, yOfStep(5) + shift, 1, owner),
          ),
      ];
    case MeasureRest():
      final box = font[Glyph.restWhole].box;
      final origin = SpPoint(
        -box.width / 2 - box.left,
        _restLine(DurationBase.whole, lines) + shift,
      );
      return [
        BarItem(
          slice,
          staff,
          glyphAt(
            font,
            Glyph.restWhole,
            origin,
            ink: InkRole.rest,
            owner: owner,
          ),
          centred: true,
        ),
      ];
    case ChordEvent():
      throw ArgumentError.value(timed.event, 'timed', 'is a chord');
  }
}

/// How far the sign of a bar under [sign] reaches from slice [slice] of
/// [end], the bar's end slice, in place of its whole-bar rest. A one-bar
/// sign is centred in its bar and reaches its width. A two-bar sign is
/// centred on the barline between its bars, so it reaches half its width
/// back from the first bar's end and half on from the second bar's start.
SliceReach measureRepeatReach(
  MeasureRepeat sign,
  int slice,
  int end,
  EngravingStyle style,
) {
  final half = style.font[Glyph.repeat2Bars].box.width / 2;
  return switch (sign) {
    MeasureRepeat.oneBar => (
      left: 0,
      right: style.font[Glyph.repeat1Bar].box.width,
    ),
    MeasureRepeat.twoBarsFirst when slice == end => (left: half, right: 0),
    MeasureRepeat.twoBarsSecond when slice == 0 => (left: 0, right: half),
    _ => noReach,
  };
}

/// The sign of a bar under [sign], drawn for its whole-bar rest [timed] in
/// place of the rest, on the middle line. A one-bar sign is centred in its
/// bar. A two-bar sign is drawn once, from the first bar, centred on its
/// end slice [end], which is the barline into the second bar, with a 2 in
/// `timeSig` digits over it, as high as a rest run's count. The second bar
/// draws nothing.
List<BarItem> placeMeasureRepeat({
  required MeasureRepeat sign,
  required TimedEvent timed,
  required int slice,
  required int end,
  required int staff,
  required EngravingStyle style,
}) {
  final (glyph, at, centred) = switch (sign) {
    MeasureRepeat.oneBar => (Glyph.repeat1Bar, slice, true),
    MeasureRepeat.twoBarsFirst => (Glyph.repeat2Bars, end, false),
    MeasureRepeat.twoBarsSecond => (null, slice, false),
  };
  if (glyph == null) {
    return const [];
  }
  final font = style.font;
  final owner = ElementOwner(timed.ref);
  final box = font[glyph].box;
  final items = [
    BarItem(
      at,
      staff,
      glyphAt(
        font,
        glyph,
        SpPoint(-box.width / 2 - box.left, yOfStep(4)),
        ink: InkRole.rest,
        owner: owner,
      ),
      centred: centred,
    ),
  ];
  if (sign.bars > 1) {
    final digits = [...digitGlyphs(sign.bars)];
    var x = -digits.fold<double>(0, (w, d) => w + font[d].advance) / 2;
    for (final digit in digits) {
      items.add(
        BarItem(
          at,
          staff,
          glyphAt(
            font,
            digit,
            SpPoint(x, _countY),
            ink: InkRole.rest,
            owner: owner,
          ),
        ),
      );
      x += font[digit].advance;
    }
  }
  return items;
}

/// The y a rest's origin sits on. A whole rest hangs from the line above
/// the middle, which a one-line staff does not have.
double _restLine(DurationBase base, int lines) =>
    yOfStep(base == DurationBase.whole && lines != 1 ? 6 : 4);

/// y of the origin of a rest run's count from the top line of its staff.
/// The digits reach one space each way from it, so they stand one space
/// clear of the staff.
const double _countY = -2;

/// A run of [count] rest-only bars as one multi-measure rest on every
/// staff. It is an H-bar on the middle line from [left] to [right], less a
/// bar pad at each end to stand clear of the head before it and the barline
/// after it, with the count centred above it in `timeSig` digits.
///
/// The H-bar is the font's two end pieces joined by a line as thick as its
/// middle piece, so it is as long as the system makes it.
List<Drawable> placeRestRun(
  int count, {
  required double left,
  required double right,
  required List<double> tops,
  required EngravingStyle style,
}) {
  final font = style.font;
  final from = left + style.spacing.barPad;
  final to = right - style.spacing.barPad;
  final leftBox = font[Glyph.restHBarLeft].box;
  final rightBox = font[Glyph.restHBarRight].box;
  final middle = font[Glyph.restHBarMiddle].box;
  final digits = [...digitGlyphs(count)];
  final digitsWidth = digits.fold<double>(
    0,
    (width, glyph) => width + font[glyph].advance,
  );
  final drawables = <Drawable>[];
  for (final top in tops) {
    final line = top + yOfStep(4);
    final leftEnd = SpPoint(from - leftBox.left, line);
    final rightEnd = SpPoint(to - rightBox.right, line);
    drawables
      ..add(
        glyphAt(font, Glyph.restHBarLeft, leftEnd, ink: InkRole.rest),
      )
      ..add(
        LineDraw(
          SpPoint(
            from + leftBox.width,
            line + (middle.top + middle.bottom) / 2,
          ),
          SpPoint(to - rightBox.width, line + (middle.top + middle.bottom) / 2),
          thickness: middle.height,
          ink: InkRole.rest,
        ),
      )
      ..add(
        glyphAt(font, Glyph.restHBarRight, rightEnd, ink: InkRole.rest),
      );
    var x = (from + to - digitsWidth) / 2;
    for (final glyph in digits) {
      final origin = SpPoint(x, top + _countY);
      drawables.add(glyphAt(font, glyph, origin, ink: InkRole.rest));
      x += font[glyph].advance;
    }
  }
  return drawables;
}

/// How far the count of a rest run reaches above the top line of its staff.
double restRunRise(EngravingStyle style) =>
    timeSigDigits.fold<double>(
      0,
      (rise, glyph) => math.max(rise, -style.font[glyph].box.top),
    ) -
    _countY;

typedef _HeadGlyphs = ({Glyph breve, Glyph whole, Glyph half, Glyph black});

const Map<NoteHead, _HeadGlyphs> _headGlyphs = {
  NoteHead.normal: (
    breve: Glyph.noteheadDoubleWhole,
    whole: Glyph.noteheadWhole,
    half: Glyph.noteheadHalf,
    black: Glyph.noteheadBlack,
  ),
  NoteHead.cross: (
    breve: Glyph.noteheadXDoubleWhole,
    whole: Glyph.noteheadXWhole,
    half: Glyph.noteheadXHalf,
    black: Glyph.noteheadXBlack,
  ),
  NoteHead.diamond: (
    breve: Glyph.noteheadDiamondDoubleWhole,
    whole: Glyph.noteheadDiamondWhole,
    half: Glyph.noteheadDiamondHalf,
    black: Glyph.noteheadDiamondBlack,
  ),
  NoteHead.slash: (
    breve: Glyph.noteheadSlashWhiteDoubleWhole,
    whole: Glyph.noteheadSlashWhiteWhole,
    half: Glyph.noteheadSlashWhiteHalf,
    black: Glyph.noteheadSlashHorizontalEnds,
  ),
  NoteHead.triangle: (
    breve: Glyph.noteheadTriangleUpDoubleWhole,
    whole: Glyph.noteheadTriangleUpWhole,
    half: Glyph.noteheadTriangleUpHalf,
    black: Glyph.noteheadTriangleUpBlack,
  ),
  NoteHead.circleCross: (
    breve: Glyph.noteheadCircleXDoubleWhole,
    whole: Glyph.noteheadCircleXWhole,
    half: Glyph.noteheadCircleXHalf,
    black: Glyph.noteheadCircleX,
  ),
};

/// The head glyph for a value and a head shape. A breve takes the
/// `DoubleWhole` glyph of the shape, a whole and a half their own, and a
/// quarter or shorter the black one.
Glyph noteheadGlyph(DurationBase base, NoteHead head) {
  final glyphs = _headGlyphs[head]!;
  return switch (base) {
    DurationBase.breve => glyphs.breve,
    DurationBase.whole => glyphs.whole,
    DurationBase.half => glyphs.half,
    _ => glyphs.black,
  };
}

const List<({Glyph up, Glyph down})> _flags = [
  (up: Glyph.flag8thUp, down: Glyph.flag8thDown),
  (up: Glyph.flag16thUp, down: Glyph.flag16thDown),
  (up: Glyph.flag32ndUp, down: Glyph.flag32ndDown),
  (up: Glyph.flag64thUp, down: Glyph.flag64thDown),
  (up: Glyph.flag128thUp, down: Glyph.flag128thDown),
];

Glyph? _flagOf(DurationBase base, StemSide side) {
  final beams = base.beams;
  if (beams == 0) {
    return null;
  }
  final flag = _flags[beams - 1];
  return side == StemSide.up ? flag.up : flag.down;
}

const List<Glyph> _tremolos = [
  Glyph.tremolo1,
  Glyph.tremolo2,
  Glyph.tremolo3,
  Glyph.tremolo4,
];

/// The heads of one chord or grace chord, lowest first, each in its column.
/// The walk starts at the head the stem leaves, and a head takes the first
/// column that holds no earlier head a second or less away.
List<HeadPlan> _planHeads(
  Iterable<Note> notes,
  DurationBase base,
  StemSide stem,
  StaffView staff,
  Clef clef,
  EngravingStyle style,
) {
  final instrument = staff.part.instrument;
  final stepped = [
    for (final note in notes)
      (note: note, step: clef.staffStepOf(staff.writtenPitches[note.id]!)),
  ]..sort((a, b) => a.step.compareTo(b.step));
  final column = List.filled(stepped.length, 0);
  final up = stem == StemSide.up;
  final last = <int>[];
  for (var n = 0; n < stepped.length; n++) {
    final i = up ? n : stepped.length - 1 - n;
    final step = stepped[i].step;
    var free = last.indexWhere((taken) => (step - taken).abs() > 1);
    if (free < 0) {
      free = last.length;
      last.add(step);
    } else {
      last[free] = step;
    }
    column[i] = free;
  }
  return [
    for (final (i, head) in stepped.indexed)
      () {
        final mark = staff.accidentals[head.note.id];
        return HeadPlan(
          id: head.note.id,
          glyph: noteheadGlyph(base, staff.headOf(head.note)),
          step: head.step,
          column: column[i],
          accidental: mark == null
              ? null
              : accidentalGlyph(mark.alter, style.quarterTones),
          cautionary: mark?.cautionary ?? false,
          ink: _inkOf(head.note, instrument),
        );
      }(),
  ];
}

InkRole _inkOf(Note note, Instrument instrument) {
  if (note is! PitchedNote) {
    return InkRole.notehead;
  }
  final low = instrument.lowest;
  final high = instrument.highest;
  final outside =
      (low != null && note.pitch.compareTo(low) < 0) ||
      (high != null && note.pitch.compareTo(high) > 0);
  return outside ? InkRole.outOfRange : InkRole.notehead;
}

_Stemming _stemmingOf(DurationBase base) =>
    base == DurationBase.whole || base == DurationBase.breve
    ? _Stemming.none
    : _Stemming.drawn;

/// Where a flag meets the stem: its `stemUpNW` or `stemDownSW` anchor, or
/// the matching corner of its box when the font has none.
SpPoint _flagStemAnchor(GlyphMetrics metrics, bool up) =>
    metrics.anchors[up ? GlyphAnchor.stemUpNW : GlyphAnchor.stemDownSW] ??
    SpPoint(metrics.box.left, up ? metrics.box.top : metrics.box.bottom);

/// How far a flag hung from the stem's tip reaches back toward the heads.
double _flagReach(SmuflFont font, Glyph flag, bool up, double scale) {
  final metrics = font[flag];
  final anchor = _scaledPoint(_flagStemAnchor(metrics, up), scale);
  final box = metrics.box.scaled(scale);
  return up ? box.bottom - anchor.y : anchor.y - box.top;
}

/// Accidentals that share one column left of a chord, because none of
/// them overlaps another vertically.
final class _AccidentalColumn {
  final entries = <({List<Glyph> run, double y, double top, double bottom})>[];
  double width = 0;

  bool fits(double top, double bottom) => entries.every(
    (entry) =>
        bottom + _accidentalClearance <= entry.top ||
        top - _accidentalClearance >= entry.bottom,
  );
}

/// The drawables of one chord or grace chord against its own slice line,
/// at one scale, and what later steps read off them.
final class _ChordInk {
  const _ChordInk({
    required this.drawables,
    required this.headBoxes,
    required this.headsBox,
    required this.left,
    required this.right,
    required this.stemX,
    required this.stemStart,
    required this.farY,
    required this.keep,
  });

  factory _ChordInk.of({
    required List<HeadPlan> heads,
    required int lines,
    required StemSide stem,
    required int dots,
    required Glyph? flag,
    required int tremolo,
    required _Stemming stemming,
    required bool slashed,
    required double scale,
    required Owner? owner,
    required Owner? Function(HeadPlan head) headOwner,
    required EngravingStyle style,
  }) {
    final font = style.font;
    final defaults = font.defaults;
    final up = stem == StemSide.up;
    final thickness = defaults.stemThickness * scale;
    final start = up ? heads.first : heads.last;
    final far = up ? heads.last : heads.first;
    final startMetrics = font[start.glyph];
    final startAnchor = _scaledPoint(
      startMetrics.anchors[up
              ? GlyphAnchor.stemUpSE
              : GlyphAnchor.stemDownNW] ??
          SpPoint(up ? startMetrics.box.right : startMetrics.box.left, 0),
      scale,
    );
    final stemLeft = up ? startAnchor.x - thickness : startAnchor.x;
    final stemX = stemLeft + thickness / 2;
    final drawables = <Drawable>[];

    // Column 1 starts at the stem's far edge. Each column after it starts
    // where the widest head of the one before ends.
    final outermost = heads.fold(
      0,
      (most, head) => math.max(most, head.column),
    );
    final origins = [for (final head in heads) SpPoint(0, yOfStep(head.step))];
    var columnFrom = up ? stemLeft + thickness : stemLeft;
    for (var column = 1; column <= outermost; column++) {
      var columnEnd = columnFrom;
      for (final (i, head) in heads.indexed) {
        if (head.column != column) {
          continue;
        }
        final box = font[head.glyph].box.scaled(scale);
        final x = up ? columnFrom - box.left : columnFrom - box.right;
        origins[i] = SpPoint(x, origins[i].y);
        columnEnd = up
            ? math.max(columnEnd, x + box.right)
            : math.min(columnEnd, x + box.left);
      }
      columnFrom = columnEnd;
    }
    final headBoxes = <NoteId, Box>{};
    Box? headsBox;
    for (final (i, head) in heads.indexed) {
      final origin = origins[i];
      final at = font[head.glyph].box.scaled(scale).shift(origin.x, origin.y);
      headBoxes[head.id] = at;
      headsBox = headsBox?.union(at) ?? at;
      drawables.add(
        glyphAt(
          font,
          head.glyph,
          origin,
          scale: scale,
          owner: headOwner(head),
          ink: head.ink,
        ),
      );
    }
    final heads0 = headsBox!;

    var inkLeft = heads0.left;
    final extension = defaults.legerLineExtension * scale;
    void ledger(int line, bool Function(int step) served) {
      Box? span;
      for (final (i, head) in heads.indexed) {
        if (served(head.step)) {
          final box = font[head.glyph].box.scaled(scale);
          final at = box.shift(origins[i].x, origins[i].y);
          span = span?.union(at) ?? at;
        }
      }
      final y = yOfStep(line);
      inkLeft = math.min(inkLeft, span!.left - extension);
      drawables.add(
        LineDraw(
          SpPoint(span.left - extension, y),
          SpPoint(span.right + extension, y),
          thickness: defaults.legerLineThickness * scale,
          ink: InkRole.ledgerLine,
          owner: owner,
        ),
      );
    }

    if (lines > 1) {
      for (var line = -2; line >= heads.first.step; line -= 2) {
        ledger(line, (step) => step <= line);
      }
      for (var line = 10; line <= heads.last.step; line += 2) {
        ledger(line, (step) => step >= line);
      }
    }

    final columns = <_AccidentalColumn>[];
    for (var i = heads.length - 1; i >= 0; i--) {
      final head = heads[i];
      final accidental = head.accidental;
      if (accidental == null) {
        continue;
      }
      final run = [
        if (head.cautionary) Glyph.accidentalParensLeft,
        accidental,
        if (head.cautionary) Glyph.accidentalParensRight,
      ];
      final y = origins[i].y;
      var width = 0.0;
      var top = double.infinity;
      var bottom = double.negativeInfinity;
      for (final glyph in run) {
        final box = font[glyph].box.scaled(scale);
        width += box.width;
        top = math.min(top, y + box.top);
        bottom = math.max(bottom, y + box.bottom);
      }
      final column =
          columns.where((c) => c.fits(top, bottom)).firstOrNull ??
          (() {
            final fresh = _AccidentalColumn();
            columns.add(fresh);
            return fresh;
          })();
      column
        ..entries.add((run: run, y: y, top: top, bottom: bottom))
        ..width = math.max(column.width, width);
    }
    var edge = inkLeft - _accidentalGap * scale;
    for (final column in columns) {
      for (final entry in column.entries) {
        var x = edge;
        for (final glyph in entry.run.reversed) {
          final box = font[glyph].box.scaled(scale);
          x -= box.right;
          drawables.add(
            glyphAt(
              font,
              glyph,
              SpPoint(x, entry.y),
              ink: InkRole.accidental,
              scale: scale,
              owner: owner,
            ),
          );
          x += box.left;
        }
      }
      edge -= column.width + _accidentalGap * scale;
    }

    final startY = origins[heads.indexOf(start)].y + startAnchor.y;
    final farY = yOfStep(far.step);
    final stemmed = stemming == _Stemming.drawn;
    final clearance = _tremoloClearance * scale;
    ({Glyph glyph, SpPoint origin, Box box})? strokes;
    if (tremolo > 0) {
      final glyph = _tremolos[math.min(tremolo, _tremolos.length) - 1];
      final origin = SpPoint(
        stemming == _Stemming.none ? (heads0.left + heads0.right) / 2 : stemX,
        up ? farY - _tremoloRise * scale : farY + _tremoloRise * scale,
      );
      strokes = (
        glyph: glyph,
        origin: origin,
        box: font[glyph].box.scaled(scale).shift(origin.x, origin.y),
      );
    }
    var length = stemLength * scale;
    if (strokes != null) {
      length = math.max(
        length,
        (up ? farY - strokes.box.top : strokes.box.bottom - farY) +
            clearance +
            (stemmed && flag != null ? _flagReach(font, flag, up, scale) : 0),
      );
    }
    var tipY = up ? farY - length : farY + length;
    if (scale == 1) {
      tipY = up ? math.min(tipY, yOfStep(4)) : math.max(tipY, yOfStep(4));
    }
    GlyphDraw? flagDraw;
    if (stemmed && flag != null) {
      final metrics = font[flag];
      final anchor = _scaledPoint(_flagStemAnchor(metrics, up), scale);
      final origin = SpPoint(stemLeft - anchor.x, tipY - anchor.y);
      flagDraw = glyphAt(
        font,
        flag,
        origin,
        ink: InkRole.flag,
        scale: scale,
        owner: owner,
      );
    }

    if (dots > 0) {
      final dot = font[Glyph.augmentationDot].box.scaled(scale);
      final rows = [
        for (final step in {
          for (final head in heads) head.step.isOdd ? head.step : head.step + 1,
        })
          yOfStep(step),
      ];
      final flagBox = flagDraw?.bounds;
      final from =
          flagBox != null &&
              rows.any(
                (y) =>
                    y + dot.top < flagBox.bottom &&
                    y + dot.bottom > flagBox.top,
              )
          ? math.max(heads0.right, flagBox.right)
          : heads0.right;
      for (final y in rows) {
        for (var i = 0; i < dots; i++) {
          drawables.add(_dot(dot, from, i, y, scale, owner));
        }
      }
    }

    if (stemmed) {
      drawables.add(
        LineDraw(
          SpPoint(stemX, startY),
          SpPoint(stemX, tipY),
          thickness: thickness,
          ink: InkRole.stem,
          owner: owner,
        ),
      );
      if (flagDraw != null) {
        drawables.add(flagDraw);
      }
      if (slashed) {
        final eighth = font[up ? Glyph.flag8thUp : Glyph.flag8thDown];
        final meets = _flagStemAnchor(eighth, up);
        final low =
            eighth.anchors[up
                ? GlyphAnchor.graceNoteSlashSW
                : GlyphAnchor.graceNoteSlashNW];
        final high =
            eighth.anchors[up
                ? GlyphAnchor.graceNoteSlashNE
                : GlyphAnchor.graceNoteSlashSE];
        if (low != null && high != null) {
          drawables.add(
            LineDraw(
              SpPoint(
                stemLeft + (low.x - meets.x) * scale,
                tipY + (low.y - meets.y) * scale,
              ),
              SpPoint(
                stemLeft + (high.x - meets.x) * scale,
                tipY + (high.y - meets.y) * scale,
              ),
              thickness: thickness,
              ink: InkRole.flag,
              owner: owner,
            ),
          );
        }
      }
    }
    if (strokes != null) {
      drawables.add(
        GlyphDraw(
          strokes.glyph,
          strokes.origin,
          bounds: strokes.box,
          ink: InkRole.ornament,
          scale: scale,
          owner: owner,
        ),
      );
    }

    var left = double.infinity;
    var right = double.negativeInfinity;
    for (final drawable in drawables) {
      left = math.min(left, drawable.bounds.left);
      right = math.max(right, drawable.bounds.right);
    }
    return _ChordInk(
      drawables: drawables,
      headBoxes: headBoxes,
      headsBox: heads0,
      left: left,
      right: right,
      stemX: stemX,
      stemStart: startY,
      farY: farY,
      keep: strokes == null
          ? farY
          : up
          ? strokes.box.top - clearance
          : strokes.box.bottom + clearance,
    );
  }

  final List<Drawable> drawables;

  final Map<NoteId, Box> headBoxes;
  final Box headsBox;

  /// The leftmost and rightmost ink.
  final double left;
  final double right;

  /// The stem's centre line.
  final double stemX;

  /// Where the stem leaves its head, and the y of the head it reaches past.
  final double stemStart;
  final double farY;

  /// The y a beam's inner edge must stay beyond: [farY], or the far edge of
  /// the tremolo strokes plus their clearance.
  final double keep;
}

/// Dot [index] of a row that starts [_dotGap] right of [from], at [y].
GlyphDraw _dot(
  Box dot,
  double from,
  int index,
  double y,
  double scale,
  Owner? owner,
) {
  final x =
      from +
      _dotGap * scale +
      index * (dot.width + _dotSpacing * scale) -
      dot.left;
  return GlyphDraw(
    Glyph.augmentationDot,
    SpPoint(x, y),
    bounds: dot.shift(x, y),
    ink: InkRole.dot,
    scale: scale,
    owner: owner,
  );
}

/// The right edge of [dots] dots after ink that ends at [from].
double _dotsRight(double from, int dots, double dotWidth) => dots == 0
    ? from
    : from + _dotGap + dots * dotWidth + (dots - 1) * _dotSpacing;

SpPoint _scaledPoint(SpPoint point, double scale) =>
    scale == 1 ? point : SpPoint(point.x * scale, point.y * scale);
