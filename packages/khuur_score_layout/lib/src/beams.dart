/// Beams. One slope per group, stems that meet it, secondary beams and hooks.
/// Not exported.
///
/// The model says which events beam together (`BeamGroup`) and how each
/// joins every level (`BeamGroup.joins`). Layout decides the geometry. A
/// beam never crosses a barline, so it belongs to one bar, but its stems
/// depend on the system's stretch. So the bar keeps a plan in bar space and
/// the system draws it.
library;

import 'dart:math' as math;

import 'package:khuur_score_model/khuur_score_model.dart';

import 'bar_space.dart';
import 'chords.dart';
import 'drawable.dart';
import 'geometry.dart';
import 'glyphs.dart';
import 'style.dart';

/// What each beam level past the first adds to an end stem.
const double _levelRise = 0.5;

/// The most a beam rises or falls from its first stem to its last.
const double _maxSlope = 0.5;

/// A beam decided in bar space.
final class BeamPlan {
  /// Makes a beam plan.
  const BeamPlan({
    required this.stem,
    required this.events,
    required this.stems,
    required this.first,
    required this.last,
    required this.joins,
    required this.boxes,
  });

  /// The side every stem of the group points to.
  final StemSide stem;

  /// The group's events in time order. Each owns its stem and its hooks. A
  /// beam between two stems belongs to no one event, so it has no owner.
  final List<EventRef> events;

  /// Where each event's stem leaves its outer head, in time order.
  final List<BarAnchor> stems;

  /// Ends of the primary beam's outer edge, at the first and last stem.
  final BarAnchor first;

  /// The end at the last stem. See [first].
  final BarAnchor last;

  /// Per event, per level, how it joins.
  final List<List<BeamJoin>> joins;

  /// What the beam and its stems cover, x at stretch 1 from the bar's
  /// first slice and y from the staff's top line. The first box is the
  /// beam's own, and one box per stem follows, from its head to the far
  /// edge of the beam. The bar's skyline takes them, so what stands over one
  /// note of the group is that note's stem and not the group's tallest
  /// note. A stretch moves the stems apart and keeps both end heights, so
  /// the beam is steepest with the bar pressed to its rods. The vertical
  /// range is the beam's at that stretch, and holds it at any other. A
  /// squeezed system is below its rods, and [placeBeam] holds the beam in
  /// this range there.
  final List<Box> boxes;

  @override
  bool operator ==(Object other) =>
      other is BeamPlan &&
      other.stem == stem &&
      _same(other.events, events) &&
      _same(other.stems, stems) &&
      other.first == first &&
      other.last == last &&
      other.joins.length == joins.length &&
      other.joins.indexed.every((row) => _same(row.$2, joins[row.$1])) &&
      _same(other.boxes, boxes);

  @override
  int get hashCode => Object.hash(
    stem,
    first,
    last,
    Object.hashAll(events),
    Object.hashAll(boxes),
  );
}

bool _same<T>(List<T> a, List<T> b) =>
    a.length == b.length && a.indexed.every((item) => b[item.$1] == item.$2);

/// The stem side of every beamed chord of [voice]. A group takes one side, the
/// side most of its chords want by `stemSideFor`, and on a tie the side of the
/// chord farthest from the middle line. Decided before the chords are planned,
/// because the stem side decides which heads flip.
Map<EventId, StemSide> beamStemSides(VoiceView voice, StaffView staff) {
  if (voice.beams.isEmpty) {
    return const {};
  }
  final events = {for (final timed in voice.events) timed.event.id: timed};
  final sides = <EventId, StemSide>{};
  for (final group in voice.beams) {
    var up = 0;
    var farthest = -1.0;
    var tieBreak = StemSide.down;
    for (final id in group.events) {
      final timed = events[id]!;
      final chord = timed.event as ChordEvent;
      final side = stemSideFor(chord, staff, voice.slot, at: timed.onset);
      if (side == StemSide.up) {
        up++;
      }
      final distance = _distanceFromMiddle(chord, staff, timed.onset);
      if (distance > farthest) {
        farthest = distance;
        tieBreak = side;
      }
    }
    final down = group.events.length - up;
    final side = up > down
        ? StemSide.up
        : up < down
        ? StemSide.down
        : tieBreak;
    for (final id in group.events) {
      sides[id] = side;
    }
  }
  return sides;
}

double _distanceFromMiddle(ChordEvent chord, StaffView staff, Moment at) {
  final clef = staff.source.clefAt(at);
  var steps = 0;
  for (final note in chord.notes) {
    steps += clef.staffStepOf(staff.writtenPitches[note.id]!);
  }
  return (steps / chord.notes.length - 4).abs();
}

