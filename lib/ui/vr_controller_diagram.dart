import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Visualizes the active hardware controller in real time during calibration
/// and diagnostics:
/// - [park]: 1-handed VR-PARK wand (`FRENTE` + `GATILLOS`).
/// - [splitJoyCon]: **Two separate Nintendo Switch / LinYuvo KS31 split
///   Joy-Cons** (`Joy-Con (L)` + `Joy-Con (R)`) with glowing RGB analog rings,
///   Switch ABXY (`X` top, `A` right, `B` bottom, `Y` left), `ZL`/`L`/`ZR`/`R`,
///   inner rail `SL`/`SR` + 4 blue status LEDs, live inter-controller VR
///   distance gauge, subtle IMU tilt, and active VR laser indicator.
/// - Default: classic single-body gamepad (`_gamepad`).
class VrControllerDiagram extends StatelessWidget {
  const VrControllerDiagram({
    super.key,
    required this.park,
    this.sharedTriggers = false,
    this.splitJoyCon = false,
    this.leftConnected = true,
    this.rightConnected = true,
    this.laserActive = false,
    this.interControllerDistanceCm = 32.0,
    this.leftPitchRad = 0.0,
    this.leftYawRad = 0.0,
    this.leftRollRad = 0.0,
    this.rightPitchRad = 0.0,
    this.rightYawRad = 0.0,
    this.rightRollRad = 0.0,
    this.leftMotionOffset = Offset.zero,
    this.rightMotionOffset = Offset.zero,
    this.leftAccelTilt = Offset.zero,
    this.rightAccelTilt = Offset.zero,
    this.leftImuActive = false,
    this.rightImuActive = false,
    this.leftHasAccel = false,
    this.rightHasAccel = false,
    this.laserAim = Offset.zero,
    this.leftLaserAim = Offset.zero,
    required this.dual,
    required this.pressed,
    required this.left,
    required this.right,
  });

