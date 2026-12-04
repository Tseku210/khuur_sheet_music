import 'dart:math' as math;

import 'package:khuur_score_model/khuur_score_model.dart';

import 'assembly.dart';
import 'bar_layout.dart';
import 'bar_space.dart' show Side;
import 'breaking.dart';
import 'chords.dart' show loneNote;
import 'drawable.dart';
import 'geometry.dart';
import 'hit.dart';
import 'ink.dart';
import 'signatures.dart';
import 'spanners.dart' show bothWishes, slurSideFor;
import 'style.dart';
import 'system_layout.dart';
import 'text.dart';

/// Clear space between the lines of the header, in staff spaces.
const double _headerLineGap = 1;

const Set<InkRole> _chordInk = {
  InkRole.notehead,
  InkRole.outOfRange,
  InkRole.accidental,
  InkRole.dot,
  InkRole.rest,
};

/// The box of what [ref] draws on the beat in [system]: its chord's heads,
/// accidentals and dots, or its rest. A grace note's glyphs are the ones
/// drawn below full size.
Box? _onTheBeat(SystemLayout system, EventRef ref) => system
    .drawablesOf(ElementOwner(ref))
    .where(
      (d) => _chordInk.contains(d.ink) && !(d is GlyphDraw && d.scale != 1),
    )
    .map((d) => d.bounds)
    .fold<Box?>(null, (a, b) => a?.union(b) ?? b);

/// A score laid out as a vertical stack of systems at one width, in staff
/// spaces. The engine's only entry point.
///
/// Build one with [SheetLayout.new], then call [update] with every new
/// score value or width. An update lays out only the bars
/// `Score.changesSince` names, breaks lines again only from the first
/// system an edit can reach, and plans again only the systems whose inputs
/// changed.
///
/// Building or updating a layout assembles no system. It gives every system's
/// place through [systemCount], [tops] and [heightOf]. A system's drawables are
/// assembled the first time [systemAt] is asked for it and kept by the system's
/// key, so a view that shows five systems of a hundred assembles five.
/// [hitTest], [signatureAt], [boundsOf], [caretOf], [selectionBoxes] and
/// [playheadAt] assemble the systems they read and lay nothing out.
///
/// Sheet space has its origin at the top-left of the header block, y down. The
/// layout is a value to its readers. Nothing it reports ever changes.
final class SheetLayout {
  /// Lays out [score] at [width], in staff spaces, measuring text with
  /// [text]. [style] defaults to [EngravingStyle.standard].
  factory SheetLayout(
    Score score, {
    required double width,
    required TextMeasurer text,
    EngravingStyle style = EngravingStyle.standard,
  }) => SheetLayout._build(score, width, style, text, null);

  SheetLayout._({
    required this.score,
    required this.width,
    required this.style,
    required this.header,
    required this.tops,
    required this.delta,
    required this._text,
    required this._bars,
    required this._slurWishes,
    required this._breaks,
    required this._memo,
  });