/// Clear space between a beam's inner edge and the grace notes under it,
/// in staff spaces. The slash of an acciaccatura a step over its chord is
/// 0.14 clear of a level beam of eighths at their usual stem length, so that
/// beam stays where it is.
const double _graceClearance = 0.1;

/// Plans the beam of [group] over [chords], its chords in time order.
///
/// The slope follows the first and last far heads, capped at half a space
/// in all, and is flat when an inner head goes beyond both ends on the
/// beam's side. Each end stem is at least [stemLength] plus half a space
/// per extra level, the beam's inner edge stays clear of any chord's
/// tremolo strokes and [_graceClearance] clear of the grace notes of every
/// chord after the first, their slur included, which lengthens the stems
/// beside them, and each end is moved outward until it sits on, hangs
/// from or straddles a staff line, so a beam never floats inside a staff
/// space. [xs] holds the slices' x at stretch 1, where the slope is
/// decided. The ends are stored as offsets from their slices, so a
/// stretched system flattens the beam and keeps its end heights. [rods]
/// holds the slices' x with the bar pressed to its rods, where the beam is
/// steepest and its boxes are sized.
BeamPlan planBeam(
  BeamGroup group,
  List<PlacedChord> chords, {
  required List<double> xs,
  required List<double> rods,
  required EngravingStyle style,
}) {
  final stem = chords.first.plan.stem;
  final up = stem == StemSide.up;
  final staff = chords.first.staff;
  // The graces of a chord after the first stand under the beam, between
  // that chord's stem and the one before it.
  final graces = [
    null,
    for (final placed in chords.skip(1)) graceSpan(placed.plan, style),
    null,
  ];
  final stems = [
    for (final (i, placed) in chords.indexed)
      () {
        final line = stemOf(placed.plan);
        var keep = line.keep;
        for (final span in [graces[i], graces[i + 1]]) {
          if (span != null) {
            keep = up
                ? math.min(keep, span.top - _graceClearance)
                : math.max(keep, span.bottom + _graceClearance);
          }
        }
        return (
          x: xs[placed.slice] + line.x,
          pressed: rods[placed.slice] + line.x,
          start: line.start,
          far: line.far,
          keep: keep,
          levels: group.joins[i].length,
        );
      }(),
  ];

  final x0 = stems.first.x;
  final x1 = stems.last.x;
  final (:depth, first: yFirst, last: yLast) = _beamLine(
    [
      for (final s in stems)
        (x: s.x, far: s.far, keep: s.keep, levels: s.levels),
    ],
    up: up,
    scale: 1,
    snap: true,
    style: style,
  );

  final half = style.font.defaults.stemThickness / 2;
  final span = stems.last.pressed - stems.first.pressed;
  final steepest = span == 0 ? 0.0 : (yLast - yFirst) / span;
  final edgeLeft = yFirst - steepest * half;
  final edgeRight = yLast + steepest * half;
  final top = math.min(edgeLeft, edgeRight) - (up ? 0 : depth);
  final bottom = math.max(edgeLeft, edgeRight) + (up ? depth : 0);
  final boxes = [
    Box(x0 - half, top, x1 + half, bottom),
    for (final s in stems)
      Box(
        s.x - half,
        math.min(top, s.start),
        s.x + half,
        math.max(bottom, s.start),
      ),
  ];
  return BeamPlan(
    stem: stem,
    events: [for (final placed in chords) placed.plan.timed.ref],
    stems: [
      for (final (i, placed) in chords.indexed)
        (
          slice: placed.slice,
          dx: stems[i].x - xs[placed.slice],
          staff: staff,
          dy: stems[i].start,
        ),
    ],
    first: (
      slice: chords.first.slice,
      dx: x0 - xs[chords.first.slice],
      staff: staff,
      dy: yFirst,
    ),
    last: (
      slice: chords.last.slice,
      dx: x1 - xs[chords.last.slice],
      staff: staff,
      dy: yLast,
    ),
    joins: group.joins,
    boxes: boxes,
  );
}

/// The stem of one chord as a beam's line reads it: its x, the y of the
/// head it reaches past, the y the beam's inner edge stays beyond, and how
/// many beams it carries.
typedef _StemLine = ({double x, double far, double keep, int levels});