  final bool park, dual, sharedTriggers, splitJoyCon;
  final bool leftConnected, rightConnected, laserActive;
  final bool leftImuActive, rightImuActive, leftHasAccel, rightHasAccel;
  final double interControllerDistanceCm;
  final double leftPitchRad, leftYawRad, leftRollRad;
  final double rightPitchRad, rightYawRad, rightRollRad;
  final Offset leftMotionOffset, rightMotionOffset;
  final Offset leftAccelTilt, rightAccelTilt;
  final Offset laserAim, leftLaserAim;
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
          : splitJoyCon
          ? (english
                ? 'Split LinYuvo KS31-04 (L) and (R) VR controllers'
                : 'Mandos divididos LinYuvo KS31-04 (Izq + Der)')
          : (english ? 'Gamepad' : 'Mando'),
      value: pressed.join(', '),
      child: AspectRatio(
        aspectRatio: 1.25,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _Diagram(
              park,
              sharedTriggers,
              splitJoyCon,
              leftConnected,
              rightConnected,
              laserActive,
              interControllerDistanceCm,
              leftPitchRad,
              leftYawRad,
              leftRollRad,
              rightPitchRad,
              rightYawRad,
              rightRollRad,
              leftMotionOffset,
              rightMotionOffset,
              leftAccelTilt,
              rightAccelTilt,
              leftImuActive,
              rightImuActive,
              leftHasAccel,
              rightHasAccel,
              laserAim,
              leftLaserAim,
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
    this.splitJoyCon,
    this.leftConnected,
    this.rightConnected,
    this.laserActive,
    this.interControllerDistanceCm,
    this.leftPitchRad,
    this.leftYawRad,
    this.leftRollRad,
    this.rightPitchRad,
    this.rightYawRad,
    this.rightRollRad,
    this.leftMotionOffset,
    this.rightMotionOffset,
    this.leftAccelTilt,
    this.rightAccelTilt,
    this.leftImuActive,
    this.rightImuActive,
    this.leftHasAccel,
    this.rightHasAccel,
    this.laserAim,
    this.leftLaserAim,
    this.dual,
    this.pressed,
    this.left,
    this.right,
    this.english,
  );

  final bool park, dual, english, sharedTriggers, splitJoyCon;
  final bool leftConnected, rightConnected, laserActive;
  final bool leftImuActive, rightImuActive, leftHasAccel, rightHasAccel;
  final double interControllerDistanceCm;
  final double leftPitchRad, leftYawRad, leftRollRad;
  final double rightPitchRad, rightYawRad, rightRollRad;
  final Offset leftMotionOffset, rightMotionOffset;
  final Offset leftAccelTilt, rightAccelTilt;
  final Offset laserAim, leftLaserAim;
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
    } else if (splitJoyCon) {
      _splitJoyCons(canvas);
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

  static double _wrapAngle(double rad) {
    if (!rad.isFinite) return 0.0;
    var a = rad;
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  /// Applies full 6-axis 3D perspective including continuous **360° barrel
  /// roll** (`rotateY` around each controller's longitudinal axis).
  ///
  /// Returns `true` when the controller is flipped past `±90°` so the caller
  /// renders its contoured back shell (`ZL`/`ZR` triggers) instead of the
  /// front buttons.
  bool _apply3dHandTransform(
    Canvas c, {
    required Offset pivot,
    required double pitchRad,
    required double yawRad,
    required double rollRad,
    required Offset motionOffset,
  }) {
    final safePitch = (pitchRad.isFinite ? pitchRad : 0.0).clamp(-1.1, 1.1);
    final safeYaw = (yawRad.isFinite ? yawRad : 0.0).clamp(-1.1, 1.1);
    final wrappedRoll = _wrapAngle(rollRad);
    final isBackFace = math.cos(wrappedRoll) < 0.0;
    final faceRoll = isBackFace ? _wrapAngle(wrappedRoll - math.pi) : wrappedRoll;
    final mx = motionOffset.isFinite ? motionOffset.dx.clamp(-1.0, 1.0) : 0.0;
    final my = motionOffset.isFinite ? motionOffset.dy.clamp(-1.0, 1.0) : 0.0;

    // 3D spatial glide: moving hand left/right/up/down shifts the controller in
    // the exact same screen direction (negative yaw = left, positive pitch = up).
    final shiftX = (safeYaw * 12.0 + mx * 6.0).clamp(-16.0, 16.0);
    final shiftY = (-safePitch * 12.0 - my * 6.0).clamp(-16.0, 16.0);

    // Prevent zero-width collapse at exactly ±90° so the 3D shell stays visible
    // as a slim profile edge during full 360° barrel rolls.
    final effectiveYRot = (-faceRoll - safeYaw * 0.28).clamp(-1.42, 1.42);
    final perspective = Matrix4.identity()
      ..setEntry(3, 2, 0.0024)
      ..rotateX(safePitch * 0.44)
      ..rotateY(effectiveYRot);

    c.translate(pivot.dx + shiftX, pivot.dy + shiftY);
    c.transform(perspective.storage);
    c.translate(-pivot.dx, -pivot.dy);
    return isBackFace;
  }

  void _drawBarrelEdgeProfile(
    Canvas c, {
    required Offset pivot,
    required double pitchRad,
    required double yawRad,
    required double rollRad,
    required Offset motionOffset,
    required bool isLeft,
    required bool connected,
  }) {
    final edgeStrength = (1.0 - math.cos(_wrapAngle(rollRad)).abs() / 0.32)
        .clamp(0.0, 1.0);
    if (edgeStrength <= 0.01) return;
    final safePitch = (pitchRad.isFinite ? pitchRad : 0.0).clamp(-1.1, 1.1);
    final safeYaw = (yawRad.isFinite ? yawRad : 0.0).clamp(-1.1, 1.1);
    final mx = motionOffset.isFinite ? motionOffset.dx.clamp(-1.0, 1.0) : 0.0;
    final my = motionOffset.isFinite ? motionOffset.dy.clamp(-1.0, 1.0) : 0.0;
    final shiftX = (safeYaw * 12.0 + mx * 6.0).clamp(-16.0, 16.0);
    final shiftY = (-safePitch * 12.0 - my * 6.0).clamp(-16.0, 16.0);
    final center = Offset(pivot.dx + shiftX, pivot.dy + shiftY);

    c.save();
    final edgeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 15.0 * edgeStrength + 5.0, height: 184),
      const Radius.circular(7),
    );
    c.drawRRect(
      edgeRect,
      Paint()
        ..color = const Color(0xff101c2d).withValues(alpha: 0.92 * edgeStrength),
    );
    c.drawRRect(
      edgeRect,
      _line(
        (connected ? _mint : _rim).withValues(alpha: 0.7 * edgeStrength),
        1.2,
      ),
    );
    // Show the side rail LED strip when rolling across the rail edge
    final showsRail = (isLeft && math.sin(_wrapAngle(rollRad)) < 0) ||
        (!isLeft && math.sin(_wrapAngle(rollRad)) > 0);
    if (showsRail && connected) {
      for (var i = 0; i < 4; i++) {
        c.drawCircle(
          Offset(center.dx, center.dy - 24 + i * 10.0),
          2.1,
          Paint()
            ..color = (i < 2 ? const Color(0xff38bdf8) : const Color(0xff2b3c50))
                .withValues(alpha: edgeStrength),
        );
      }
    }
    c.restore();
  }