  factory SheetLayout._build(
    Score score,
    double width,
    EngravingStyle style,
    TextMeasurer text,
    SheetLayout? previous,
  ) {
    final changes = previous == null
        ? ScoreChanges.all(score)
        : score.changesSince(previous.score);
    final old = previous?._bars ?? const <MeasureId, BarLayout>{};
    final oldWishes =
        previous?._slurWishes ?? const <MeasureId, Map<SpannerId, Side?>>{};
    bool isKept(MeasureId id) =>
        old.containsKey(id) && !changes.relayout.contains(id);
    final views = <MeasureId, MeasureView>{};
    final slurWishes = <MeasureId, Map<SpannerId, Side?>>{};
    final asked = <SpannerId, Side?>{};
    for (final column in score.measures) {
      final id = column.id;
      final wishes = isKept(id)
          ? oldWishes[id]
          : score.spannersTouching(id).any(followsStemsOverBarline)
          ? crossingSlurWishes(views[id] = score.measureView(id))
          : null;
      if (wishes != null && wishes.isNotEmpty) {
        slurWishes[id] = wishes;
        for (final MapEntry(key: slur, value: wish) in wishes.entries) {
          asked[slur] = bothWishes(asked[slur], wish);
        }
      }
    }
    final slurSides = {
      for (final MapEntry(key: slur, value: wish) in asked.entries)
        slur: slurSideFor(wish),
    };
    final bars = <MeasureId, BarLayout>{
      for (final column in score.measures)
        column.id: switch (old[column.id]) {
          final kept?
              when isKept(column.id) && _keepsSlurSides(kept, slurSides) =>
            kept,
          _ => layoutBar(
            views[column.id] ?? score.measureView(column.id),
            style,
            text,
            slurSides: slurSides,
          ),
        },
    };
    final lead =
        previous != null && identical(previous.score.parts, score.parts)
        ? previous._breaks.lead
        : systemLead(score, style, text);
    final breaks = breakSystems(
      bars: [...bars.values],
      width: width,
      lead: lead,
      style: style,
      text: text,
      previous: previous?._breaks,
    );
    final header =
        previous != null &&
            previous.width == width &&
            identical(previous.score.meta, score.meta)
        ? previous.header
        : _header(score.meta, width, style, text);
    final keys = {for (final plan in breaks.plans) plan.key};
    return SheetLayout._(
      score: score,
      width: width,
      style: style,
      header: header,
      tops: _stack(header, breaks.plans, style),
      delta: _delta(previous, bars, breaks),
      text: text,
      bars: bars,
      slurWishes: slurWishes,
      breaks: breaks,
      memo: {
        for (final MapEntry(:key, :value)
            in (previous?._memo ?? const <SystemKey, SystemLayout>{}).entries)
          if (keys.contains(key)) key: value,
      },
    );
  }

  /// The score this layout shows.
  final Score score;

  /// The sheet's width in staff spaces, which is the view's width in pixels
  /// over the pixels per staff space. Zoom changes it, and so rebreaks lines.
  final double width;

  /// The style every bar was laid out under. [update] keeps it.
  final EngravingStyle style;

  /// Title, subtitle and credits from `score.meta`, in sheet space.
  final List<Drawable> header;

  /// The sheet y of each system's top.
  final List<double> tops;

  /// What building this layout changed from the layout it was updated
  /// from. An [update] that changes nothing returns the same layout, with
  /// the delta it already had, so compare the layouts before reading it.
  final LayoutDelta delta;

  final TextMeasurer _text;
  final Map<MeasureId, BarLayout> _bars;

  /// What each bar asks of the slurs that cross its barlines and follow
  /// their stems, by `crossingSlurWishes`. Only the bars that such a slur
  /// crosses are here. A bar's entry is as old as its [BarLayout], so an
  /// update finds each slur's side again without the views of the bars it
  /// keeps.
  final Map<MeasureId, Map<SpannerId, Side?>> _slurWishes;
  final Breaks _breaks;

  /// Assembled systems by key. An update carries over the entries whose
  /// key is still some system's key and drops the rest, so the memo never
  /// holds more than one entry per system of this layout.
  final Map<SystemKey, SystemLayout> _memo;

  final Map<int, TextDraw> _labels = {};

  late final Map<MeasureId, int> _systemOfBar = {
    for (final (index, plan) in _breaks.plans.indexed)
      for (final measure in plan.bars) measure: index,
  };

  /// How many systems the sheet has. Known without assembling any.
  int get systemCount => _breaks.plans.length;

  /// The planned height of system [index]. Known without assembling it.
  double heightOf(int index) => _breaks.plans[index].height;

  /// The sheet's height in staff spaces, from the top of the header block
  /// to the bottom of the last system.
  double get height => tops.last + heightOf(systemCount - 1);

  /// System [index], assembled on first use.
  ///
  /// The same object comes back for as long as the system's key is
  /// unchanged, across updates too, so identity is the painter's cache
  /// key. An update carries over the systems assembled before it. One the
  /// old layout assembles after the update is its own.
  SystemLayout systemAt(int index) {
    final plan = _breaks.plans[index];
    return _memo.putIfAbsent(
      plan.key,
      () => assembleSystem(plan, style, _text),
    );
  }

  /// The bar number printed at the start of system [index], in system
  /// space, or null when `style.barNumbers` is off.
  ///
  /// Kept outside [SystemLayout], so inserting a bar renumbers every later
  /// system without assembling one. The number is `Score.barNumberOf`,
  /// which gives a pickup bar 0. Its room above the top staff is part of
  /// the system's plan.
  TextDraw? labelOf(int index) {
    if (!style.barNumbers) {
      return null;
    }
    return _labels.putIfAbsent(index, () {
      final plan = _breaks.plans[index];
      final number = '${score.barNumberOf(plan.bars.first)}';
      final spec = style.specOf(TextRole.barNumber);
      final extent = _text.measure(number, spec);
      final at = plan.labelAt;
      return TextDraw(
        number,
        at,
        spec: spec,
        bounds: extent.boxAt(at.x, at.y),
        ink: InkRole.barNumber,
      );
    });
  }