/// The outer edge of a beam over [stems] at its first and last stem, and how
/// deep its levels reach from that edge, all at [scale].
///
/// The slope follows the first and last far heads, capped at half a space,
/// and is flat when an inner head goes beyond both ends on the beam's side.
/// Each stem is at least [stemLength] plus half a space per extra level, and
/// the beam's inner edge stays beyond each stem's `keep`. With [snap] each
/// end then moves outward onto a staff line (`_snap`).
({double first, double last, double depth}) _beamLine(
  List<_StemLine> stems, {
  required bool up,
  required double scale,
  required bool snap,
  required EngravingStyle style,
}) {
  final x0 = stems.first.x;
  final x1 = stems.last.x;
  final farFirst = stems.first.far;
  final farLast = stems.last.far;
  final beyond = stems
      .sublist(1, stems.length - 1)
      .any(
        (s) => up
            ? s.far < math.min(farFirst, farLast)
            : s.far > math.max(farFirst, farLast),
      );
  final most = _maxSlope * scale;
  final rise = beyond ? 0.0 : (farLast - farFirst).clamp(-most, most);
  final slope = x1 == x0 ? 0.0 : rise / (x1 - x0);

  final defaults = style.font.defaults;
  final thickness = defaults.beamThickness * scale;
  final depth =
      thickness +
      (stems.fold(0, (most, s) => math.max(most, s.levels)) - 1) *
          (thickness + defaults.beamSpacing * scale);
  var y0 = up ? double.infinity : double.negativeInfinity;
  for (final s in stems) {
    final length = (stemLength + _levelRise * (s.levels - 1)) * scale;
    final tip = up
        ? math.min(s.far - length, s.keep - depth)
        : math.max(s.far + length, s.keep + depth);
    final candidate = tip - slope * (s.x - x0);
    y0 = up ? math.min(y0, candidate) : math.max(y0, candidate);
  }
  final y1 = y0 + slope * (x1 - x0);
  if (!snap) {
    return (first: y0, last: y1, depth: depth);
  }
  final first = _snap(y0, up: up, thickness: thickness);
  return (
    first: first,
    last: _snap(first + slope * (x1 - x0), up: up, thickness: thickness),
    depth: depth,
  );
}

/// The outer edge [y] of a beam moved away from its heads until it sits on,
/// hangs from or straddles a staff line. Outside the staff it stays.
double _snap(double y, {required bool up, required double thickness}) {
  if (y <= 0 || y >= staffHeight) {
    return y;
  }
  final line = y.floorToDouble();
  if (up) {
    return [
      line,
      line + 1 - thickness,
      line + 1 - thickness / 2,
    ].where((v) => v <= y + 1e-9).reduce(math.max);
  }
  return [
    line,
    line + thickness / 2,
    line + thickness,
    line + 1,
  ].where((v) => v >= y - 1e-9).reduce(math.min);
}

/// The beam and its stems at their final place.
///
/// The end stems run from their heads to the beam's ends. Each inner stem
/// runs to the line between the ends at its own final x, so every stem
/// touches the beam at any stretch. Each level is a polygon
/// `beamThickness` thick, `beamSpacing` from the next, and a hook is one
/// notehead wide.
///
/// A squeezed system brings the stems closer than the rods the plan sized
/// its box at, and the beam is steeper than the plan allowed. Its corners
/// past the end stems are then held inside that box, which is the room
/// the bar reserved. Stems closer than a hook is long cut the hook at the
/// stem it points to.
List<Drawable> placeBeam(BeamPlan plan, BarFrame frame, EngravingStyle style) {
  final top = frame.tops[plan.first.staff];
  return _draw(
    owners: [for (final event in plan.events) ElementOwner(event)],
    stem: plan.stem,
    stems: [for (final anchor in plan.stems) frame.at(anchor)],
    first: frame.at(plan.first),
    last: frame.at(plan.last),
    joins: plan.joins,
    highest: top + plan.boxes.first.top,
    lowest: top + plan.boxes.first.bottom,
    scale: 1,
    style: style,
  );
}

/// How far past its reserved room a beam's corner may lie before it is
/// held, so that a corner on the room's edge keeps its exact place.
const double _roomTolerance = 1e-9;