  void _splitJoyCons(Canvas c) {
    // 1. Center spatial VR bridge + Live 3D Laser & Dual-IMU Target Radar
    _drawSplitBridge(c);

    // 2. Left KS31-04 (L) — contoured grip + full 360° barrel roll (Front/Back)
    final leftFlipped = math.cos(_wrapAngle(leftRollRad)) < 0.0;
    c.save();
    if (!leftConnected) {
      c.saveLayer(
        const Rect.fromLTWH(0, 0, 165, 264),
        Paint()..color = const Color(0x6bffffff),
      );
    }
    _drawBarrelEdgeProfile(
      c,
      pivot: const Offset(76, 134),
      pitchRad: leftPitchRad,
      yawRad: leftYawRad,
      rollRad: leftRollRad,
      motionOffset: leftMotionOffset,
      isLeft: true,
      connected: leftConnected,
    );
    final drawLeftBack = _apply3dHandTransform(
      c,
      pivot: const Offset(76, 134),
      pitchRad: leftPitchRad,
      yawRad: leftYawRad,
      rollRad: leftRollRad,
      motionOffset: leftMotionOffset,
    );
    if (drawLeftBack) {
      _drawLeftJoyConBack(c);
    } else {
      _drawLeftJoyCon(c);
    }
    if (!leftConnected) c.restore();
    c.restore();

    // 3. Right KS31-04 (R) — contoured grip + full 360° barrel roll (Front/Back)
    final rightFlipped = math.cos(_wrapAngle(rightRollRad)) < 0.0;
    c.save();
    if (!rightConnected) {
      c.saveLayer(
        const Rect.fromLTWH(165, 0, 165, 264),
        Paint()..color = const Color(0x6bffffff),
      );
    }
    _drawBarrelEdgeProfile(
      c,
      pivot: const Offset(254, 134),
      pitchRad: rightPitchRad,
      yawRad: rightYawRad,
      rollRad: rightRollRad,
      motionOffset: rightMotionOffset,
      isLeft: false,
      connected: rightConnected,
    );
    final drawRightBack = _apply3dHandTransform(
      c,
      pivot: const Offset(254, 134),
      pitchRad: rightPitchRad,
      yawRad: rightYawRad,
      rollRad: rightRollRad,
      motionOffset: rightMotionOffset,
    );
    if (drawRightBack) {
      _drawRightJoyConBack(c);
    } else {
      _drawRightJoyCon(c);
    }
    if (!rightConnected) c.restore();
    c.restore();

    // 4. Live VR Laser Beam connecting Right KS31-04 tip -> Center Target Radar
    _drawLiveLaserBeamOverlay(c);

    // 5. Bottom status badges under each independent controller (with 6-axis dot & DORSO flip tag)
    _drawJoyConStatusBadge(
      c,
      const Offset(78, 250),
      leftFlipped
          ? (english ? 'KS31-04 (L) · BACK' : 'KS31-04 (L) · DORSO')
          : (leftImuActive ? 'KS31-04 (L) · 6E' : 'KS31-04 (L)'),
      leftConnected,
      imuActive: leftImuActive,
      hasAccel: leftHasAccel,
      accelTilt: leftAccelTilt,
    );
    _drawJoyConStatusBadge(
      c,
      const Offset(252, 250),
      rightFlipped
          ? (english ? 'KS31-04 (R) · BACK' : 'KS31-04 (R) · DORSO')
          : (rightImuActive ? 'KS31-04 (R) · 6E' : 'KS31-04 (R)'),
      rightConnected,
      imuActive: rightImuActive,
      hasAccel: rightHasAccel,
      accelTilt: rightAccelTilt,
    );
  }

  Offset _radarTargetPoint(Offset aim) {
    final ax = aim.isFinite ? aim.dx.clamp(-1.0, 1.0) : 0.0;
    final ay = aim.isFinite ? aim.dy.clamp(-1.0, 1.0) : 0.0;
    // Radar box centered at (165, 84), radius ±21 px (+X right, +Y up -> -canvasY)
    return Offset(165.0 + ax * 21.0, 84.0 - ay * 21.0);
  }

  void _drawLiveLaserBeamOverlay(Canvas c) {
    if (!rightConnected && !leftConnected) return;
    final target = _radarTargetPoint(laserAim);
    final rightTip = Offset(
      254.0 + (rightYawRad.isFinite ? rightYawRad.clamp(-1.0, 1.0) * 10.0 : 0.0),
      26.0 - (rightPitchRad.isFinite ? rightPitchRad.clamp(-1.0, 1.0) * 10.0 : 0.0),
    );
    if (laserActive && rightConnected) {
      final beamGlow = Paint()
        ..shader = ui.Gradient.linear(
          rightTip,
          target,
          const [Color(0xee38f6ff), Color(0xaa51f0cc)],
        )
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      final beamCore = Paint()
        ..shader = ui.Gradient.linear(
          rightTip,
          target,
          const [Color(0xffffffff), Color(0xff7efcff)],
        )
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round;
      c.drawLine(rightTip, target, beamGlow);
      c.drawLine(rightTip, target, beamCore);
    } else if (rightImuActive && rightConnected) {
      // Subtle live aim ray preview even before pressing R
      c.drawLine(
        rightTip,
        target,
        _line(const Color(0x4451f0cc), 1.0),
      );
    }
  }

