import 'package:khuur_sheet_music/khuur_sheet_music.dart';
import 'package:material_ui/material_ui.dart' hide Interval;

/// The selected events in time order, which is what every button of the
/// action row but Delete works on. Each event names its staff in its `ref`
/// and its voice in `voice`. Delete takes the selected slurs and hairpins
/// too.
final class Picked {
  Picked._(this.score, this.selection, this.events);

  factory Picked.of(Score score, Selection selection) {
    final staves = [for (final staff in score.staves) staff.id];
    final events = switch (selection) {
      NoSelection() => <TimedEvent>[],
      ItemSelection(:final items) => [
        for (final ref in {for (final item in items) item.event})
          ?score.lookup(ref),
      ],
      RangeSelection() => _within(score, selection),
    };
    return Picked._(
      score,
      selection,
      events..sort((a, b) {
        final bars =
            score.indexOf(a.ref.measure) - score.indexOf(b.ref.measure);
        if (bars != 0) {
          return bars;
        }
        final time = a.onset.compareTo(b.onset);
        return time != 0
            ? time
            : staves.indexOf(a.ref.staff) - staves.indexOf(b.ref.staff);
      }),
    );
  }

  /// The score the selection is in.
  final Score score;
  final Selection selection;
  final List<TimedEvent> events;

  /// The selected slurs and hairpins.
  Seq<SpannerId> get spanners => switch (selection) {
    ItemSelection(:final spanners) => spanners,
    _ => const Seq.empty(),
  };

  /// What the selection names one by one, which is its own items, or every
  /// event of a range.
  late final List<ElementRef> items = switch (selection) {
    ItemSelection(items: final named) => [...named],
    _ => [for (final timed in events) timed.ref],
  };

  /// The heads of [timed] that the selection names. A tap on a head names
  /// that head alone.
  Iterable<Note> headsOf(TimedEvent timed) => switch (timed.event) {
    ChordEvent(:final notes) when items.contains(timed.ref) => notes,
    ChordEvent(:final notes) => notes.where(
      (note) => items.contains(NoteRef(timed.ref, note.id)),
    ),
    _ => const [],
  };

  /// The chord after [timed] in its voice and its bar, past any rest.
  TimedEvent? chordAfter(TimedEvent timed) {
    for (
      var next = score.eventAfter(timed);
      next != null && next.ref.measure == timed.ref.measure;
      next = score.eventAfter(next)
    ) {
      if (next.event is ChordEvent) {
        return next;
      }
    }
    return null;
  }

  /// The line like [kind] that the score already has from the first picked
  /// event to the last. A slur that names the voice it ends in is like one
  /// that names none.
  Spanner? lineOf(SpannerKind kind) {
    final (first, last) = (events.first, events.last);
    bool like(SpannerKind other) => switch ((other, kind)) {
      (Slur(dashed: final a), Slur(dashed: final b)) => a == b,
      _ => other == kind,
    };
    return score.spanners
        .where(
          (line) =>
              like(line.kind) &&
              line.staff == first.ref.staff &&
              (!kind.joinsNotes || line.voice == first.voice) &&
              line.first == startOf(first) &&
              line.last == startOf(last),
        )
        .firstOrNull;
  }

  /// The events that start in [range], on its staves that are shown.
  static List<TimedEvent> _within(Score score, RangeSelection range) => [
    for (final staff
        in score.stavesBetween(range.top, range.bottom) ?? const <StaffId>[])
      if (!score.partOf(staff).hidden)
        for (final slot in VoiceSlot.values)
          ...score.laneBetween(staff, slot, range.from, range.to),
  ];
}

/// What a button of the action row does.
sealed class Press {
  const Press();
}

/// Runs an edit on the session.
final class RunEdit extends Press {
  const RunEdit(this.edit);

  final Edit edit;
}

/// Selects something else, which is no undo step.
final class Reselect extends Press {
  const Reselect(this.selection);

  final Selection selection;
}

/// Keeps a copy of the selection for Paste.
final class TakeCopy extends Press {
  const TakeCopy();
}