  /// Lays out [next], at [width] if given, reusing all that is still valid.
  ///
  /// Returns this layout when nothing changed. A different style needs a
  /// new SheetLayout, since every bar depends on it. So does a text font
  /// that finished loading, since every measured text depends on it.
  SheetLayout update(Score next, {double? width}) {
    final nextWidth = width ?? this.width;
    if (identical(next, score) && nextWidth == this.width) {
      return this;
    }
    return SheetLayout._build(next, nextWidth, style, _text, this);
  }

  /// The system showing bar [measure], or null when the bar is not in the
  /// score.
  int? systemOf(MeasureId measure) => _systemOfBar[measure];

  /// The first bar of system [index]. Known without assembling it, so a
  /// view can name the bar it keeps in place across an update.
  MeasureId firstBarOf(int index) => _breaks.plans[index].bars.first;

  /// What a tap at [point] in sheet space means. Null more than half a
  /// system gap above the first system or below the last, and on a sheet
  /// without a visible staff.
  ///
  /// 1. The system, by binary search of [tops]. A point in the gap between
  ///    two systems belongs to the nearer one. A system's band ends where
  ///    its content does, so a ledger position over a staff with nothing
  ///    above it lies outside the band and is still that system's.
  /// 2. The target, which is what is drawn nearest the point within
  ///    [reach]. Between things as near as each other, a notehead comes
  ///    first, then any other part of an event, then a spanner.
  /// 3. When the target is a note or an event, the staff, voice and time
  ///    of its event. A head beside its stem, a grace head and a rest in the
  ///    middle of its bar lie away from their event's onset, and still give
  ///    it.
  /// 4. Otherwise the bar whose x range holds the point, the staff whose
  ///    middle is nearest, [voice], and the time by [snapTime] for entry in
  ///    [voice] on [grid]. The grid's type keeps it from being finer than a
  ///    128th.
  /// 5. The staff step nearest the point's y, on the staff of step 3 or 4.
  ///
  /// [reach] is a finger's reach in staff spaces. The view passes its touch
  /// slop over its pixels per staff space.
  SheetHit? hitTest(
    SpPoint point, {
    VoiceSlot voice = VoiceSlot.one,
    DurationBase grid = DurationBase.sixteenth,
    double reach = 0,
  }) {
    final under = _systemUnder(point);
    if (under == null) {
      return null;
    }
    final (system, local) = under;
    final target = system.targetAt(local, reach: reach);
    if (target case ElementOwner(ref: ElementRef(:final event))) {
      final timed = score.lookup(event)!;
      return SheetHit(
        staff: timed.ref.staff,
        voice: timed.voice,
        at: ScorePoint(timed.ref.measure, timed.onset),
        staffStep: system.staffOf(timed.ref.staff)!.stepAt(local.y),
        target: target,
      );
    }
    return _entryIn(system, local, voice, grid, target);
  }

  /// The clef, key signature, time signature or tempo mark a tap at [point]
  /// in sheet space is on, or null when it is on none. Null also where
  /// [hitTest] is null.
  ///
  /// The system is the one [hitTest] takes. On it the sign drawn nearest the
  /// point within [reach] wins, unless a note, an event or a spanner is
  /// drawn at least as near, so an app asks this before [hitTest] and a tap
  /// on a note next to a clef still takes the note. A C major key and a
  /// meter the bar does not print draw nothing here to tap.
  ///
  /// [reach] is a finger's reach in staff spaces, as for [hitTest].
  SignatureHit? signatureAt(SpPoint point, {double reach = 0}) =>
      switch (_systemUnder(point)) {
        (final system, final local) => system.signatureAt(local, reach: reach),
        null => null,
      };