  void _drawSplitBridge(Canvas c) {
    final both = leftConnected && rightConnected;
    final beamColor = both ? const Color(0xaa51f0cc) : const Color(0x557c9ab9);

    // 1. Top Status Pill: Active VR Laser or KS31 6-Axis VR
    final laserRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(165, 36), width: 60, height: 18),
      const Radius.circular(9),
    );
    if (laserActive) {
      c.drawRRect(
        laserRect,
        Paint()
          ..color = const Color(0x6600e5ff)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    c.drawRRect(
      laserRect,
      Paint()
        ..color = laserActive
            ? const Color(0xff0a3c4a)
            : const Color(0xff111f31),
    );
    c.drawRRect(
      laserRect,
      _line(laserActive ? const Color(0xff38f6ff) : const Color(0xff364c64), 1),
    );
    _text(
      c,
      const Offset(165, 36),
      laserActive ? (english ? 'LASER ON' : 'LÁSER ON') : 'KS31-04 3D',
      8.0,
      laserActive ? const Color(0xff7efcff) : _legends,
      spacing: 0.45,
    );

    // 2. Holographic 3D VR Laser & Dual-IMU Target Radar (center = 165, 84)
    const radarCenter = Offset(165, 84);
    final radarBox = RRect.fromRectAndRadius(
      Rect.fromCenter(center: radarCenter, width: 54, height: 54),
      const Radius.circular(10),
    );
    c.drawRRect(radarBox, Paint()..color = const Color(0xff091524));
    c.drawRRect(
      radarBox,
      _line(
        laserActive
            ? const Color(0xff38f6ff)
            : ((leftImuActive || rightImuActive)
                  ? const Color(0xaa51f0cc)
                  : const Color(0xff2b4059)),
        laserActive ? 1.3 : 1.0,
      ),
    );
    // Crosshair & concentric ring
    c.drawLine(
      const Offset(141, 84),
      const Offset(189, 84),
      _line(const Color(0x44607d9e), 0.8),
    );
    c.drawLine(
      const Offset(165, 60),
      const Offset(165, 108),
      _line(const Color(0x44607d9e), 0.8),
    );
    c.drawCircle(radarCenter, 14, _line(const Color(0x3351f0cc), 0.8));

    // Left Joy-Con 3D aim dot (violet/mint)
    if (leftImuActive && leftConnected) {
      final leftDot = _radarTargetPoint(leftLaserAim);
      c.drawCircle(
        leftDot,
        5.5,
        Paint()
          ..color = const Color(0x55c084fc)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      c.drawCircle(leftDot, 2.8, Paint()..color = const Color(0xffd8b4fe));
      _text(
        c,
        leftDot + const Offset(0, -7),
        'L',
        6.5,
        const Color(0xffe9d5ff),
      );
    }

    // Right Joy-Con Laser / 3D aim reticle (bright cyan when laser active)
    if ((rightImuActive && rightConnected) || laserActive) {
      final rightDot = _radarTargetPoint(laserAim);
      final dotColor = laserActive
          ? const Color(0xff38f6ff)
          : const Color(0xff51f0cc);
      c.drawCircle(
        rightDot,
        laserActive ? 7.5 : 5.5,
        Paint()
          ..color = dotColor.withValues(alpha: laserActive ? 0.55 : 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      c.drawCircle(rightDot, laserActive ? 3.5 : 2.8, Paint()..color = dotColor);
      if (laserActive) {
        c.drawCircle(rightDot, 6.2, _line(const Color(0xffa5f3fc), 0.9));
      }
      _text(
        c,
        rightDot + const Offset(0, 7.5),
        'R',
        6.5,
        laserActive ? const Color(0xff9cfcff) : _mint,
      );
    }

    // 3. Wireless separation waves + live Distance Pill (center = 165, 142)
    for (final dx in const [-16.0, 16.0]) {
      final sign = dx < 0 ? -1.0 : 1.0;
      c.drawArc(
        Rect.fromCenter(center: Offset(165 + dx, 142), width: 14, height: 24),
        sign < 0 ? -0.85 : math.pi - 0.85,
        1.7,
        false,
        _line(beamColor, 1.2),
      );
    }
    final distLabel = '${interControllerDistanceCm.round()} cm';
    final distRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(165, 142), width: 46, height: 19),
      const Radius.circular(9.5),
    );
    c.drawRRect(distRect, Paint()..color = const Color(0xff0d1c2e));
    c.drawRRect(distRect, _line(both ? _mint : _rim, 1.0));
    _text(c, const Offset(165, 142), distLabel, 9.0, both ? _mint : _legends);

    // 4. Bottom 6-axis Gyro + Accel active summary
    final dualImu = leftImuActive && rightImuActive;
    final anyAccel = leftHasAccel || rightHasAccel;
    _text(
      c,
      const Offset(165, 192),
      dualImu
          ? (anyAccel ? 'DUAL 6-EJES\nGIRO + ACEL' : 'DUAL IMU\nL + R ✓')
          : (english ? 'SPLIT\nDUAL-HAND' : '2 MANDOS\nINDEP.'),
      7.2,
      dualImu ? _mint : const Color(0xff6b84a0),
      spacing: 0.5,
    );
  }

  void _drawLeftJoyCon(Canvas c) {
    // 1. Top outer ZL trigger & inner L curved bumper
    _joyConShoulder(
      c,
      const Rect.fromLTWH(42, 16, 40, 16),
      'ZL',
      pressed.contains('ZL') || pressed.contains('L2'),
      roundLeft: true,
    );
    _joyConShoulder(
      c,
      const Rect.fromLTWH(58, 34, 58, 13),
      'L',
      pressed.contains('L'),
      roundLeft: true,
    );

    // 2. Inner right slide rail (straight edge like Switch Joy-Con L)
    final railRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(121, 52, 8, 164),
      const Radius.circular(3),
    );
    c.drawRRect(railRect, Paint()..color = const Color(0xff0b1320));
    c.drawRRect(railRect, _line(const Color(0xff3a506b), 0.9));

    // Inner rail SL & SR tactile tabs + 4 blue status LEDs (matches KS31 photo!)
    _railButton(c, const Offset(127, 78), 'SL', pressed.contains('SL (Izq)'));
    _railLeds(c, 126, leftConnected);
    _railButton(c, const Offset(127, 174), 'SR', pressed.contains('SR (Izq)'));

    // 3. Ergonomic Joy-Con (L) contoured shell (straight right rail, curved left grip)
    final outline = Path()
      ..moveTo(122, 46)
      ..lineTo(69, 46)
      ..cubicTo(45, 46, 35, 65, 33, 94)
      ..cubicTo(30, 136, 29, 178, 37, 212)
      ..cubicTo(42, 231, 57, 236, 73, 229)
      ..cubicTo(88, 222, 102, 217, 122, 217)
      ..close();
    _shell(c, outline);

    // Subtle matte-grip seam accent on left palm contour
    c.drawPath(
      Path()
        ..moveTo(41, 162)
        ..quadraticBezierTo(38, 198, 49, 220),
      _line(const Color(0x4089accb), 1.1),
    );

    // 4. Minus (−) button near top inner edge
    final minusDown = pressed.contains('−') || pressed.contains('-');
    final minusRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(108, 60), width: 15, height: 6.5),
      const Radius.circular(3.5),
    );
    _keycap(c, Path()..addRRect(minusRect), minusDown);
    c.drawLine(
      const Offset(104, 60),
      const Offset(112, 60),
      _line(minusDown ? _ink : _white, 1.5),
    );

    // 5. Left Analog Stick with signature KS31 RGB luminous halo ring (upper-left!)
    _rgbRingStick(
      c,
      const Offset(76, 94),
      left,
      clickPressed: pressed.contains('L3'),
      ringRadius: 24,
      connected: leftConnected,
    );

    // 6. Classic sculpted '+' D-Pad (middle-left, exact match to KS31 photo!)
    _crossDpad(c, const Offset(76, 152));

    // 7. Bottom twin round buttons: T (Turbo) & Capture (O)
    _miniRoundButton(c, const Offset(63, 198), 'T', false);
    _miniRoundButton(
      c,
      const Offset(93, 198),
      'O',
      pressed.contains('O'),
      isCapture: true,
    );
  }

  void _drawRightJoyCon(Canvas c) {
    // 0. Live VR Laser Beam shooting out of the top of Joy-Con (R) when active!
    if (laserActive && rightConnected) {
      final beamGlow = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(254, 24),
          const Offset(254, 0),
          const [Color(0xee38f6ff), Color(0x0038f6ff)],
        )
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      final beamCore = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(254, 24),
          const Offset(254, 0),
          const [Color(0xffffffff), Color(0x0051f0cc)],
        )
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      c.drawLine(const Offset(254, 24), const Offset(254, 2), beamGlow);
      c.drawLine(const Offset(254, 24), const Offset(254, 2), beamCore);
      c.drawCircle(
        const Offset(254, 6),
        3.5,
        Paint()..color = const Color(0xff9cfcff),
      );
    }

    // 1. Top outer ZR trigger (Láser 3D!) & inner R bumper (Clic / Disparo)
    _joyConShoulder(
      c,
      const Rect.fromLTWH(248, 16, 40, 16),
      'ZR',
      pressed.contains('ZR') || pressed.contains('R2') || laserActive,
      roundLeft: false,
    );
    _joyConShoulder(
      c,
      const Rect.fromLTWH(214, 34, 58, 13),
      'R',
      pressed.contains('R'),
      roundLeft: false,
    );

    // 2. Inner left slide rail (straight edge like Switch Joy-Con R)
    final railRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(201, 52, 8, 164),
      const Radius.circular(3),
    );
    c.drawRRect(railRect, Paint()..color = const Color(0xff0b1320));
    c.drawRRect(railRect, _line(const Color(0xff3a506b), 0.9));

    // Inner rail SR (top) & SL (bottom) tactile tabs + 4 blue status LEDs
    // (matches physical Joy-Con (R) & LinYuvo KS31 right rail orientation!)
    _railButton(c, const Offset(203, 78), 'SR', pressed.contains('SR (Der)'));
    _railLeds(c, 204, rightConnected);
    _railButton(c, const Offset(203, 174), 'SL', pressed.contains('SL (Der)'));

    // 3. Ergonomic Joy-Con (R) contoured shell (straight left rail, curved right grip)
    final outline = Path()
      ..moveTo(208, 46)
      ..lineTo(261, 46)
      ..cubicTo(285, 46, 295, 65, 297, 94)
      ..cubicTo(300, 136, 301, 178, 293, 212)
      ..cubicTo(288, 231, 273, 236, 257, 229)
      ..cubicTo(242, 222, 228, 217, 208, 217)
      ..close();
    _shell(c, outline);

    // Subtle matte-grip seam accent on right palm contour
    c.drawPath(
      Path()
        ..moveTo(289, 162)
        ..quadraticBezierTo(292, 198, 281, 220),
      _line(const Color(0x4089accb), 1.1),
    );

    // 4. Plus (+) button near top inner edge
    final plusDown = pressed.contains('+');
    _keycap(
      c,
      Path()..addOval(Rect.fromCircle(center: const Offset(222, 60), radius: 7.5)),
      plusDown,
    );
    c.drawLine(
      const Offset(218.5, 60),
      const Offset(225.5, 60),
      _line(plusDown ? _ink : _white, 1.5),
    );
    c.drawLine(
      const Offset(222, 56.5),
      const Offset(222, 63.5),
      _line(plusDown ? _ink : _white, 1.5),
    );

    // 5. Authentic Switch / LinYuvo KS31 ABXY diamond (X top, A right, B bottom, Y left!)
    for (final (label, x, y) in const [
      ('X', 255.0, 74.0),
      ('A', 276.0, 94.0),
      ('B', 255.0, 114.0),
      ('Y', 234.0, 94.0),
    ]) {
      _button(c, Offset(x, y), label, label, 10.5);
    }

    // 6. Right Analog Stick with signature KS31 RGB luminous halo ring (lower-right!)
    _rgbRingStick(
      c,
      const Offset(252, 154),
      right,
      clickPressed: pressed.contains('R3'),
      ringRadius: 24,
      connected: rightConnected,
    );

    // 7. Bottom twin round buttons: Home (⌂) & T (Turbo)
    _miniRoundButton(
      c,
      const Offset(237, 198),
      'Home',
      pressed.contains('Home'),
      isHome: true,
    );
    _miniRoundButton(c, const Offset(267, 198), 'T', false);
  }

  /// Ergonomic matte rear shell of Left KS31-04 shown when barrel-rolled past ±90°.
  /// Mirrored horizontally around pivot `x = 76` so the straight rail now sits on
  /// the left and the sculpted palm grip + curved `ZL` rear trigger sit on the right.
  void _drawLeftJoyConBack(Canvas c) {
    // Straight rail on left (mirrored from front x=121..129 around x=76 -> x=23..31)
    final railRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(23, 52, 8, 164),
      const Radius.circular(3),
    );
    c.drawRRect(railRect, Paint()..color = const Color(0xff0b1320));
    c.drawRRect(railRect, _line(const Color(0xff3a506b), 0.9));

    // Rear contoured matte shell (mirrored across x = 76)
    final outline = Path()
      ..moveTo(30, 46)
      ..lineTo(83, 46)
      ..cubicTo(107, 46, 117, 65, 119, 94)
      ..cubicTo(122, 136, 123, 178, 115, 212)
      ..cubicTo(110, 231, 95, 236, 79, 229)
      ..cubicTo(64, 222, 50, 217, 30, 217)
      ..close();
    _drawRearShellBase(c, outline, isLeft: true);

    // Prominent ergonomic ZL rear trigger paddle + top L bumper lip
    final zlDown = pressed.contains('ZL') || pressed.contains('L2');
    _joyConShoulder(
      c,
      const Rect.fromLTWH(64, 48, 46, 26),
      'ZL',
      zlDown,
      roundLeft: false,
    );
    _joyConShoulder(
      c,
      const Rect.fromLTWH(38, 32, 56, 13),
      'L',
      pressed.contains('L'),
      roundLeft: false,
    );

    // Sculpted palm swell & rear macro/release detail
    final gripContour = RRect.fromRectAndRadius(
      const Rect.fromLTWH(52, 108, 56, 94),
      const Radius.circular(24),
    );
    c.drawRRect(gripContour, Paint()..color = const Color(0x55122236));
    c.drawRRect(gripContour, _line(const Color(0x66496482), 1.0));
    c.drawCircle(const Offset(43, 66), 4.5, Paint()..color = const Color(0xff142030));
    c.drawCircle(const Offset(43, 66), 4.5, _line(const Color(0xff46607d), 0.9));
    _text(
      c,
      const Offset(80, 152),
      english ? 'BACK\nL' : 'DORSO\nIZQ',
      9.2,
      const Color(0xff9bb5d0),
      spacing: 0.7,
    );
  }

  /// Ergonomic matte rear shell of Right KS31-04 shown when barrel-rolled past ±90°.
  /// Mirrored horizontally around pivot `x = 254` so the straight rail sits on the
  /// right and the sculpted palm grip + curved `ZR` laser trigger sit on the left.
  void _drawRightJoyConBack(Canvas c) {
    if (laserActive && rightConnected) {
      final beamGlow = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(254, 24),
          const Offset(254, 0),
          const [Color(0xee38f6ff), Color(0x0038f6ff)],
        )
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      final beamCore = Paint()
        ..shader = ui.Gradient.linear(
          const Offset(254, 24),
          const Offset(254, 0),
          const [Color(0xffffffff), Color(0x0051f0cc)],
        )
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      c.drawLine(const Offset(254, 24), const Offset(254, 2), beamGlow);
      c.drawLine(const Offset(254, 24), const Offset(254, 2), beamCore);
    }

    // Straight rail on right (mirrored from front x=201..209 around x=254 -> x=299..307)
    final railRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(299, 52, 8, 164),
      const Radius.circular(3),
    );
    c.drawRRect(railRect, Paint()..color = const Color(0xff0b1320));
    c.drawRRect(railRect, _line(const Color(0xff3a506b), 0.9));

    // Rear contoured matte shell (mirrored across x = 254)
    final outline = Path()
      ..moveTo(300, 46)
      ..lineTo(247, 46)
      ..cubicTo(223, 46, 213, 65, 211, 94)
      ..cubicTo(208, 136, 207, 178, 215, 212)
      ..cubicTo(220, 231, 235, 236, 251, 229)
      ..cubicTo(266, 222, 280, 217, 300, 217)
      ..close();
    _drawRearShellBase(c, outline, isLeft: false);

    // Prominent ergonomic ZR rear laser trigger paddle + top R bumper lip
    final zrDown =
        pressed.contains('ZR') || pressed.contains('R2') || laserActive;
    _joyConShoulder(
      c,
      const Rect.fromLTWH(220, 48, 46, 26),
      'ZR',
      zrDown,
      roundLeft: true,
    );
    _joyConShoulder(
      c,
      const Rect.fromLTWH(236, 32, 56, 13),
      'R',
      pressed.contains('R'),
      roundLeft: true,
    );

    // Sculpted palm swell & rear macro/release detail
    final gripContour = RRect.fromRectAndRadius(
      const Rect.fromLTWH(222, 108, 56, 94),
      const Radius.circular(24),
    );
    c.drawRRect(gripContour, Paint()..color = const Color(0x55122236));
    c.drawRRect(gripContour, _line(const Color(0x66496482), 1.0));
    c.drawCircle(const Offset(287, 66), 4.5, Paint()..color = const Color(0xff142030));
    c.drawCircle(const Offset(287, 66), 4.5, _line(const Color(0xff46607d), 0.9));
    _text(
      c,
      const Offset(250, 152),
      english ? 'BACK\nR' : 'DORSO\nDER',
      9.2,
      laserActive ? const Color(0xff7efcff) : const Color(0xff9bb5d0),
      spacing: 0.7,
    );
  }

  void _drawRearShellBase(Canvas c, Path outline, {required bool isLeft}) {
    final bounds = outline.getBounds();
    c.drawPath(
      outline.shift(const Offset(0, 6)),
      Paint()..color = const Color(0x55000000),
    );
    c.drawPath(
      outline,
      Paint()
        ..shader = ui.Gradient.linear(
          bounds.topCenter,
          bounds.bottomCenter,
          const [Color(0xff1e2d3f), Color(0xff0f1824)],
        ),
    );
    c.drawPath(outline, _line(const Color(0xff4c6582), 1.3));
    // Subtle textured micro-grip ridges across rear palm
    final ridgeX = isLeft ? 78.0 : 252.0;
    for (var i = 0; i < 4; i++) {
      final y = 176.0 + i * 7.5;
      c.drawLine(
        Offset(ridgeX - 13, y),
        Offset(ridgeX + 13, y),
        _line(const Color(0x446883a3), 1.0),
      );
    }
  }

  void _joyConShoulder(
    Canvas c,
    Rect rect,
    String label,
    bool down, {
    required bool roundLeft,
  }) {
    final rrect = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(roundLeft ? 10 : 5),
      topRight: Radius.circular(roundLeft ? 5 : 10),
      bottomLeft: const Radius.circular(4),
      bottomRight: const Radius.circular(4),
    );
    _keycap(c, Path()..addRRect(rrect), down);
    _text(c, rect.center, label, 9.5, down ? _ink : _white);
  }

  void _railButton(Canvas c, Offset center, String label, bool down) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 7, height: 22),
      const Radius.circular(3),
    );
    _keycap(c, Path()..addRRect(rect), down);
    final tagX = center.dx < 165 ? center.dx + 12 : center.dx - 12;
    _text(c, Offset(tagX, center.dy), label, 7.2, down ? _mint : _legends);
  }

  void _railLeds(Canvas c, double x, bool connected) {
    for (var i = 0; i < 4; i++) {
      final y = 112.0 + i * 9.0;
      final lit = connected && i < 2;
      if (lit) {
        c.drawCircle(
          Offset(x, y),
          3.4,
          Paint()
            ..color = const Color(0x8838bdf8)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
        );
      }
      c.drawCircle(
        Offset(x, y),
        1.9,
        Paint()..color = lit ? const Color(0xff7dd3fc) : const Color(0xff2b3c50),
      );
    }
  }

  void _rgbRingStick(
    Canvas c,
    Offset at,
    Offset input, {
    required bool clickPressed,
    required double ringRadius,
    required bool connected,
  }) {
    var vector = input.isFinite ? Offset(input.dx, -input.dy) : Offset.zero;
    if (vector.distance > 1) vector /= vector.distance;
    final active = vector.distance > .04 || clickPressed;

    c.save();
    c.translate(at.dx, at.dy);

    // Outer recessed well
    c.drawCircle(Offset.zero, ringRadius, Paint()..color = _ink);

    // Signature LinYuvo KS31 luminous RGB LED ring around the thumbstick
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 3.2 : 2.3
      ..shader = ui.Gradient.sweep(
        Offset.zero,
        connected
            ? (active
                  ? const [
                      Color(0xff51f0cc),
                      Color(0xff38bdf8),
                      Color(0xffc084fc),
                      Color(0xfff472b6),
                      Color(0xff51f0cc),
                    ]
                  : const [
                      Color(0xff38bdf8),
                      Color(0xff818cf8),
                      Color(0xffe879f9),
                      Color(0xff22d3ee),
                      Color(0xff38bdf8),
                    ])
            : const [Color(0xff3b4f66), Color(0xff3b4f66)],
        connected ? const [0.0, 0.25, 0.5, 0.75, 1.0] : const [0.0, 1.0],
      );
    if (connected) {
      c.drawCircle(
        Offset.zero,
        ringRadius - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 6.0 : 4.0
          ..color = active ? const Color(0x6651f0cc) : const Color(0x4438bdf8)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
      );
    }
    c.drawCircle(Offset.zero, ringRadius - 1, ringPaint);

    // Inner travel collar
    c.drawCircle(Offset.zero, ringRadius - 5.5, _line(const Color(0xff2c3f55)));

    // Movable concave thumbstick cap
    final cap = vector * 8.5;
    _keycap(
      c,
      Path()..addOval(Rect.fromCircle(center: cap, radius: 13.5)),
      active,
    );
    c.drawCircle(
      cap,
      9.8,
      _line(active ? const Color(0xff187a67) : _rim, 1.3),
    );
    if (clickPressed) {
      _text(c, cap, 'L/R', 6.5, _ink);
    }
    c.restore();
  }

  void _crossDpad(Canvas c, Offset at) {
    c.save();
    c.translate(at.dx, at.dy);
    // Unified cross recess shadow
    final cross = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(-7, -21, 7, 21),
          const Radius.circular(3.5),
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTRB(-21, -7, 21, 7),
          const Radius.circular(3.5),
        ),
      );
    c.drawPath(cross.shift(const Offset(0, 1.2)), Paint()..color = _ink);
    c.drawPath(cross, Paint()..color = const Color(0xff233346));
    c.drawPath(cross, _line(const Color(0xff5a738f), 0.9));

    for (final direction in _directions) {
      final lit = pressed.contains(direction);
      final arm = RRect.fromLTRBR(-5.5, -19.5, 5.5, -5.5, const Radius.circular(2.5));
      if (lit) {
        c.drawRRect(arm, Paint()..color = _mint);
      }
      c.drawPath(
        Path()
          ..moveTo(-3.2, -11.5)
          ..lineTo(0, -15.0)
          ..lineTo(3.2, -11.5),
        _line(lit ? _ink : _legends, 1.35),
      );
      c.rotate(math.pi / 2);
    }
    // Center concave dimple
    c.drawCircle(Offset.zero, 3.6, Paint()..color = const Color(0xff142030));
    c.restore();
  }

  void _miniRoundButton(
    Canvas c,
    Offset center,
    String label,
    bool down, {
    bool isCapture = false,
    bool isHome = false,
  }) {
    _keycap(
      c,
      Path()..addOval(Rect.fromCircle(center: center, radius: 8.0)),
      down,
    );
    final fg = down ? _ink : _white;
    if (isCapture) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 7.5, height: 7.5),
          const Radius.circular(1.5),
        ),
        _line(fg, 1.15),
      );
      c.drawCircle(center, 1.6, Paint()..color = fg);
    } else if (isHome) {
      final roof = Path()
        ..moveTo(center.dx - 4.2, center.dy + 0.5)
        ..lineTo(center.dx, center.dy - 3.6)
        ..lineTo(center.dx + 4.2, center.dy + 0.5)
        ..lineTo(center.dx + 3.0, center.dy + 0.5)
        ..lineTo(center.dx + 3.0, center.dy + 3.8)
        ..lineTo(center.dx - 3.0, center.dy + 3.8)
        ..lineTo(center.dx - 3.0, center.dy + 0.5)
        ..close();
      c.drawPath(roof, _line(fg, 1.15));
    } else {
      _text(c, center, label, 8.5, fg);
    }
  }

  void _drawJoyConStatusBadge(
    Canvas c,
    Offset center,
    String label,
    bool connected, {
    bool imuActive = false,
    bool hasAccel = false,
    Offset accelTilt = Offset.zero,
  }) {
    final dotColor = connected ? _mint : const Color(0xfff59e0b);
    c.drawCircle(Offset(center.dx - 44, center.dy), 3.0, Paint()..color = dotColor);
    _text(
      c,
      Offset(center.dx + 2, center.dy),
      label,
      8.3,
      connected ? _white : const Color(0xff7f96af),
      spacing: 0.7,
      maxWidth: 82,
    );
    // Mini gravity-bubble accelerometer indicator next to the badge
    if (connected && (imuActive || hasAccel)) {
      final bubbleCenter = Offset(center.dx + 48, center.dy);
      c.drawCircle(bubbleCenter, 5.0, Paint()..color = const Color(0xff0b1625));
      c.drawCircle(bubbleCenter, 5.0, _line(hasAccel ? _mint : _rim, 0.8));
      final bx = accelTilt.isFinite ? accelTilt.dx.clamp(-1.0, 1.0) * 3.0 : 0.0;
      final by = accelTilt.isFinite ? -accelTilt.dy.clamp(-1.0, 1.0) * 3.0 : 0.0;
      c.drawCircle(
        bubbleCenter + Offset(bx, by),
        1.8,
        Paint()..color = hasAccel ? const Color(0xff38f6ff) : _mint,
      );
    }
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
      splitJoyCon != oldDelegate.splitJoyCon ||
      leftConnected != oldDelegate.leftConnected ||
      rightConnected != oldDelegate.rightConnected ||
      laserActive != oldDelegate.laserActive ||
      (interControllerDistanceCm - oldDelegate.interControllerDistanceCm).abs() >
          0.5 ||
      (leftPitchRad - oldDelegate.leftPitchRad).abs() > 0.01 ||
      (leftYawRad - oldDelegate.leftYawRad).abs() > 0.01 ||
      (leftRollRad - oldDelegate.leftRollRad).abs() > 0.01 ||
      (rightPitchRad - oldDelegate.rightPitchRad).abs() > 0.01 ||
      (rightYawRad - oldDelegate.rightYawRad).abs() > 0.01 ||
      (rightRollRad - oldDelegate.rightRollRad).abs() > 0.01 ||
      leftMotionOffset != oldDelegate.leftMotionOffset ||
      rightMotionOffset != oldDelegate.rightMotionOffset ||
      leftAccelTilt != oldDelegate.leftAccelTilt ||
      rightAccelTilt != oldDelegate.rightAccelTilt ||
      leftImuActive != oldDelegate.leftImuActive ||
      rightImuActive != oldDelegate.rightImuActive ||
      leftHasAccel != oldDelegate.leftHasAccel ||
      rightHasAccel != oldDelegate.rightHasAccel ||
      laserAim != oldDelegate.laserAim ||
      leftLaserAim != oldDelegate.leftLaserAim ||
      dual != oldDelegate.dual ||
      english != oldDelegate.english ||
      left != oldDelegate.left ||
      right != oldDelegate.right ||
      pressed.length != oldDelegate.pressed.length ||
      !pressed.containsAll(oldDelegate.pressed);
}
