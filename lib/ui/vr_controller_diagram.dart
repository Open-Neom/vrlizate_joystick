import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The face of a VR-PARK carries physical letters different from its input
/// profile. Keep the markings on the buttons and the logical names outside.
class VrControllerDiagram extends StatelessWidget {
  const VrControllerDiagram({
    super.key,
    required this.park,
    this.sharedTriggers = false,
    required this.dual,
    required this.pressed,
    required this.left,
    required this.right,
  });

  final bool park, dual, sharedTriggers;
  final Set<String> pressed;
  final Offset left, right;

  // Printed letter -> VRlizate action. In mouse mode, Android cannot
  // distinguish primary/back from the upper/lower triggers.
  static Map<String, String> parkFace(
    bool sharedTriggers,
    Set<String> pressed,
  ) => sharedTriggers
      ? {
          'C': pressed.contains('R') ? 'R' : 'X',
          'A': 'A',
          'D': pressed.contains('L') ? 'L' : 'Y',
          'B': 'B',
        }
      : const {'C': 'X', 'A': 'R', 'D': 'Y', 'B': 'L'};

  @override
  Widget build(BuildContext context) {
    final english = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
    return Semantics(
      image: true,
      label: park
          ? 'VR-PARK. @ Config, Apps. ${parkFace(sharedTriggers, pressed).entries.map((e) => '${e.key} ${e.value}').join(', ')}. '
                '${english ? "Triggers" : "Gatillos"} A, B.'
          : (english ? 'Gamepad' : 'Mando'),
      value: pressed.join(', '),
      child: AspectRatio(
        aspectRatio: 1.25,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _Diagram(
              park,
              sharedTriggers,
              dual,
              Set.unmodifiable(pressed),
              left,
              right,
              english,
            ),
          ),
        ),
      ),
    );
  }
}

class _Diagram extends CustomPainter {
  _Diagram(
    this.park,
    this.sharedTriggers,
    this.dual,
    this.pressed,
    this.left,
    this.right,
    this.english,
  );

  final bool park, dual, english, sharedTriggers;
  final Set<String> pressed;
  final Offset left, right;

  static const _mint = Color(0xff51f0cc);
  static const _ink = Color(0xff08121e);
  static const _white = Color(0xffedf6ff);
  static const _rim = Color(0xff7c9ab9);
  static const _legends = Color(0xffc4d9ed);
  static const _directions = ['↑', '→', '↓', '←'];

