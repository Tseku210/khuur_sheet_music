import 'dart:math' as math;

import 'package:khuur_score_layout/src/drawable.dart';
import 'package:khuur_score_layout/src/geometry.dart';

const int _samples = 256;

/// The clear space between the ink of [curve] and the ink of [other], in
/// staff spaces, negative where they overlap. The curve is read at 256
/// points and is as thick everywhere as at its middle. A level or upright
/// line is its box, since its ends are flat, and a slanted one its segment
/// and thickness. A notehead is the ellipse in its box, a polygon its
/// outline, a curve its own 256 points, and any other glyph its box.
double gapBetween(CurveDraw curve, Drawable other) {
  final half = (curve.endThickness + curve.midThickness) / 2;
  var nearest = double.infinity;
  for (var i = 0; i <= _samples; i++) {
    final point = curve.pointAt(i / _samples);
    nearest = math.min(nearest, _distance(point, other));
  }
  return nearest - half;
}

double _distance(SpPoint point, Drawable other) {
  switch (other) {
    case LineDraw(:final from, :final to, :final thickness)
        when from.x != to.x && from.y != to.y:
      return _toSegment(point, from, to) - thickness / 2;
    case PolygonDraw(:final points):
      var nearest = double.infinity;
      for (final (i, corner) in points.indexed) {
        nearest = math.min(
          nearest,
          _toSegment(point, corner, points[(i + 1) % points.length]),
        );
      }
      return nearest;
    case CurveDraw():
      var nearest = double.infinity;
      for (var i = 0; i <= _samples; i++) {
        final on = other.pointAt(i / _samples);
        nearest = math.min(nearest, _length(point.x - on.x, point.y - on.y));
      }
      return nearest - (other.endThickness + other.midThickness) / 2;
    case GlyphDraw(:final glyph, :final bounds)
        when glyph.name.startsWith('notehead'):
      final cx = (bounds.left + bounds.right) / 2;
      final cy = (bounds.top + bounds.bottom) / 2;
      var nearest = double.infinity;
      for (var i = 0; i < _samples; i++) {
        final angle = 2 * math.pi * i / _samples;
        nearest = math.min(
          nearest,
          _length(
            point.x - cx - bounds.width / 2 * math.cos(angle),
            point.y - cy - bounds.height / 2 * math.sin(angle),
          ),
        );
      }
      return bounds.contains(point) &&
              _length(
                    (point.x - cx) / (bounds.width / 2),
                    (point.y - cy) / (bounds.height / 2),
                  ) <
                  1
          ? -nearest
          : nearest;
    default:
      return other.bounds.distanceTo(point);
  }
}

double _length(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

double _toSegment(SpPoint point, SpPoint a, SpPoint b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final along = dx == 0 && dy == 0
      ? 0.0
      : (((point.x - a.x) * dx + (point.y - a.y) * dy) / (dx * dx + dy * dy))
            .clamp(0.0, 1.0);
  return _length(point.x - a.x - along * dx, point.y - a.y - along * dy);
}
