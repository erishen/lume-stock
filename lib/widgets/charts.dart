import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// 通用折线图（指标序列）：null/NaN 段断开，自动缩放到数据范围。
class SeriesChart extends StatelessWidget {
  const SeriesChart({
    super.key,
    required this.series,
    this.color,
    this.height = 120,
    this.label,
    this.minY,
    this.maxY,
  });

  final List<double?> series;
  final Color? color;
  final double height;
  final String? label;
  final double? minY;
  final double? maxY;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label!,
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ),
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _SeriesPainter(series, color ?? Colors.amber, minY, maxY),
          ),
        ),
      ],
    );
  }
}

class _SeriesPainter extends CustomPainter {
  _SeriesPainter(this.series, this.color, this.minY, this.maxY);
  final List<double?> series;
  final Color color;
  final double? minY;
  final double? maxY;

  @override
  void paint(Canvas canvas, Size size) {
    final vals = series.whereType<double>().toList();
    if (vals.isEmpty) return;
    var lo = minY ?? vals.reduce(math.min);
    var hi = maxY ?? vals.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final xStep = series.length > 1
        ? size.width / (series.length - 1)
        : size.width;
    double y(double v) => size.height - (v - lo) / (hi - lo) * size.height;

    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final path = ui.Path();
    var pen = false;
    for (var i = 0; i < series.length; i++) {
      final v = series[i];
      if (v == null) {
        pen = false;
        continue;
      }
      final x = i * xStep;
      final yy = y(v);
      if (!pen) {
        path.moveTo(x, yy);
        pen = true;
      } else {
        path.lineTo(x, yy);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SeriesPainter old) =>
      old.series != series || old.color != color;
}

/// 多序列折线叠加（归一化对比）：各序列独立颜色 + 图例，共享 min/max 轴。
class MultiSeriesChart extends StatelessWidget {
  const MultiSeriesChart({super.key, required this.series, this.height = 180});

  /// 每项 `{label, color, values(List<double?>)}`。
  final List<MultiLine> series;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: CustomPaint(painter: _MultiSeriesPainter(series)),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: series
              .map(
                (s) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 3, color: s.color),
                    const SizedBox(width: 4),
                    Text(
                      s.label,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class MultiLine {
  const MultiLine(this.label, this.color, this.values);
  final String label;
  final Color color;
  final List<double?> values;
}

class _MultiSeriesPainter extends CustomPainter {
  _MultiSeriesPainter(this.series);
  final List<MultiLine> series;

  @override
  void paint(Canvas canvas, Size size) {
    final all = <double>[];
    for (final s in series) {
      all.addAll(s.values.whereType<double>());
    }
    if (all.isEmpty) return;
    var lo = all.reduce(math.min);
    var hi = all.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    double y(double v) => size.height - (v - lo) / (hi - lo) * size.height;

    for (final s in series) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      final path = ui.Path();
      final n = s.values.length;
      final xStep = n > 1 ? size.width / (n - 1) : size.width;
      var pen = false;
      for (var i = 0; i < n; i++) {
        final v = s.values[i];
        if (v == null) {
          pen = false;
          continue;
        }
        final x = i * xStep;
        final yy = y(v);
        if (!pen) {
          path.moveTo(x, yy);
          pen = true;
        } else {
          path.lineTo(x, yy);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MultiSeriesPainter old) => old.series != series;
}

/// 蜡烛 K 线 + MA5/MA20 叠加 + 成交量柱 + 买卖点三角。
class CandlestickChart extends StatelessWidget {
  const CandlestickChart({
    super.key,
    required this.dates,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    this.ma5,
    this.ma20,
    this.volume,
    this.buyMarks,
    this.sellMarks,
    this.height = 210,
  });

  final List<String> dates;
  final List<double?> open;
  final List<double?> high;
  final List<double?> low;
  final List<double?> close;
  final List<double?>? ma5;
  final List<double?>? ma20;
  final List<double?>? volume;

  /// 历史买点/卖点索引（K 线上以绿/红三角标注）。
  final List<int>? buyMarks;
  final List<int>? sellMarks;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _CandlePainter(
          open,
          high,
          low,
          close,
          ma5,
          ma20,
          volume,
          buyMarks ?? const [],
          sellMarks ?? const [],
        ),
      ),
    );
  }
}

class _CandlePainter extends CustomPainter {
  _CandlePainter(
    this.open,
    this.high,
    this.low,
    this.close,
    this.ma5,
    this.ma20,
    this.volume,
    this.buyMarks,
    this.sellMarks,
  );
  final List<double?> open;
  final List<double?> high;
  final List<double?> low;
  final List<double?> close;
  final List<double?>? ma5;
  final List<double?>? ma20;
  final List<double?>? volume;
  final List<int> buyMarks;
  final List<int> sellMarks;

  @override
  void paint(Canvas canvas, Size size) {
    final n = close.length;
    if (n == 0) return;
    // 布局：K 线区占上 70%，量能区占下 25%（中间 5% 留白）。
    final kTop = 0.0;
    final kBottom = size.height * 0.70;
    final vTop = size.height * 0.78;
    final vBottom = size.height;

    final lo = [
      ...high.whereType<double>(),
      ...low.whereType<double>(),
      ...open.whereType<double>(),
      ...close.whereType<double>(),
    ];
    if (lo.isEmpty) return;
    var minV = lo.reduce(math.min);
    var maxV = lo.reduce(math.max);
    if (maxV - minV < 1e-9) {
      minV -= 1;
      maxV += 1;
    }
    final xStep = size.width / n;
    final candleW = (xStep * 0.6).clamp(1.0, 12.0);
    double y(double v) =>
        kBottom - (v - minV) / (maxV - minV) * (kBottom - kTop);

    final red = Paint()..color = const Color(0xFFE53935);
    final green = Paint()..color = const Color(0xFF43A047);

    // 量能区范围。
    double? maxVol;
    for (final v in volume ?? const <double?>[]) {
      if (v != null && (maxVol == null || v > maxVol)) maxVol = v;
    }
    final volBase = maxVol ?? 0;
    double volY(double v) =>
        volBase <= 0 ? vTop : vBottom - (v / volBase) * (vBottom - vTop);

    for (var i = 0; i < n; i++) {
      final c = close[i];
      final o = open[i];
      final h = high[i];
      final l = low[i];
      if (c == null || o == null || h == null || l == null) continue;
      final cx = i * xStep + xStep / 2;
      final up = c >= o;
      final paint = up ? red : green;
      // 影线
      canvas.drawLine(
        Offset(cx, y(h)),
        Offset(cx, y(l)),
        paint..strokeWidth = 1,
      );
      // 实体
      final top = y(math.max(c, o));
      final bot = y(math.min(c, o));
      canvas.drawRect(
        Rect.fromLTRB(
          cx - candleW / 2,
          top,
          cx + candleW / 2,
          math.max(bot, top + 1),
        ),
        paint,
      );
      // 量能柱（与蜡烛同色，缩放到量能区）。
      final vol = volume?[i];
      if (vol != null && volBase > 0) {
        canvas.drawRect(
          Rect.fromLTRB(cx - candleW / 2, volY(vol), cx + candleW / 2, vBottom),
          paint..color = paint.color.withValues(alpha: 0.55),
        );
      }
    }

    void line(List<double?>? series, Color color) {
      if (series == null) return;
      final path = ui.Path();
      var pen = false;
      for (var i = 0; i < series.length; i++) {
        final v = series[i];
        if (v == null) {
          pen = false;
          continue;
        }
        final x = i * xStep + xStep / 2;
        final yy = y(v);
        if (!pen) {
          path.moveTo(x, yy);
          pen = true;
        } else {
          path.lineTo(x, yy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke,
      );
    }

    line(ma5, const Color(0xFF42A5F5));
    line(ma20, const Color(0xFFAB47BC));

    // 买卖点三角（K 线区顶部向下）。
    void marks(List<int> idxs, Color color) {
      for (final i in idxs) {
        if (i < 0 || i >= n) continue;
        final cx = i * xStep + xStep / 2;
        final p = Paint()..color = color;
        final path = ui.Path()
          ..moveTo(cx, kTop + 2)
          ..lineTo(cx - 5, kTop + 12)
          ..lineTo(cx + 5, kTop + 12)
          ..close();
        canvas.drawPath(path, p);
      }
    }

    marks(buyMarks, const Color(0xFF43A047));
    marks(sellMarks, const Color(0xFFE53935));
  }

  @override
  bool shouldRepaint(covariant _CandlePainter old) =>
      old.close != close ||
      old.ma5 != ma5 ||
      old.ma20 != ma20 ||
      old.volume != volume ||
      old.buyMarks != buyMarks ||
      old.sellMarks != sellMarks;
}
