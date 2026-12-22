import 'dart:async';

import 'package:budget/main.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:flutter/material.dart';

class WatchForDayChange extends StatefulWidget {
  final Widget child;
  const WatchForDayChange({required this.child, super.key});

  @override
  _WatchForDayChangeState createState() => _WatchForDayChangeState();
}

class _WatchForDayChangeState extends State<WatchForDayChange> {
  late DateTime _currentDate;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _currentDate = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final DateTime now = DateTime.now();
      if (now.day != _currentDate.day) {
        setState(() {
          _currentDate = now;
        });
        appStateKey.currentState?.refreshAppState();
        homePageStateKey.currentState?.refreshState();
        transactionsListPageStateKey.currentState?.refreshState();
        budgetsListPageStateKey.currentState?.refreshState();
        settingsPageStateKey.currentState?.refreshState();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
