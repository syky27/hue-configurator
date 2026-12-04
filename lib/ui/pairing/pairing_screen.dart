import 'package:flutter/material.dart';

import '../../core/bridge/bridge_config.dart';
import '../shell.dart' show appName, notSignify;
import '../theme.dart';
import '../common/widgets.dart';

/// First run: find the bridge, press its link button, pair.
class PairingScreen extends StatefulWidget {
  const PairingScreen({
    super.key,
    required this.onPaired,
    required this.discover,
    this.pair,
    this.keyFileHint,
    this.loadKeyFile,
  });

  final void Function(BridgeConfig) onPaired;
  final Future<List<String>> Function() discover;

  /// Asks the bridge for a key; returns null if the link button was not pressed.
  final Future<String?> Function(String ip)? pair;
  final String? keyFileHint;
  final BridgeConfig Function(String path)? loadKeyFile;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _ip = TextEditingController();
  List<String> _found = const [];
  bool _searching = true;
  bool _pairing = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    try {
      final f = await widget.discover();
      if (!mounted) return;
      setState(() {
        _found = f;
        if (_ip.text.isEmpty && f.isNotEmpty) _ip.text = f.first;
      });
    } catch (_) {
      // discovery is a convenience; the IP can be typed
    }
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _pair() async {
    final ip = _ip.text.trim();
    if (ip.isEmpty || widget.pair == null) return;
    setState(() {
      _pairing = true;
      _message = 'Waiting for the link button… (30 seconds)';
    });
    try {
      final key = await widget.pair!(ip);
      if (!mounted) return;
      if (key == null) {
        setState(
          () => _message =
              'The bridge did not answer, or the link button was not pressed. Try again.',
        );
      } else {
        widget.onPaired(BridgeConfig(ip: ip, appKey: key));
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Pairing failed: $e');
    }
    if (mounted) setState(() => _pairing = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Panel(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(appName, style: TextStyle(color: C.secondary)),
                const SizedBox(height: 6),
                Text(
                  'Connect to your Hue Bridge',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Everything stays on your local network. The app starts read-only. $notSignify',
                  style: TextStyle(color: C.secondary),
                ),
                if (widget.keyFileHint != null) ...[
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: C.warnBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: C.warnBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Found a key file at ${widget.keyFileHint}',
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed: widget.loadKeyFile == null
                              ? null
                              : () => widget.onPaired(
                                  widget.loadKeyFile!(widget.keyFileHint!),
                                ),
                          child: const Text('Use this key'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const SectionLabel('Bridges found on your network'),
                const SizedBox(height: 8),
                if (_searching) const LinearProgressIndicator(),
                if (!_searching && _found.isEmpty)
                  const Text(
                    'None found. Type the bridge’s IP address below.',
                    style: TextStyle(color: C.secondary),
                  ),
                for (final ip in _found)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.router_outlined),
                    title: Text(ip),
                    onTap: () => setState(() => _ip.text = ip),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _ip,
                  decoration: const InputDecoration(
                    labelText: 'Bridge IP address',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Press the round link button on top of the bridge, then click Pair within 30 seconds.',
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _pairing ? null : _pair,
                      child: const Text('Pair'),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: _searching ? null : _search,
                      child: const Text('Search again'),
                    ),
                  ],
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(_message!),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