/// One button of the action row, which shows [label] under [icon]. A null
/// [press] turns the button off.
typedef SelectionAction = ({String label, IconData icon, Press? press});

/// The action row for [picked], or no button when nothing is picked.
/// [clip] is what Copy kept, and a paste crosses a bar line as [overfill]
/// says. A slur or a hairpin picked alone has Delete and Deselect, as no
/// other button works on a line.
List<SelectionAction> selectionActions(
  Picked picked, {
  required ScoreClip? clip,
  required Overfill overfill,
}) {
  final events = picked.events;
  if (events.isEmpty) {
    return picked.spanners.isEmpty
        ? const []
        : [_delete(picked, clears: true), _deselect];
  }
  final (first, last) = (events.first, events.last);
  final (before, after) = (
    picked.score.eventBefore(first),
    picked.score.eventAfter(last),
  );
  final (from, to) = (startOf(first), startOf(last));
  final staff = first.ref.staff;
  final several = events.length > 1;
  final chords = [
    for (final timed in events)
      if (timed.event case final ChordEvent chord)
        (ref: timed.ref, chord: chord),
  ];
  final flagged = [
    for (final (:ref, :chord) in chords)
      if (chord.value.base.beams > 0) ref,
  ];
  final unlikeMeter = [
    for (final (:ref, :chord) in chords)
      if (chord.beam != BeamMode.auto) ref,
  ];
  final oneBar = events.every((e) => e.ref.measure == first.ref.measure);
  // The meter beams the next chord on to a group that ends before it, so
  // Beam starts a group of its own there.
  final beamedOn = switch (picked.chordAfter(last)) {
    TimedEvent(
      :final ref,
      event: ChordEvent(beam: BeamMode.auto || BeamMode.join, :final value),
    )
        when value.base.beams > 0 =>
      ref,
    _ => null,
  };
  final tie = _tie(picked);
  // Erase finds nothing to clear in a rest of voice one, which is the room
  // its bar has left. In the other voices it clears a rest to a gap, and
  // from a range it clears the lines and the directions too.
  final clears =
      picked.selection is RangeSelection ||
      picked.spanners.isNotEmpty ||
      events.any(
        (timed) => timed.event is ChordEvent || timed.voice != VoiceSlot.one,
      );

  // A head picked alone gives way to its chord, so that every button acts
  // on whole events once there are several.
  Press widenTo(TimedEvent neighbour) => Reselect(
    ItemSelection(
      Seq({for (final item in picked.items) item.event, neighbour.ref}),
    ),
  );
  Press without(TimedEvent dropped) => Reselect(
    ItemSelection(Seq(picked.items.where((item) => item.event != dropped.ref))),
  );
  Press? transpose(Transposition by) =>
      chords.isEmpty ? null : RunEdit(Transpose(picked.selection, by));
  Press? setBeams(List<EventRef> refs, BeamMode mode, String label) =>
      refs.isEmpty
      ? null
      : RunEdit(
          Batch([for (final ref in refs) SetBeam(ref, mode)], label: label),
        );
  // A second press takes the line away, as a second line over the same
  // notes would only hide under the first.
  Press line(SpannerKind kind, {VoiceSlot? voice}) =>
      RunEdit(switch (picked.lineOf(kind)) {
        Spanner(:final id) => RemoveSpanner(id),
        null => AddSpanner(
          kind: kind,
          staff: staff,
          voice: voice,
          first: from,
          last: to,
        ),
      });

  // Delete and the four buttons that widen and narrow come first, since
  // a phone shows five buttons before the row scrolls.
  return [
    _delete(picked, clears: clears),
    (
      label: 'Widen left',
      icon: Icons.keyboard_double_arrow_left,
      press: before == null ? null : widenTo(before),
    ),
    (
      label: 'Widen right',
      icon: Icons.keyboard_double_arrow_right,
      press: after == null ? null : widenTo(after),
    ),
    (
      label: 'Narrow left',
      icon: Icons.arrow_right,
      press: several ? without(first) : null,
    ),
    (
      label: 'Narrow right',
      icon: Icons.arrow_left,
      press: several ? without(last) : null,
    ),
    (
      label: 'Pitch down',
      icon: Icons.arrow_downward,
      press: transpose(const Transposition.diatonic(-1)),
    ),
    (
      label: 'Pitch up',
      icon: Icons.arrow_upward,
      press: transpose(const Transposition.diatonic(1)),
    ),
    (
      label: 'Octave down',
      icon: Icons.keyboard_double_arrow_down,
      press: transpose(Transposition.interval(-Interval.octave)),
    ),
    (
      label: 'Octave up',
      icon: Icons.keyboard_double_arrow_up,
      press: transpose(const Transposition.interval(Interval.octave)),
    ),
    (label: 'Tie', icon: Icons.link, press: tie == null ? null : RunEdit(tie)),
    (
      label: 'Slur',
      icon: Icons.gesture,
      press: several && first.event is ChordEvent && last.event is ChordEvent
          ? line(const Slur(), voice: first.voice)
          : null,
    ),
    (
      label: 'Beam',
      icon: Icons.call_merge,
      press: flagged.length > 1 && flagged.length == chords.length && oneBar
          ? RunEdit(
              Batch([
                for (final (index, chord) in flagged.indexed)
                  SetBeam(chord, index == 0 ? BeamMode.begin : BeamMode.join),
                if (beamedOn != null) SetBeam(beamedOn, BeamMode.begin),
              ], label: 'Beam'),
            )
          : null,
    ),
    (
      label: 'Unbeam',
      icon: Icons.call_split,
      press: setBeams(flagged, BeamMode.none, 'Unbeam'),
    ),
    (
      label: 'Auto beam',
      icon: Icons.auto_mode,
      press: setBeams(unlikeMeter, BeamMode.auto, 'Auto beam'),
    ),
    (
      label: 'Crescendo',
      icon: Icons.chevron_left,
      press: line(const Hairpin(crescendo: true)),
    ),
    (
      label: 'Decrescendo',
      icon: Icons.chevron_right,
      press: line(const Hairpin(crescendo: false)),
    ),
    (
      label: 'Copy',
      icon: Icons.copy,
      press: chords.isEmpty ? null : const TakeCopy(),
    ),
    (
      label: 'Paste',
      icon: Icons.paste,
      press: clip == null
          ? null
          : RunEdit(
              Paste(
                clip,
                at: VoicePoint(staff: staff, voice: first.voice, at: from),
                overfill: overfill,
              ),
            ),
    ),
    _deselect,
  ];
}

