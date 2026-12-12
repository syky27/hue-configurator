const powerOnLabels = {
  'safety': 'Safety',
  'powerfail': 'Power loss recovery',
  'last_on_state': 'Last on state',
  'custom': 'Custom',
};

String powerOnStatus(Object? value) {
  if (value == null) return 'Unsupported (not reported)';
  if (value is! Map) return 'Unknown';
  final preset = value['preset'];
  final label =
      powerOnLabels[preset] ??
      (preset is String && preset.isNotEmpty ? 'Unknown ($preset)' : 'Unknown');
  return switch (value['configured']) {
    true => label,
    false => '$label (not yet configured)',
    _ => '$label (configuration unconfirmed)',
  };
}

Object? _field(Object? value, String key) => value is Map ? value[key] : null;

/// Builds a PUT value from a GET value. Only Custom takes nested settings.
Map<String, dynamic>? restorablePowerOn(Object? value) {
  if (value is! Map || value['configured'] != true) return null;
  final preset = value['preset'];
  if (!powerOnLabels.containsKey(preset)) return null;
  if (preset != 'custom') return {'preset': preset};

  final result = <String, dynamic>{'preset': preset};
  for (final section in ['on', 'dimming', 'color']) {
    final settings = value[section];
    if (settings == null && section != 'on') continue;
    final mode = _field(settings, 'mode');
    if (mode == 'previous' || (section == 'on' && mode == 'toggle')) {
      result[section] = {'mode': mode};
      continue;
    }
    final payload = switch ((section, mode)) {
      ('on', 'on') => switch (_field(_field(settings, 'on'), 'on')) {
        final bool on => {'on': on},
        _ => null,
      },
      ('dimming', 'dimming') => switch (_field(
        _field(settings, 'dimming'),
        'brightness',
      )) {
        final num brightness when brightness > 0 && brightness <= 100 => {
          'brightness': brightness,
        },
        _ => null,
      },
      ('color', 'color_temperature') => switch (_field(
        _field(settings, 'color_temperature'),
        'mirek',
      )) {
        final int mirek when mirek > 0 => {'mirek': mirek},
        _ => null,
      },
      ('color', 'color') => switch (_field(_field(settings, 'color'), 'xy')) {
        {'x': final num x, 'y': final num y}
            when x >= 0 && x <= 1 && y >= 0 && y <= 1 =>
          {
            'xy': {'x': x, 'y': y},
          },
        _ => null,
      },
      _ => null,
    };
    if (payload == null) return null;
    result[section] = {'mode': mode, mode as String: payload};
  }
  return result;
}