List<Drawable> _draw({
  required List<Owner> owners,
  required StemSide stem,
  required List<SpPoint> stems,
  required SpPoint first,
  required SpPoint last,
  required List<List<BeamJoin>> joins,
  required double highest,
  required double lowest,
  required double scale,
  required EngravingStyle style,
  Owner? beamOwner,
}) {
  final defaults = style.font.defaults;
  final stemThickness = defaults.stemThickness * scale;
  final beamThickness = defaults.beamThickness * scale;
  final beamSpacing = defaults.beamSpacing * scale;
  final inward = stem == StemSide.up ? 1.0 : -1.0;
  final slope = last.x == first.x
      ? 0.0
      : (last.y - first.y) / (last.x - first.x);
  double edge(double x) => first.y + slope * (x - first.x);
  double inRoom(double y) => y < highest - _roomTolerance
      ? highest
      : y > lowest + _roomTolerance
      ? lowest
      : y;
  final half = stemThickness / 2;
  final hook = style.font[Glyph.noteheadBlack].box.width * scale;
  final drawables = <Drawable>[
    for (final (i, s) in stems.indexed)
      LineDraw(
        s,
        SpPoint(s.x, edge(s.x)),
        thickness: stemThickness,
        ink: InkRole.stem,
        owner: owners[i],
      ),
  ];
  final levels = joins.fold(0, (most, row) => math.max(most, row.length));
  for (var level = 0; level < levels; level++) {
    final offset = level * (beamThickness + beamSpacing);
    void beam(double from, double to, [Owner? owner]) {
      final near = offset * inward;
      final far = (offset + beamThickness) * inward;
      drawables.add(
        PolygonDraw(
          [
            SpPoint(from, inRoom(edge(from) + near)),
            SpPoint(to, inRoom(edge(to) + near)),
            SpPoint(to, inRoom(edge(to) + far)),
            SpPoint(from, inRoom(edge(from) + far)),
          ],
          ink: InkRole.beam,
          owner: owner ?? beamOwner,
        ),
      );
    }

    double? from;
    for (final (i, s) in stems.indexed) {
      if (level >= joins[i].length) {
        continue;
      }
      switch (joins[i][level]) {
        case BeamJoin.begin:
          from = s.x - half;
        case BeamJoin.continued:
          break;
        case BeamJoin.end:
          beam(from!, s.x + half);
          from = null;
        case BeamJoin.forwardHook:
          final next = stems.elementAtOrNull(i + 1)?.x ?? double.infinity;
          beam(s.x - half, math.min(s.x + hook, next + half), owners[i]);
        case BeamJoin.backwardHook:
          final before = i > 0 ? stems[i - 1].x : double.negativeInfinity;
          beam(math.max(s.x - hook, before - half), s.x + half, owners[i]);
      }
    }
  }
  return drawables;
}

/// How each chord of a beamed run joins its beams, when chord `i` carries
/// `beams[i]` of them and no secondary beam breaks. It is the rule of
/// `BeamGroup.joins`: a level runs between neighbours that both carry it,
/// and is a hook where it joins neither, forward on the first chord and back
/// elsewhere.
List<List<BeamJoin>> runJoins(List<int> beams) {
  bool reaches(int i, int level) =>
      i > 0 && i < beams.length && beams[i - 1] >= level && beams[i] >= level;
  return [
    for (final (i, count) in beams.indexed)
      [
        for (var level = 1; level <= count; level++)
          switch ((reaches(i, level), reaches(i + 1, level))) {
            (true, true) => BeamJoin.continued,
            (true, false) => BeamJoin.end,
            (false, true) => BeamJoin.begin,
            (false, false) =>
              i == 0 ? BeamJoin.forwardHook : BeamJoin.backwardHook,
          },
      ],
  ];
}

/// The beam of a run of grace chords and its stems, at the style's grace
/// scale, with every stem to [stem]. Each stem is a chord's stem line against the
/// principal's slice line, as [stemOf] reads it with the grace's x added,
/// and [joins] says how each chord joins each level.
///
/// The line is found as a beam over normal chords finds it, with every
/// length scaled. Its ends stay where the line puts them and are not moved
/// onto a staff line, as MuseScore leaves a grace beam. The graces never
/// move apart with the stretch, so the beam is drawn once, against the
/// slice line. `first` and `last` give its outer edge at the end stems, and
/// `depth` how far its levels reach in from that edge.
/// Every stem and beam is owned by [owner], the principal's event.
({List<Drawable> drawables, SpPoint first, SpPoint last, double depth})
graceBeam(
  List<({double x, double start, double far, double keep})> stems,
  List<List<BeamJoin>> joins, {
  required StemSide stem,
  required Owner owner,
  required EngravingStyle style,
}) {
  final scale = style.graceScale;
  final (:first, :last, :depth) = _beamLine(
    [
      for (final (i, s) in stems.indexed)
        (x: s.x, far: s.far, keep: s.keep, levels: joins[i].length),
    ],
    up: stem == StemSide.up,
    scale: scale,
    snap: false,
    style: style,
  );
  final from = SpPoint(stems.first.x, first);
  final to = SpPoint(stems.last.x, last);
  return (
    drawables: _draw(
      owners: List.filled(stems.length, owner),
      stem: stem,
      stems: [for (final s in stems) SpPoint(s.x, s.start)],
      first: from,
      last: to,
      joins: joins,
      highest: double.negativeInfinity,
      lowest: double.infinity,
      scale: scale,
      style: style,
      beamOwner: owner,
    ),
    first: from,
    last: to,
    depth: depth,
  );
}
