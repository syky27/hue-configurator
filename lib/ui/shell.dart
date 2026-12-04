import 'package:flutter/material.dart';

import '../core/schedules/schedules.dart';
import 'app_state.dart';
import 'common/pending_bar.dart';
import 'common/undo_panel.dart';
import 'common/writes_badge.dart';
import 'devices/devices_screen.dart';
import 'lights/lights_screen.dart';
import 'motion/motion_screen.dart';
import 'scenes/scenes_screen.dart';
import 'schedules/schedules_screen.dart';
import 'settings/settings_screen.dart';
import 'switches/switches_screen.dart';
import 'theme.dart';

const appName = 'Hue Configurator';

/// Required by the Hue developer terms (8.3): say whose app this is.
const notSignify = 'Works with Philips Hue. Not a Signify product.';

class Shell extends StatelessWidget {
  const Shell({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Sidebar(state: state),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(state: state),
                Expanded(child: _body()),
                PendingBar(state: state),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body() {
    if (state.loading) return const Center(child: CircularProgressIndicator());
    if (state.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Cannot read the bridge',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(state.error!, style: const TextStyle(color: C.secondary)),
            const SizedBox(height: 16),
            FilledButton(onPressed: state.load, child: const Text('Try again')),
          ],
        ),
      );
    }
    return switch (state.section) {
      Section.lights => LightsScreen(state: state),
      Section.switches => SwitchesScreen(state: state),
      Section.motion => MotionScreen(state: state),
      Section.scenes => ScenesScreen(state: state),
      Section.devices => DevicesScreen(state: state),
      Section.schedules => SchedulesScreen(state: state),
      Section.settings => SettingsScreen(state: state),
    };
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final h = state.home;
    final (title, sub) = switch (state.section) {
      Section.lights => (
        'Lights & rooms',
        '${h.lights().length} lights in ${h.rooms().length} rooms',
      ),
      Section.switches => ('Switches', '${h.switches().length} switches'),
      Section.motion => (
        'Motion',
        'Motion areas use your lights as sensors (MotionAware)',
      ),
      Section.scenes => ('Scenes', '${h.ofType('scene').length} scenes'),
      Section.devices => ('Devices', '${h.devices().length} on this bridge'),
      Section.schedules => (
        'Schedules',
        'Run on the bridge, even when this app is closed',
      ),
      Section.settings => ('Settings', 'Bridges and backups'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
      decoration: const BoxDecoration(
        color: C.panel,
        border: Border(bottom: BorderSide(color: C.border)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: 12),
              Text(
                state.loading ? '' : sub,
                style: const TextStyle(color: C.secondary),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              WritesBadge(state: state),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => showUndoPanel(context, state),
                child: const Text('Undo history'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final h = state.home;
    final issues = h.devices().where((d) => d.hasProblem).length;
    Widget item(Section s, String label, Widget trailing) {
      final on = state.section == s;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: on ? C.panel : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => state.section = s,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  trailing,
                ],
              ),
            ),
          ),
        ),
      );
    }

    Text count(int n) => Text('$n', style: const TextStyle(color: C.secondary));
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
      child: Text(
        t,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: C.secondary,
          letterSpacing: .5,
        ),
      ),
    );

    return Container(
      width: 232,
      color: C.sidebar,
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 4, 10, 12),
            child: Row(
              children: [
                Icon(Icons.lightbulb_outline, color: C.accent, size: 22),
                SizedBox(width: 10),
                Flexible(
                  child: Text(
                    appName,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          label('CONFIGURE'),
          item(Section.lights, 'Lights & rooms', count(h.lights().length)),
          item(Section.switches, 'Switches', count(h.switches().length)),
          item(Section.motion, 'Motion', count(h.motionAreas().length)),
          item(Section.scenes, 'Scenes', count(h.ofType('scene').length)),
          item(Section.schedules, 'Schedules', count(schedulesOf(h).length)),
          label('HARDWARE'),
          item(
            Section.devices,
            'Devices',
            issues == 0
                ? count(h.devices().length)
                : Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: C.issueBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$issues issue${issues == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: C.issue,
                      ),
                    ),
                  ),
          ),
          item(Section.settings, 'Settings', const SizedBox.shrink()),
          const Spacer(),
          const Divider(color: C.control),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: state.error == null ? C.ok : C.issue,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '${state.bridgeLabel} · ${state.error == null ? 'connected' : 'not reachable'}',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Live updates ${state.live ? 'on' : 'waiting'} · ${h.devices().length} devices',
                  style: const TextStyle(fontSize: 12, color: C.secondary),
                ),
                const SizedBox(height: 6),
                const Text(
                  notSignify,
                  style: TextStyle(fontSize: 11, color: C.secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
