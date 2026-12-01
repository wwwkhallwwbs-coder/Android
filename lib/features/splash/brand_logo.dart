import 'package:flutter/material.dart';

/// شعار «مخبزك»: سنبلة قمح داخل دائرة، كما في تصميم شاشة الإقلاع.
///
/// الهندسة واحدة مع أيقونة التطبيق (`tools/make_icons.py`): كل الأطوال بوحدة
/// نصف قطر الدائرة، والمركز في (0,0) والمحور الرأسي نحو الأسفل. غيّر الأرقام في
/// الملفين معاً.
class WheatLogo extends StatelessWidget {
  const WheatLogo({super.key, this.size = 116, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: WheatLogoPainter(color: color),
    );
  }
}

/// حبة قمح: قاعدتها على الساق وطرفها للخارج.
class _Grain {
  const _Grain(this.baseY, this.tipX, this.tipY);

  final double baseY;
  final double tipX;
  final double tipY;
}

class WheatLogoPainter extends CustomPainter {
  const WheatLogoPainter({this.color = Colors.white});

  final Color color;

  /// سمك الخط (نصف القطر = 1).
  static const double strokeUnit = 0.045;

  /// نصف عرض الحبة.
  static const double grainHalfWidth = 0.085;

  /// الساق: من الأسفل (y = 0.63) إلى أسفل الحبة العليا.
  static const double stemBottom = 0.63;
  static const double stemTop = -0.43;

  /// الحبة العليا (على المحور).
  static const _Grain topGrain = _Grain(-0.43, 0, -0.74);

  /// أزواج الحبات الجانبية (اليمنى مرآة اليسرى).
  static const List<_Grain> sideGrains = [
    _Grain(-0.16, -0.23, -0.39),
    _Grain(0.18, -0.21, -0.07),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = r * strokeUnit;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    Offset at(double x, double y) => center + Offset(x * r, y * r);

    canvas.drawCircle(center, r - stroke / 2, paint);
    canvas.drawLine(at(0, stemTop), at(0, stemBottom), paint);
    canvas.drawPath(_leaf(at(0, topGrain.baseY), at(topGrain.tipX, topGrain.tipY), r), paint);
    for (final grain in sideGrains) {
      canvas.drawPath(
        _leaf(at(0, grain.baseY), at(grain.tipX, grain.tipY), r),
        paint,
      );
      canvas.drawPath(
        _leaf(at(0, grain.baseY), at(-grain.tipX, grain.tipY), r),
        paint,
      );
    }
  }

  /// حبة بيضاوية مدببة بين [base] و[tip].
  Path _leaf(Offset base, Offset tip, double r) {
    final mid = Offset.lerp(base, tip, 0.5)!;
    final d = tip - base;
    final normal = Offset(-d.dy, d.dx) / d.distance;
    final bulge = normal * (grainHalfWidth * 2 * r);
    final c1 = mid + bulge;
    final c2 = mid - bulge;
    return Path()
      ..moveTo(base.dx, base.dy)
      ..quadraticBezierTo(c1.dx, c1.dy, tip.dx, tip.dy)
      ..quadraticBezierTo(c2.dx, c2.dy, base.dx, base.dy)
      ..close();
  }

  @override
  bool shouldRepaint(WheatLogoPainter oldDelegate) => oldDelegate.color != color;
}
