import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/home/home.dart';
import '../../core/programs/switch_program.dart';
import '../../core/programs/try_switch.dart';
import '../app_state.dart';
import '../common/widgets.dart';
import '../theme.dart';

/// Does what using the real switch would do: press, hold (once or dimming
/// while held), flip a rocker, turn the dial. The bridge cannot be sent a
/// fake button event, so the app performs the action itself.
class TryPanel extends StatefulWidget {
  const TryPanel({
    super.key,
    required this.state,
    required this.deviceId,
    required this.onDone,
  });
  final AppState state;
  final String deviceId;
  final VoidCallback onDone;
  @override
  State<TryPanel> createState() => _TryPanelState();
}

class _TryPanelState extends State<TryPanel> {
  TimeOfDay? _at; // null = now
  final _cycle = <String, int>{};
  Timer? _hold;

  AppState get s => widget.state;
  Home get h => s.home;
  SwitchRow? get r =>
      h.switches().where((x) => x.deviceId == widget.deviceId).firstOrNull;

  DateTime get at {
    final now = DateTime.now();
    return _at == null
        ? now
        : DateTime(now.year, now.month, now.day, _at!.hour, _at!.minute);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    s.addListener(_changed); // lights on/off decide what a toggle does
  }

  @override
  void dispose() {
    s.removeListener(_changed);
    _hold?.cancel();
    super.dispose();
  }

  TryResult _result(String id, Gesture g) =>
      tryGesture(r!, id, g, h, at: at, cycleStep: _cycle[id] ?? 0);

  Future<bool> _confirm() async {
    if (s.tryConfirmed) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Try on the real lights?'),
        content: const SizedBox(
          width: 420,
          child: Text(
            'Trying a switch changes the lights it controls, the way the real '
            'switch would. It is not a setting, so it is not in undo history.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Try'),
          ),
        ],
      ),
    );
    if (ok == true) s.tryConfirmed = true;
    return ok == true;
  }

  Future<void> _do(String id, Gesture g, {bool ask = true}) async {
    if (!s.bridge.writesEnabled) {
      toast(context, 'Switch on Allow changes to try a switch.');
      return;
    }
    final t = _result(id, g);
    if (!t.canTry) return;
    if (ask && !await _confirm()) return;
    if (g == Gesture.press) _cycle[id] = (_cycle[id] ?? 0) + 1;
    try {
      await s.bridge.tryLights(t.ops);
    } catch (e) {
      if (mounted) toast(context, 'Could not try it: $e');
    }
    if (mounted) setState(() {});
  }

  /// Mouse down: after the switch's repeat interval the hold starts; a
  /// dimming hold then repeats until mouse up.
  void _holdDown(String id, Duration every) {
    _hold?.cancel();
    if (!s.bridge.writesEnabled || !s.tryConfirmed) {
      _do(id, Gesture.holdStart); // explains or asks; the hold starts over
      return;
    }
    _hold = Timer(every, () {
      _do(id, Gesture.holdStart, ask: false);
      if (_result(id, Gesture.holdRepeat).canTry) {
        _hold = Timer.periodic(
          every,
          (_) => _do(id, Gesture.holdRepeat, ask: false),
        );
      }
    });
  }

  void _holdUp() {
    _hold?.cancel();
    _hold = null;
  }

  Widget _gesture(TryResult t, Widget button) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 150, child: button),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            t.text,
            style: TextStyle(
              fontSize: 12,
              color: t.canTry ? C.ink : C.secondary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _button(String label, VoidCallback? onTap) =>
      OutlinedButton(onPressed: onTap, child: Text(label));

  Widget _holdButton(String id, TryResult t, Duration every) => Listener(
    onPointerDown: t.canTry ? (_) => _holdDown(id, every) : null,
    onPointerUp: (_) => _holdUp(),
    onPointerCancel: (_) => _holdUp(),
    child: OutlinedButton(
      onPressed: t.canTry ? () {} : null,
      child: const Text('Hold'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final row = r;
    if (row == null) return const SizedBox.shrink();
    final rocker = row.mode?.endsWith('rocker') ?? false;
    final labels = switchModels[row.model]?.columns ?? const [];
    final controls = row.buttonIds.keys.toList()..sort();
    Duration every(String id) => Duration(
      milliseconds: (h.byId(id)?['button']?['repeat_interval'] as int?) ?? 800,
    );
    String label(int c) => row.model == 'Hue smart button'
        ? 'Button'
        : row.model == 'Hue wall switch module' && !rocker
        ? 'Button $c'
        : labels.elementAtOrNull(c - 1) ?? 'Button $c';

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Try ${row.name}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: widget.onDone,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Does what the real switch would do now. The switch’s own program '
          'does not run, and a scene cycle here counts its own steps.',
          style: TextStyle(fontSize: 12, color: C.secondary, height: 1.4),
        ),
        if (!s.bridge.writesEnabled)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Switch on Allow changes to try it on the lights.',
              style: TextStyle(color: C.issue),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text('As if it were'),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('try-time'),
              onPressed: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: _at ?? TimeOfDay.now(),
                );
                if (t != null) setState(() => _at = t);
              },
              child: Text(_at == null ? 'now' : _at!.format(context)),
            ),
            if (_at != null)
              TextButton(
                onPressed: () => setState(() => _at = null),
                child: const Text('Back to now'),
              ),
          ],
        ),
        for (final c in controls) ...[
          SectionLabel(
            label(c),
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
          ),
          if (rocker)
            _gesture(
              _result(row.buttonIds[c]!, Gesture.press),
              _button(
                'Flip',
                _result(row.buttonIds[c]!, Gesture.press).canTry
                    ? () => _do(row.buttonIds[c]!, Gesture.press)
                    : null,
              ),
            )
          else ...[
            _gesture(
              _result(row.buttonIds[c]!, Gesture.press),
              _button(
                'Press',
                _result(row.buttonIds[c]!, Gesture.press).canTry
                    ? () => _do(row.buttonIds[c]!, Gesture.press)
                    : null,
              ),
            ),
            if (canHold(row))
              _gesture(
                _holdText(row.buttonIds[c]!),
                _holdButton(
                  row.buttonIds[c]!,
                  _result(row.buttonIds[c]!, Gesture.holdStart),
                  every(row.buttonIds[c]!),
                ),
              ),
          ],
        ],
        if (row.rotaryId case final dial?) ...[
          const SectionLabel('Dial', padding: EdgeInsets.fromLTRB(0, 14, 0, 8)),
          for (final (text, g) in [
            ('Turn right', Gesture.turnRight),
            ('Turn left', Gesture.turnLeft),
            ('Turn to minimum', Gesture.turnToMinimum),
          ])
            _gesture(
              _result(dial, g),
              _button(
                text,
                _result(dial, g).canTry ? () => _do(dial, g) : null,
              ),
            ),
        ],
      ],
    );
  }

  /// "Brightens Kitchen while held" for a dimming hold.
  TryResult _holdText(String id) {
    final t = _result(id, Gesture.holdStart);
    return _result(id, Gesture.holdRepeat).canTry
        ? TryResult(t.ops, '${t.text} while held')
        : t;
  }
}
