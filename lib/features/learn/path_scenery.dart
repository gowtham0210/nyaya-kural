import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';

/// The legal world behind the Path's road, in layers from back to front: indigo depth gradients and marble veining, three wide
/// architectural backdrops, champagne and indigo light, then the still-life objects standing beside the road. All art is
/// rendered in 3D by tool/render_path_art.py, and **each picture appears only once** on the map.

/// The still-life objects and their width / height, in the order they are met climbing the path.
const pathObjects = <String, double>{
  'courthouse': 358 / 280,
  'justice': 336 / 318,
  'deskgavel': 354 / 234,
  'files': 357 / 258,
  'books': 357 / 241,
  'lamp': 318 / 314,
  'quill': 350 / 309,
  'scroll': 358 / 304,
};

/// The backdrops and their width / height, from the bottom of the map to the top.
const pathBackdrops = <String, double>{
  'courtroom': 592 / 512,
  'library': 564 / 431,
  'dome': 592 / 441,
};

/// Where each backdrop is centred, as a share of the map's height measured from the bottom.
const _backdropAt = [0.17, 0.52, 0.87];

String pathArtAsset(String name) => 'assets/path/$name.webp';

/// One picture and where it stands on the map.
class PathProp {
  const PathProp(this.name, this.rect, {this.backdrop = false});
  final String name;
  final Rect rect;
  final bool backdrop;
}

/// The free width between the road and one edge of the map, around height [y].
double _room(List<Offset> road, double width, double y, {required bool left, required double reach}) {
  var edge = left ? width : 0.0;
  for (final p in road) {
    if (p.dy < y - reach || p.dy > y + reach) continue;
    edge = left ? math.min(edge, p.dx) : math.max(edge, p.dx);
  }
  // Half the widest stop.
  return math.max(0, (left ? edge : width - edge) - 40);
}

/// Lays out the whole scene: the backdrops first (they sit behind the road), then the objects, spread evenly up the map,
/// each on the side with more room and never over the road, a chapter card or another object.
///
/// [cards] are the areas the chapter cards cover. A picture that finds no room is left out rather than squeezed in.
List<PathProp> placeScenery({required List<Offset> road, required double width, required double height, required List<Rect> cards}) {
  final out = <PathProp>[];

  var i = 0;
  for (final MapEntry(key: name, value: aspect) in pathBackdrops.entries) {
    final w = math.min(width * 1.12, 620.0), h = w / aspect;
    final centre = Offset(width / 2 + (i.isEven ? -1 : 1) * width * 0.08, height * (1 - _backdropAt[i++]));
    out.add(PathProp(name, Rect.fromCenter(center: centre, width: w, height: h), backdrop: true));
  }

  final objects = <Rect>[];
  final step = height / pathObjects.length;
  i = 0;
  for (final MapEntry(key: name, value: aspect) in pathObjects.entries) {
    final wanted = height - step * (i++ + 0.4);
    // Look around the wanted height for the roomiest spot, preferring one close to it.
    Rect? best;
    var bestScore = double.negativeInfinity;
    for (var off = 0.0; off < step / 2 + 180; off += 20) {
      for (final y in [wanted - off, wanted + off]) {
        for (final left in const [true, false]) {
          // A little of the object may run off the screen, so it sits in the scene rather than on it.
          final room = _room(road, width, y, left: left, reach: 60) + 14;
          final w = math.min(room, name == 'courthouse' || name == 'justice' ? 184.0 : 160.0);
          final score = w - off * 0.12;
          if (w < 92 || score <= bestScore) continue;
          final h = w / aspect;
          final rect = Rect.fromLTWH(left ? -10 : width + 10 - w, y - h / 2, w, h);
          if (rect.top < 0 || rect.bottom > height) continue;
          if (cards.any(rect.overlaps) || objects.any((o) => o.inflate(36).overlaps(rect))) continue;
          best = rect;
          bestScore = score;
        }
      }
    }
    if (best != null) {
      objects.add(best);
      out.add(PathProp(name, best));
    }
  }
  return out;
}

/// The pictures as widgets, to be drawn over the backdrop painter and under the road.
List<Widget> sceneryWidgets(BuildContext context, List<PathProp> props) {
  final dark = context.p.dark;
  final dpr = MediaQuery.devicePixelRatioOf(context);
  return [
    for (final o in props)
      Positioned.fromRect(
        rect: o.rect,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Image.asset(
              pathArtAsset(o.name),
              key: Key('path-art-${o.name}'),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              cacheWidth: math.min(o.backdrop ? 600 : 360, (o.rect.width * dpr).round()),
              // Backdrops stay far behind; objects are a little muted so the lesson stops stay in front.
              opacity: AlwaysStoppedAnimation(o.backdrop ? (dark ? 0.24 : 0.42) : (dark ? 0.74 : 0.90)),
            ),
          ),
        ),
      ),
  ];
}