  static Paint _line(Color color, [double width = 1]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width
    ..color = color;

  static Paint _surface(Rect rect, Color top, Color bottom) => Paint()
    ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
      top,
      bottom,
    ]);

  static void _text(
    Canvas c,
    Offset at,
    String label,
    double size,
    Color color, {
    double spacing = 0,
    double? maxWidth,
  }) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: size,
          height: 1,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: spacing,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    c.save();
    c.translate(at.dx, at.dy);
    if (maxWidth != null && text.width > maxWidth) {
      c.scale(maxWidth / text.width);
    }
    text.paint(c, Offset(-text.width / 2, -text.height / 2));
    c.restore();
    text.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = (size.width / 330).clamp(0.0, size.height / 264);
    canvas.save();
    canvas.translate(
      (size.width - 330 * scale) / 2,
      (size.height - 264 * scale) / 2,
    );
    canvas.scale(scale);
    if (park) {
      _remote(canvas);
    } else {
      _gamepad(canvas);
    }
    canvas.restore();
  }

  void _shell(Canvas c, Path outline) {
    final box = outline.getBounds();
    c.drawShadow(outline, const Color(0xb000060c), 4, false);
    c.drawPath(
      outline,
      Paint()
        ..shader = ui.Gradient.linear(
          box.centerLeft,
          box.centerRight,
          const [
            Color(0xff162437),
            Color(0xff485f79),
            Color(0xff2c394b),
            Color(0xff1c2838),
            Color(0xff354960),
            Color(0xff101928),
          ],
          const [0, .075, .27, .77, .94, 1],
        ),
    );
    c.drawPath(
      outline,
      _surface(box, const Color(0x1cbde4ff), const Color(0x66000711)),
    );
    c.drawPath(outline, _line(_rim, 1.15));
  }

  void _remoteShell(Canvas c, double x) {
    c.save();
    c.translate(x, 0);
    _shell(
      c,
      Path()
        ..moveTo(0, 7)
        ..cubicTo(27, 7, 40, 25, 40, 48)
        ..cubicTo(40, 108, 39, 165, 34, 207)
        ..cubicTo(31, 227, 18, 237, 0, 237)
        ..cubicTo(-18, 237, -31, 227, -34, 207)
        ..cubicTo(-39, 165, -40, 108, -40, 48)
        ..cubicTo(-40, 25, -27, 7, 0, 7)
        ..close(),
    );
    c.drawArc(
      const Rect.fromLTWH(-32, 201, 64, 30),
      .55,
      2.04,
      false,
      _line(const Color(0xff0c1623), 1.5),
    );
    c.restore();
  }

  void _remote(Canvas c) {
    _remoteShell(c, 97);
    _remoteShell(c, 233);
    final active = _stick(c, const Offset(97, 43), left, arrows: true);
    _tag(c, const Offset(26, 43), 61, english ? 'Stick' : 'Palanca', active);
    c.drawCircle(const Offset(97, 79), 3.4, Paint()..color = _ink);
    c.drawCircle(
      const Offset(97, 79),
      1.8,
      Paint()
        ..color = pressed.isNotEmpty || active
            ? _mint
            : const Color(0xff7a90ab),
    );
    final face = VrControllerDiagram.parkFace(sharedTriggers, pressed);
    for (final (button, x, y, tagX) in const [
      ('@', 78.0, 89.0, 26.0),
      ('power', 116.0, 89.0, 165.0),
      ('C', 97.0, 122.0, 35.0),
      ('A', 120.0, 149.0, 165.0),
      ('D', 97.0, 176.0, 35.0),
      ('B', 74.0, 149.0, 35.0),
    ]) {
      final action = switch (button) {
        '@' => 'Config',
        'power' => 'Apps',
        _ => face[button]!,
      };
      _button(c, Offset(x, y), button, action, 11);
      _tag(
        c,
        Offset(tagX, y),
        x + (tagX < x ? -14 : 14),
        action,
        pressed.contains(action),
      );
    }
    _text(
      c,
      const Offset(97, 207),
      'VR-PARK',
      9,
      _rim,
      spacing: 1.1,
      maxWidth: 54,
    );

    // The upper rocker is visibly wider and the lower follows the taper
    // of the grip. Both rear switches are unmarked on the actual remote.
    for (final (y, halfWidth, action) in const [
      (46.0, 29.0, 'A'),
      (90.0, 25.0, 'B'),
    ]) {
      final x = halfWidth;
      final trigger = Path()
        ..moveTo(-x + 7, -16)
        ..quadraticBezierTo(0, -19, x - 7, -16)
        ..quadraticBezierTo(x + 1, -15, x, -8)
        ..lineTo(x - 3, 11)
        ..quadraticBezierTo(x - 4, 17, x - 10, 17)
        ..lineTo(10 - x, 17)
        ..quadraticBezierTo(4 - x, 17, 3 - x, 11)
        ..lineTo(-x, -8)
        ..quadraticBezierTo(-x - 1, -15, 7 - x, -16)
        ..close();
      final down = pressed.contains(action);
      c.save();
      c.translate(233, y);
      _keycap(c, trigger, down);
      for (final dy in const [-3.0, 0.0, 3.0]) {
        c.drawLine(
          Offset(-10, dy),
          Offset(10, dy),
          _line(down ? const Color(0xff18705f) : _rim, 1.2),
        );
      }
      c.restore();
      _tag(c, Offset(302, y), 236 + x, action, down);
    }
    // Battery door seam, thumb recess and three shallow ridges.
    final door = Path()
      ..moveTo(205, 127)
      ..quadraticBezierTo(233, 120, 261, 127)
      ..lineTo(256, 202)
      ..quadraticBezierTo(253, 219, 233, 220)
      ..quadraticBezierTo(213, 219, 210, 202)
      ..close();
    c.drawPath(door.shift(const Offset(0, 1)), _line(const Color(0x70698aa8)));
    c.drawPath(door, _line(_ink, 1.4));
    c.drawRRect(
      RRect.fromLTRBR(224, 126, 242, 130, const Radius.circular(2)),
      Paint()..color = _ink,
    );
    for (final y in const [142.0, 146.0, 150.0]) {
      c.drawLine(
        Offset(222, y),
        Offset(244, y),
        _line(const Color(0xff51647a), 1.4),
      );
    }
    _text(
      c,
      const Offset(97, 253),
      english ? 'FRONT' : 'FRENTE',
      10.5,
      _legends,
      spacing: 1.35,
    );
    _text(
      c,
      const Offset(233, 253),
      english ? 'TRIGGERS' : 'GATILLOS',
      10.5,
      _legends,
      spacing: 1.35,
    );
  }

  void _tag(Canvas c, Offset center, double anchor, String label, bool down) {
    final width = label.length == 1 ? 24.0 : 47.0;
    final edge = Offset(anchor, center.dy);
    final color = down ? _mint : _rim;
    c.drawLine(edge, center, _line(color, down ? 1.6 : 1));
    c.drawCircle(edge, 1.65, Paint()..color = color);
    final rect = Rect.fromCenter(center: center, width: width, height: 21);
    final badge = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    c.drawRRect(badge, Paint()..color = down ? _mint : const Color(0xff1a2d43));
    c.drawRRect(badge, _line(color, .9));
    _text(
      c,
      center,
      label,
      label.length == 1 ? 13 : 11.5,
      down ? _ink : _white,
      maxWidth: width - 5,
    );
  }

  void _keycap(Canvas c, Path path, bool down) {
    final box = path.getBounds();
    c.drawPath(path.shift(const Offset(0, 1)), _line(_ink, 4));
    if (down) {
      c.drawPath(
        path,
        Paint()
          ..color = const Color(0x8851f0cc)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    c.drawPath(
      path,
      down
          ? _surface(box, const Color(0xff93ffe5), _mint)
          : _surface(box, const Color(0xff4a6079), const Color(0xff1c2a3b)),
    );
    c.drawPath(path, _line(down ? const Color(0xffb8fff2) : _rim, 1));
  }

  void _button(
    Canvas c,
    Offset center,
    String marking,
    String action,
    double radius,
  ) {
    final down = pressed.contains(action);
    final color = down ? _ink : _white;
    _keycap(
      c,
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      down,
    );
    if (marking == 'power') {
      final stroke = _line(color, 1.6);
      c.drawArc(
        Rect.fromCircle(center: center, radius: 5),
        -1.02,
        5.18,
        false,
        stroke,
      );
      c.drawLine(
        center + const Offset(0, -6.2),
        center + const Offset(0, -.4),
        stroke,
      );
    } else {
      _text(c, center, marking, radius + 2, color);
    }
  }

  bool _stick(Canvas c, Offset at, Offset input, {bool arrows = false}) {
    final directions = [
      for (final arrow in _directions) arrows && pressed.contains(arrow),
    ];
    var vector = input.isFinite ? Offset(input.dx, -input.dy) : Offset.zero;
    if (vector.distance < .03 && directions.contains(true)) {
      vector = Offset(
        (directions[1] ? 1.0 : 0) - (directions[3] ? 1.0 : 0),
        (directions[2] ? 1.0 : 0) - (directions[0] ? 1.0 : 0),
      );
    }
    if (vector.distance > 1) vector /= vector.distance;
    final active = vector.distance > .03;
    c.save();
    c.translate(at.dx, at.dy);
    c.drawCircle(Offset.zero, 26, Paint()..color = _ink);
    c.drawCircle(Offset.zero, 26, _line(active ? _mint : _rim, 1.3));
    c.drawCircle(Offset.zero, 21, _line(const Color(0xff34495f)));
    for (final lit in directions) {
      c.drawLine(
        const Offset(0, -29),
        const Offset(0, -31),
        _line(lit ? _mint : _legends, 2.2),
      );
      c.rotate(1.5707963267948966);
    }
    final cap = vector * 10;
    _keycap(
      c,
      Path()..addOval(Rect.fromCircle(center: cap, radius: 15.5)),
      active,
    );
    c.drawCircle(
      cap,
      11.6,
      _line(active ? const Color(0xff1d947c) : _rim, 1.4),
    );
    c.restore();
    return active;
  }

  void _gamepad(Canvas c) {
    void key(Offset at, double width, String label) {
      final rect = Rect.fromCenter(center: at, width: width, height: 20);
      final down = pressed.contains(label);
      _keycap(
        c,
        Path()
          ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(7))),
        down,
      );
      _text(c, at, label, 11.5, down ? _ink : _white, maxWidth: width - 4);
    }

    key(const Offset(72, 33), 47, 'L2');
    key(const Offset(258, 33), 47, 'R2');
    _shell(
      c,
      Path()
        ..moveTo(67, 53)
        ..cubicTo(31, 53, 21, 103, 11, 183)
        ..cubicTo(4, 243, 40, 257, 67, 225)
        ..lineTo(98, 189)
        ..quadraticBezierTo(108, 179, 128, 179)
        ..lineTo(202, 179)
        ..quadraticBezierTo(222, 179, 232, 189)
        ..lineTo(263, 225)
        ..cubicTo(290, 257, 326, 243, 319, 183)
        ..cubicTo(309, 103, 299, 53, 263, 53)
        ..quadraticBezierTo(165, 66, 67, 53)
        ..close(),
    );
    key(const Offset(72, 57), 64, 'L');
    key(const Offset(258, 57), 64, 'R');
    key(const Offset(139, 97), 46, 'Config');
    key(const Offset(191, 97), 46, 'Apps');
    _stick(c, const Offset(74, 110), left);
    if (dual) _stick(c, const Offset(209, 150), right);
    for (final (label, x, y) in const [
      ('Y', 258.0, 87.0),
      ('B', 285.0, 114.0),
      ('A', 258.0, 141.0),
      ('X', 231.0, 114.0),
    ]) {
      _button(c, Offset(x, y), label, label, 13);
    }
    c.save();
    c.translate(dual ? 121 : 165, 147);
    c.drawCircle(Offset.zero, 27, Paint()..color = _ink);
    for (final direction in _directions) {
      final lit = pressed.contains(direction);
      c.drawRRect(
        RRect.fromLTRBR(-8, -24, 8, -4, const Radius.circular(3)),
        Paint()..color = lit ? _mint : const Color(0xff405570),
      );
      c.drawPath(
        Path()
          ..moveTo(-4, -14)
          ..lineTo(0, -18)
          ..lineTo(4, -14),
        _line(lit ? _ink : _white, 1.5),
      );
      c.rotate(1.5707963267948966);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Diagram oldDelegate) =>
      park != oldDelegate.park ||
      sharedTriggers != oldDelegate.sharedTriggers ||
      dual != oldDelegate.dual ||
      english != oldDelegate.english ||
      left != oldDelegate.left ||
      right != oldDelegate.right ||
      pressed.length != oldDelegate.pressed.length ||
      !pressed.containsAll(oldDelegate.pressed);
}
