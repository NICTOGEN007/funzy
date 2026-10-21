import 'dart:async';

import 'package:flutter/material.dart' show CircularProgressIndicator;
import 'package:flutter/widgets.dart';
import 'package:funzy_core/funzy_core.dart';

/// Rebuilds with every state the host sends. [onChange] runs once per new
/// state (outside of build) with the one before it, for sounds and haptics.
class GameStateBuilder extends StatefulWidget {
  const GameStateBuilder({
    super.key,
    required this.session,
    required this.builder,
    this.onChange,
  });

  final GameSession session;
  final Widget Function(
    BuildContext context,
    Map<String, dynamic> state,
    Map<String, dynamic>? previous,
  )
  builder;
  final void Function(
    Map<String, dynamic>? previous,
    Map<String, dynamic> state,
  )?
  onChange;

  @override
  State<GameStateBuilder> createState() => _GameStateBuilderState();
}

class _GameStateBuilderState extends State<GameStateBuilder> {
  Map<String, dynamic>? _state;
  Map<String, dynamic>? _previous;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    _state = widget.session.latestState;
    _sub = widget.session.states.listen((s) {
      widget.onChange?.call(_state, s);
      if (!mounted) return;
      setState(() {
        _previous = _state;
        _state = s;
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return widget.builder(context, state, _previous);
  }
}
