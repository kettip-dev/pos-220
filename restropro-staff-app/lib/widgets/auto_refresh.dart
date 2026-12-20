import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/api.dart';

/// Loads data on open, then every [interval] while the screen is alive.
mixin AutoRefresh<T extends StatefulWidget, D> on State<T> {
  D? value;
  String? loadError;
  bool loadingFirst = true;
  Timer? _timer;

  Duration get interval => const Duration(seconds: 15);
  Future<D> fetch();

  @override
  void initState() {
    super.initState();
    refresh();
    _timer = Timer.periodic(interval, (_) => refresh(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> refresh({bool silent = false}) async {
    try {
      final v = await fetch();
      if (!mounted) return;
      setState(() {
        value = v;
        loadError = null;
        loadingFirst = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (!silent || value == null) {
        setState(() {
          loadError = e.message;
          loadingFirst = false;
        });
      }
    }
  }
}
