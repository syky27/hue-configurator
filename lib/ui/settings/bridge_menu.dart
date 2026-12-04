import 'package:flutter/material.dart';

import '../app_state.dart';

/// The bridge's name in the nav footer; with several saved bridges, a menu
/// to switch to another one.
class BridgeMenu extends StatelessWidget {
  const BridgeMenu({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final host = state.host;
    final saved = host?.store.bridges ?? const [];
    final name =
        saved.where((b) => b.uid == host?.inUseUid).firstOrNull?.name ??
        state.bridgeLabel;
    final label = Text(
      '$name · ${state.error == null ? 'connected' : 'not reachable'}',
      style: const TextStyle(fontWeight: FontWeight.w500),
    );
    if (host == null || saved.length < 2) return label;
    return PopupMenuButton<String>(
      tooltip: 'Switch bridge',
      onSelected: (uid) => host.use(saved.firstWhere((b) => b.uid == uid)),
      itemBuilder: (_) => [
        for (final b in saved)
          CheckedPopupMenuItem(
            value: b.uid,
            checked: b.uid == host.inUseUid,
            child: Text(b.name),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }
}