/// Depth and light behind the pictures. No new colours: the page background, with the theme's indigo and gold over it.
class PathBackdropPainter extends CustomPainter {
  PathBackdropPainter({required this.props, required this.palette});
  final List<PathProp> props;
  final Palette palette;

  void _glow(Canvas canvas, Offset centre, double radius, Color color, double alpha) {
    final rect = Rect.fromCircle(center: centre, radius: radius);
    canvas.drawCircle(centre, radius, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)]).createShader(rect));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, dark = palette.dark;
    final all = Offset.zero & size;
    canvas.save();
    canvas.clipRect(all);
    canvas.drawRect(all, Paint()..color = palette.bg);

    // Bands of lighter and deeper indigo, so the climb passes from hall to hall.
    final deep = Color.lerp(palette.bg, AppColors.primary, dark ? 0.16 : 0.13)!;
    final bands = math.max(2, (h / 420).round());
    canvas.drawRect(all, Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [for (var i = 0; i <= bands; i++) i.isOdd ? deep : palette.bg]).createShader(all));

    // Marble veining: fine wandering lines, placed by a fixed seed so they never jump between frames.
    final random = math.Random(7);
    final ink = dark ? Colors.white : AppColors.primary;
    final vein = Paint()..style = PaintingStyle.stroke..strokeWidth = 0.8..color = ink.withValues(alpha: dark ? 0.045 : 0.055);
    for (var y = 0.0; y < h; y += 90) {
      var point = Offset(random.nextDouble() * w, y + random.nextDouble() * 90);
      final path = Path()..moveTo(point.dx, point.dy);
      final lean = random.nextBool() ? 1.0 : -1.0;
      for (var k = 0; k < 4; k++) {
        final next = point + Offset(lean * (18 + random.nextDouble() * 46), 8 + random.nextDouble() * 34);
        path.quadraticBezierTo(point.dx + lean * random.nextDouble() * 30, point.dy + random.nextDouble() * 10 - 6, next.dx, next.dy);
        point = next;
      }
      canvas.drawPath(path, vein);
    }

    for (final o in props) {
      if (o.backdrop) {
        // Champagne light from the windows and lamps of each hall, and a shaft of it falling across the floor.
        _glow(canvas, o.rect.center, o.rect.width * 0.62, AppColors.coinGold, dark ? 0.10 : 0.15);
        final top = Offset(o.rect.center.dx, o.rect.top + o.rect.height * 0.3);
        final shaft = Path()
          ..moveTo(top.dx - 26, top.dy)
          ..lineTo(top.dx + 26, top.dy)
          ..lineTo(top.dx + o.rect.width * 0.46, o.rect.bottom + 130)
          ..lineTo(top.dx - o.rect.width * 0.12, o.rect.bottom + 130)
          ..close();
        final bounds = shaft.getBounds();
        canvas.drawPath(shaft, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [AppColors.yellow.withValues(alpha: dark ? 0.06 : 0.12), AppColors.yellow.withValues(alpha: 0)]).createShader(bounds));
      } else {
        // Ambient light behind each object and its shadow on the floor, so it belongs to the ground.
        final gold = o.name == 'lamp' || o.name == 'justice';
        _glow(canvas, o.rect.center, o.rect.width * 0.85, gold ? AppColors.coinGold : AppColors.primary, gold ? (dark ? 0.16 : 0.22) : (dark ? 0.14 : 0.10));
        final floor = Rect.fromCenter(center: Offset(o.rect.center.dx, o.rect.bottom - o.rect.height * 0.10), width: o.rect.width * 1.5, height: o.rect.height * 0.42);
        canvas.drawOval(floor, Paint()..shader = RadialGradient(colors: [AppColors.ink.withValues(alpha: dark ? 0.34 : 0.14), AppColors.ink.withValues(alpha: 0)]).createShader(floor));
      }
    }

    // The sides fall into shade, drawing the eye along the road.
    final shade = AppColors.primaryDark.withValues(alpha: dark ? 0.16 : 0.09);
    canvas.drawRect(all, Paint()..shader = LinearGradient(colors: [shade, shade.withValues(alpha: 0), shade.withValues(alpha: 0), shade], stops: const [0, 0.24, 0.76, 1]).createShader(all));
    canvas.restore();
  }

  @override
  bool shouldRepaint(PathBackdropPainter old) => old.palette.dark != palette.dark || old.props.length != props.length || (props.isNotEmpty && old.props.last.rect != props.last.rect);
}
