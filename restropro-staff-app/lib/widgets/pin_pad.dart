import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_icon.dart';

/// Big numeric PIN pad with dots, like a phone lock screen.
class PinPad extends StatefulWidget {
  const PinPad(
      {super.key,
      required this.onDone,
      this.length = 4,
      this.error,
      this.busy = false,
      this.variable = false});

  /// 4-6 digits with an OK key (manager Quick PINs can be up to 6).
  final bool variable;
  final Future<bool> Function(String pin) onDone;
  final int length;
  final String? error;
  final bool busy;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  static const _ink = Color(0xFF0F172A);
  static const _soft = Color(0xFFF1F5F9);
  String _pin = '';
  bool _wrong = false;

  Future<void> _key(String k) async {
    if (widget.busy) return;
    HapticFeedback.selectionClick();
    setState(() {
      _wrong = false;
      if (k == '<') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (k != 'OK' &&
          _pin.length < (widget.variable ? 6 : widget.length)) {
        _pin += k;
      }
    });
    final submit = widget.variable
        ? (k == 'OK' && _pin.length >= 4)
        : _pin.length == widget.length;
    if (submit) {
      final ok = await widget.onDone(_pin);
      if (!mounted) return;
      setState(() {
        _wrong = !ok;
        _pin = '';
      });
      if (!ok) HapticFeedback.heavyImpact();
    }
  }

  Widget _btn(String k) => Padding(
        padding: const EdgeInsets.all(6),
        child: Material(
          color: k.isEmpty ? Colors.transparent : _soft,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: k.isEmpty ? null : () => _key(k),
            child: SizedBox(
              width: 76,
              height: 76,
              child: Center(
                child: k == '<'
                    ? const AppIcon(Icons.backspace_outlined, color: _ink)
                    : k == 'OK'
                        ? const AppIcon(Icons.check, color: Color(0xFF2E7D32))
                        : Text(k,
                            style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                color: _ink)),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0;
            i <
                (widget.variable
                    ? (_pin.length < 4 ? 4 : _pin.length)
                    : widget.length);
            i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            margin: const EdgeInsets.symmetric(horizontal: 8),
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _wrong
                  ? Colors.red
                  : i < _pin.length
                      ? const Color(0xFF44A13D)
                      : const Color(0xFFCBD5E1),
            ),
          ),
      ]),
      SizedBox(
        height: 30,
        child: Center(
          child: Text(_wrong ? (widget.error ?? 'Wrong PIN') : '',
              style: const TextStyle(
                  color: Colors.red, fontWeight: FontWeight.w600)),
        ),
      ),
      for (final row in [
        const ['1', '2', '3'],
        const ['4', '5', '6'],
        const ['7', '8', '9'],
        [widget.variable ? 'OK' : '', '0', '<'],
      ])
        Row(mainAxisSize: MainAxisSize.min, children: row.map(_btn).toList()),
    ]);
  }
}