  /// Where a note entered at [point] in [voice] would go, whatever is drawn
  /// there. It is steps 1, 4 and 5 of [hitTest], so the hit has no target,
  /// and it is null where [hitTest] is null.
  ///
  /// An editor asks this for a finger that is held on the sheet to place a
  /// note. [hitTest] at a rest in the middle of its bar gives the rest's
  /// onset, which is the start of the bar and far from the finger.
  SheetHit? entryAt(
    SpPoint point, {
    VoiceSlot voice = VoiceSlot.one,
    DurationBase grid = DurationBase.sixteenth,
  }) => switch (_systemUnder(point)) {
    (final system, final local) => _entryIn(system, local, voice, grid, null),
    null => null,
  };

  /// The system a tap at [point] belongs to, with the point in that
  /// system's space. Null where no system is and on a system without a
  /// staff.
  (SystemLayout, SpPoint)? _systemUnder(SpPoint point) {
    final index = _systemAtY(point.y);
    if (index == null) {
      return null;
    }
    final system = systemAt(index);
    return system.staves.isEmpty
        ? null
        : (system, point.shift(0, -tops[index]));
  }

  SheetHit _entryIn(
    SystemLayout system,
    SpPoint local,
    VoiceSlot voice,
    DurationBase grid,
    Owner? target,
  ) {
    final bar = system.barAt(local.x);
    final staff = system.staffNear(local.y);
    final times = voiceTimes(
      score.measureView(bar.measure),
      staff.staff,
      voice,
    );
    return SheetHit(
      staff: staff.staff,
      voice: voice,
      at: ScorePoint(bar.measure, snapTime(bar, times, local.x, grid)),
      staffStep: staff.stepAt(local.y),
      target: target,
    );
  }

