import 'package:material_ui/material_ui.dart';

/// 通用异步加载壳：loading / error / data 三态，供各 Tab 复用。
class Loadable<T> extends StatefulWidget {
  const Loadable({
    super.key,
    required this.load,
    required this.builder,
    this.autoLoad = true,
  });
  final Future<T?> Function() load;
  final Widget Function(T data) builder;
  final bool autoLoad;

  @override
  State<Loadable<T>> createState() => _LoadableState<T>();
}

class _LoadableState<T> extends State<Loadable<T>> {
  T? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await widget.load();
      // 加载可能耗时数十秒（lume 现算），期间用户切页会让本 widget 被 dispose；
      // 此时再 setState 会抛 "setState() called after dispose()"。
      if (!mounted) return;
      if (d == null) {
        setState(() {
          _error = 'lume-core 不可用：未找到可执行文件';
          _loading = false;
        });
      } else {
        setState(() {
          _data = d;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ErrorBox(message: _error!, onRetry: _load);
    }
    return widget.builder(_data as T);
  }
}

/// 错误态展示：一行原因 + 重试。
class ErrorBox extends StatelessWidget {
  const ErrorBox({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 40,
              color: Colors.orangeAccent,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}

/// 涨跌颜色（A 股：红涨绿跌）。
Color upDownColor(double v) => v > 0
    ? const Color(0xFFE53935)
    : (v < 0 ? const Color(0xFF43A047) : Colors.white70);

String fmt(double? v, {int dec = 2}) =>
    v == null ? '—' : v.toStringAsFixed(dec);

String pct(double? v) =>
    v == null ? '—' : '${v > 0 ? '+' : ''}${v.toStringAsFixed(2)}%';