SelectionAction _delete(Picked picked, {required bool clears}) => (
  label: 'Delete',
  icon: Icons.delete_outline,
  press: clears ? RunEdit(Erase(picked.selection)) : null,
);

const SelectionAction _deselect = (
  label: 'Deselect',
  icon: Icons.deselect,
  press: Reselect(Selection.none()),
);

/// Where [timed] starts in the score.
ScorePoint startOf(TimedEvent timed) =>
    ScorePoint(timed.ref.measure, timed.onset);

/// Ties each picked head onward where the next event of its voice has the
/// head's tone, because the model draws a tie to nothing as a loose end.
/// When no head is left to tie, it clears the ties the picked heads have.
/// Null when there is neither to do.
Edit? _tie(Picked picked) {
  final heads = [
    for (final timed in picked.events)
      for (final note in picked.headsOf(timed))
        (
          ref: NoteRef(timed.ref, note.id),
          tied: note.tie,
          repeats: switch (picked.score.eventAfter(timed)?.event) {
            ChordEvent(:final notes) => notes.any(
              (next) => next.tone == note.tone,
            ),
            _ => false,
          },
        ),
  ];
  final untied = [
    for (final head in heads)
      if (head.repeats && !head.tied) head.ref,
  ];
  final tied = [
    for (final head in heads)
      if (head.tied) head.ref,
  ];
  if (untied.isNotEmpty) {
    return Batch([
      for (final note in untied) SetTie(note, tied: true),
    ], label: 'Add tie');
  }
  if (tied.isNotEmpty) {
    return Batch([
      for (final note in tied) SetTie(note, tied: false),
    ], label: 'Remove tie');
  }
  return null;
}