  /// The system a tap at sheet y [y] belongs to. That is the system whose
  /// planned band holds it, or the nearer of the two systems around the gap
  /// it lies in. Null more than half a system gap above the first system,
  /// where the header is, or below the last.
  int? _systemAtY(double y) {
    var low = 0;
    var high = tops.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (tops[mid] <= y) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0) {
      return tops.first - y <= style.systemGap / 2 ? 0 : null;
    }
    final under = y - (tops[index] + heightOf(index));
    if (under <= 0) {
      return index;
    }
    if (index + 1 == tops.length) {
      return under <= style.systemGap / 2 ? index : null;
    }
    return under <= tops[index + 1] - y ? index : index + 1;
  }

  /// The system that draws [ref], or null when its event is gone.
  ///
  /// A ref's measure is a hint. A change of meter moves an event to another
  /// bar and leaves the refs an app holds naming the old one. So the score
  /// says which bar holds the event now (`Score.lookup`, which tries the
  /// hinted bar first).
  int? systemOfRef(ElementRef ref) => switch (score.lookup(ref.event)) {
    final found? => systemOf(found.ref.measure),
    null => null,
  };

  /// In sheet space, or null when [ref] is drawn nowhere (a hidden staff,
  /// or an event no longer in the score).
  Box? boundsOf(ElementRef ref) {
    final index = systemOfRef(ref);
    return index == null
        ? null
        : systemAt(index).boundsOf(ElementOwner(ref))?.shift(0, tops[index]);
  }

  /// The caret for [cursor] in sheet space. It is a box of no width at the
  /// cursor's x, spanning its staff.
  Box? caretOf(VoicePoint cursor) {
    final index = systemOf(cursor.at.measure);
    return index == null ? null : caretIn(index, cursor)?.shift(0, tops[index]);
  }

  /// The caret in the space of system [index], or null when the cursor is
  /// on another system or a hidden staff. The overlay of one system tile
  /// asks this for its own system.
  Box? caretIn(int index, VoicePoint cursor) {
    if (systemOf(cursor.at.measure) != index) {
      return null;
    }
    final system = systemAt(index);
    final staff = system.staffOf(cursor.staff);
    final bar = system.barOf(cursor.at.measure);
    if (staff == null || bar == null) {
      return null;
    }
    final x = bar.time.xAt(cursor.at.offset);
    return Box(x, staff.top, x, staff.top + staffHeight);
  }

  /// The column over the playing [events] in the space of system [index],
  /// or null when none of them is drawn here.
  ///
  /// [events] are of one bar, as `PlaybackScript.playingAt` gives them, so
  /// their onsets compare. The column reaches across the chords and rests
  /// of the events that started last, on every staff, and down the whole
  /// system as the playhead does. So it keeps one height from note to rest
  /// to note, and an event held from earlier does not stretch it back. A
  /// chord is its heads, accidentals and dots, and not its grace notes,
  /// which sound off the beat, or its ties and marks, which may reach into
  /// the next bar. A `MeasureRest` is centred in its bar, not drawn at its
  /// onset, so it gives the column its width only when nothing else started
  /// with it. The rest of a staff under a measure-repeat sign stands for
  /// the whole bar the sign repeats, and gives the bar's width, on both bars
  /// of a two-bar sign. Events on another system or a hidden staff have no
  /// part in it.
  Box? playingIn(int index, Iterable<EventRef> events) {
    final system = systemAt(index);
    final drawn = [
      for (final ref in events)
        if (score.lookup(ref) case final timed?
            when systemOf(timed.ref.measure) == index)
          if (_underSign(system, ref) ?? _onTheBeat(system, ref)
              case final bounds?)
            (timed: timed, bounds: bounds),
    ];
    if (drawn.isEmpty) {
      return null;
    }
    assert(
      drawn.map((d) => d.timed.ref.measure).toSet().length == 1,
      'the playing events are of one bar',
    );
    final latest = drawn
        .map((d) => d.timed.onset)
        .reduce((a, b) => a > b ? a : b);
    final started = drawn.where((d) => d.timed.onset == latest);
    final timed = started.where((d) => d.timed.event is! MeasureRest);
    final across = (timed.isEmpty ? started : timed)
        .map((d) => d.bounds)
        .reduce((a, b) => a.union(b));
    return Box(across.left, 0, across.right, heightOf(index));
  }

  /// The width of the bar of [ref] on [system], when [ref]'s staff there
  /// is drawn and under a measure-repeat sign.
  Box? _underSign(SystemLayout system, EventRef ref) {
    final EventRef(:measure, :staff) = ref;
    final sign = score.measures[score.indexOf(measure)]
        .staff(staff)
        .measureRepeat;
    return switch ((sign, system.barOf(measure), system.staffOf(staff))) {
      (_?, final bar?, _?) => Box(bar.left, 0, bar.right, 0),
      _ => null,
    };
  }

  /// The box of what is drawn for [preview], in sheet space: its head, its
  /// ledger lines, its stem and its flag. Null when it is drawn nowhere (a
  /// hidden staff, or a bar the score lacks).
  Box? boundsOfPreview(NotePreview preview) {
    final index = systemOf(preview.at.measure);
    return index == null
        ? null
        : previewIn(index, preview)
              .map((drawable) => drawable.bounds)
              .fold<Box?>(null, (a, b) => a?.union(b) ?? b)
              ?.shift(0, tops[index]);
  }

  /// The note of [preview] in the space of system [index]. The head comes
  /// first, then the ledger lines it needs, its stem and its flag. Nothing
  /// when its bar is on another system or its staff is hidden.
  ///
  /// The note is drawn as one that stands alone in its bar. Its head is at
  /// the x of [caretIn], and its stem is on the side its step gives it. It
  /// has no dot and no accidental, and nothing in the system moves for it.
  /// A note entered there may get a beam, or a stem from its voice, that the
  /// preview does not show.
  List<Drawable> previewIn(int index, NotePreview preview) {
    final system = systemAt(index);
    final staff = system.staffOf(preview.staff);
    final bar = system.barOf(preview.at.measure);
    if (staff == null || bar == null) {
      return const [];
    }
    final x = bar.time.xAt(preview.at.offset);
    return [
      for (final drawable in loneNote(
        base: preview.base,
        head: preview.head,
        step: preview.staffStep,
        lines: staff.lines,
        style: style,
      ))
        drawable.shift(x, staff.top),
    ];
  }

  /// Boxes to shade for [selection], in sheet space. An item asks the score
  /// once for the system that draws it. A spanner gives a box on each
  /// system it is drawn on.
  List<Box> selectionBoxes(Selection selection) => switch (selection) {
    ItemSelection(:final items, :final spanners) => [
      for (final ref in items) ?boundsOf(ref),
      for (final id in spanners) ..._spannerBoxes(id),
    ],
    _ => [
      for (var index = 0; index < systemCount; index++)
        for (final box in selectionIn(index, selection))
          box.shift(0, tops[index]),
    ],
  };

  /// Boxes to shade on system [index] for [selection], in system space. An
  /// item gives its bounds, and so does a spanner for what it draws on the
  /// system. A range gives one box from its start to its exclusive end
  /// (which may be a bar's end) over the visible staves from `top` to
  /// `bottom`, and no box when it holds nothing.
  List<Box> selectionIn(int index, Selection selection) {
    switch (selection) {
      case NoSelection():
        return const [];
      case ItemSelection(:final items, :final spanners):
        return [
          for (final ref in items)
            if (systemOfRef(ref) == index)
              ?systemAt(index).boundsOf(ElementOwner(ref)),
          for (final id in spanners)
            ?systemAt(index).boundsOf(SpannerOwner(id)),
        ];
      case RangeSelection(:final from, :final to, :final top, :final bottom):
        final first = systemOf(from.measure);
        final ending = systemOf(to.measure);
        if (first == null || ending == null) {
          return const [];
        }
        // The end is exclusive. A range that ends at the very start of a
        // system holds nothing of it, and would shade its clef and key.
        final last =
            ending > first &&
                to.offset == Moment.zero &&
                firstBarOf(ending) == to.measure
            ? ending - 1
            : ending;
        if (index < first || index > last) {
          return const [];
        }
        final covered = score.stavesBetween(top, bottom)?.toSet();
        if (covered == null) {
          return const [];
        }
        final system = systemAt(index);
        final staves = [
          for (final staff in system.staves)
            if (covered.contains(staff.staff)) staff,
        ];
        if (staves.isEmpty) {
          return const [];
        }
        // A continuation starts at its first bar's first point, after the
        // clef and signatures, as a range starting there would.
        final start = system.barOf(from.measure) ?? system.bars.first;
        final end = system.bars.indexWhere((bar) => bar.measure == to.measure);
        // A range to the start of a bar ends where the bar before it ends,
        // short of the bar's clef before the barline and of the signatures
        // it opens with.
        final right = switch (end) {
          -1 => system.bars.last.right,
          > 0 when to.offset == Moment.zero => system.bars[end - 1].right,
          _ => system.bars[end].time.xAt(to.offset),
        };
        final left = start.time.xAt(
          start.measure == from.measure ? from.offset : Moment.zero,
        );
        // A range that ends where it starts, or before, holds nothing.
        if (right <= left) {
          return const [];
        }
        return [
          Box(left, staves.first.top, right, staves.last.top + staffHeight),
        ];
    }
  }

  /// The boxes of what spanner [id] draws in sheet space, one on each system
  /// from the one of its first bar to the one of its last. None when the
  /// score lacks it.
  Iterable<Box> _spannerBoxes(SpannerId id) sync* {
    final spanner = score.spanners.where((s) => s.id == id).firstOrNull;
    if (spanner == null) {
      return;
    }
    final first = systemOf(spanner.first.measure);
    final last = systemOf(spanner.last.measure);
    if (first == null || last == null) {
      return;
    }
    for (var index = first; index <= last; index++) {
      if (systemAt(index).boundsOf(SpannerOwner(id)) case final box?) {
        yield box.shift(0, tops[index]);
      }
    }
  }

  /// The playhead for [point] in sheet space. It is a box of no width
  /// across its system. Null when the bar is not in the score.
  Box? playheadAt(PlaybackPoint point) {
    final index = systemOf(point.bar.measure);
    final x = index == null ? null : playheadIn(index, point);
    return index == null || x == null
        ? null
        : Box(x, tops[index], x, tops[index] + heightOf(index));
  }

  /// The playhead's x in the space of system [index], or null when [point]
  /// is on another system. When the bar that plays next is the one drawn
  /// next on this system, the playhead runs on from the bar's last onset to
  /// that bar's downbeat instead of to the barline, so it meets each
  /// downbeat as it sounds rather than jumping across the barline.
  double? playheadIn(int index, PlaybackPoint point) {
    if (systemOf(point.bar.measure) != index) {
      return null;
    }
    final bars = systemAt(index).bars;
    final at = bars.indexWhere((bar) => bar.measure == point.bar.measure);
    if (at < 0) {
      return null;
    }
    final time = bars[at].time;
    final following = at + 1 < bars.length ? bars[at + 1] : null;
    if (following == null || following.measure != point.next?.measure) {
      return time.xAtWholeNotes(point.offset);
    }
    final (end, _) = time.stops.last;
    return TimeAxis([
      ...time.stops.take(time.stops.length - 1),
      (end, following.time.xAtWholeNotes(0)),
    ]).xAtWholeNotes(point.offset);
  }

  static List<Drawable> _header(
    ScoreMeta meta,
    double width,
    EngravingStyle style,
    TextMeasurer text,
  ) {
    final lines = [
      [(meta.title, TextRole.title, InkRole.title, _Align.centre)],
      [(meta.subtitle, TextRole.subtitle, InkRole.subtitle, _Align.centre)],
      [
        (meta.lyricist, TextRole.credit, InkRole.credit, _Align.left),
        (meta.composer, TextRole.credit, InkRole.credit, _Align.right),
      ],
    ];
    final drawables = <Drawable>[];
    var bottom = 0.0;
    for (final line in lines) {
      final texts = [
        for (final (string, role, ink, align) in line)
          if (string.isNotEmpty)
            (
              string,
              style.specOf(role),
              ink,
              align,
              text.measure(string, style.specOf(role)),
            ),
      ];
      if (texts.isEmpty) {
        continue;
      }
      final y =
          bottom +
          (drawables.isEmpty ? 0 : _headerLineGap) +
          texts.map((entry) => entry.$5.ascent).reduce(math.max);
      for (final (string, spec, ink, align, extent) in texts) {
        final x = switch (align) {
          _Align.left => 0.0,
          _Align.centre => math.max<double>(0, (width - extent.width) / 2),
          _Align.right => math.max<double>(0, width - extent.width),
        };
        drawables.add(
          TextDraw(
            string,
            SpPoint(x, y),
            spec: spec,
            bounds: extent.boxAt(x, y),
            ink: ink,
          ),
        );
        bottom = math.max(bottom, y + extent.descent);
      }
    }
    return drawables;
  }

  static List<double> _stack(
    List<Drawable> header,
    List<SystemPlan> plans,
    EngravingStyle style,
  ) {
    var y = 0.0;
    for (final drawable in header) {
      y = math.max(y, drawable.bounds.bottom + style.systemGap);
    }
    final tops = <double>[];
    for (final plan in plans) {
      tops.add(y);
      y += plan.height + style.systemGap;
    }
    return tops;
  }

  /// Whether every slur piece of [bar] is on the side [slurSides] gives its
  /// slur. A slur changes side in all its bars when an edit turns a stem in
  /// one of them, and the others are not in `ScoreChanges.relayout`.
  static bool _keepsSlurSides(BarLayout bar, Map<SpannerId, Side> slurSides) {
    if (slurSides.isEmpty) {
      return true;
    }
    for (final piece in bar.spanners) {
      final side = slurSides[piece.owner.id];
      if (side != null && piece.kind is Slur && side != piece.side) {
        return false;
      }
    }
    return true;
  }

  static LayoutDelta _delta(
    SheetLayout? previous,
    Map<MeasureId, BarLayout> bars,
    Breaks breaks,
  ) {
    if (previous == null) {
      return LayoutDelta(
        relaid: bars.keys.toSet(),
        rekeyed: {for (var i = 0; i < breaks.plans.length; i++) i},
        rebroke: true,
      );
    }
    final oldKeys = {for (final plan in previous._breaks.plans) plan.key};
    final oldStarts = previous._breaks.starts;
    return LayoutDelta(
      relaid: {
        for (final MapEntry(key: measure, value: bar) in bars.entries)
          if (!identical(previous._bars[measure], bar)) measure,
      },
      rekeyed: {
        for (final (index, plan) in breaks.plans.indexed)
          if (!oldKeys.contains(plan.key)) index,
      },
      rebroke:
          oldStarts.length != breaks.starts.length ||
          breaks.starts.indexed.any((start) => oldStarts[start.$1] != start.$2),
    );
  }
}

enum _Align { left, centre, right }

/// What an update changed.
final class LayoutDelta {
  /// Makes a delta.
  const LayoutDelta({
    required this.relaid,
    required this.rekeyed,
    required this.rebroke,
  });

  /// The bars laid out again, new ones included. A layout built from
  /// nothing lists every bar.
  final Set<MeasureId> relaid;

  /// Indices in the new layout of the systems whose key no system of the
  /// layout before had. Each needs a new plan, and a new assembly when it
  /// is next asked for. A system that only moved to another index keeps
  /// its key and is not here.
  final Set<int> rekeyed;

  /// Whether the list of system starts differs from before.
  final bool rebroke;
}
