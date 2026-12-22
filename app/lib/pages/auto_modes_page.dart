import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../widgets.dart';

const _calendarPermission = 'android.permission.READ_CALENDAR';
const _bluetoothPermission = 'android.permission.BLUETOOTH_CONNECT';

/// Switch Reply Mode on its own: during calendar events and while the car is connected.
class AutoModesPage extends StatefulWidget {
  const AutoModesPage({super.key});

  @override
  State<AutoModesPage> createState() => _AutoModesPageState();
}

class _AutoModesPageState extends State<AutoModesPage>
    with WidgetsBindingObserver {
  ModesPayload? _modes;
  Map<String, dynamic> _auto = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        Native.modes(),
        Native.autoModeStatus(),
      ]);
      if (!mounted) return;
      setState(() {
        _modes = results[0] as ModesPayload;
        _auto = results[1] as Map<String, dynamic>;
      });
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _set(AppController app, String key, String value) async {
    try {
      await app.set(key, value);
      await _load();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _pickMode(
    AppController app,
    String key,
    String title,
    int current,
  ) async {
    final modes = _modes?.modes ?? const [];
    if (modes.isEmpty) {
      await showError(context, 'Create a mode first (Modes → +).');
      return;
    }
    final picked = await showOptionPicker<int>(
      context: context,
      title: title,
      options: [for (final m in modes) m.id],
      labels: [for (final m in modes) m.name],
      current: current,
    );
    if (picked != null) await _set(app, key, '$picked');
  }

  Future<void> _pickCar(AppController app) async {
    if (_auto['bluetoothGranted'] != true) {
      await Native.requestAutoPermission(_bluetoothPermission);
      return;
    }
    final devices = await Native.bondedDevices();
    if (!mounted) return;
    if (devices.isEmpty) {
      await showError(
        context,
        'No paired Bluetooth devices. Pair your car first.',
      );
      return;
    }
    final picked = await showOptionPicker<String>(
      context: context,
      title: 'Car Bluetooth',
      options: [for (final d in devices) d['address'] as String],
      labels: [for (final d in devices) d['name'] as String],
      current:
          (app.status?.settings['driving_bt_address']) ??
          devices.first['address'] as String,
    );
    if (picked == null) return;
    final name = devices.firstWhere((d) => d['address'] == picked)['name'];
    await app.set('driving_bt_name', '$name');
    await _set(app, 'driving_bt_address', picked);
  }

  String _modeName(int id) {
    for (final m in _modes?.modes ?? const <ModeItem>[]) {
      if (m.id == id) return m.name;
    }
    return 'Choose';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final settings = app.status?.settings ?? const <String, String>{};
    int id(String k) => int.tryParse(settings[k] ?? '') ?? 0;
    final calOn = settings['calendar_mode_enabled'] == '1';
    final carOn = settings['driving_mode_enabled'] == '1';
    final calGranted = _auto['calendarGranted'] == true;
    final carName = settings['driving_bt_name'] ?? '';

    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text('Automatic modes'),
      ),
      child: SafeArea(
        child: _modes == null
            ? const Center(child: CupertinoActivityIndicator())
            : ListView(
                children: [
                  InsetSection(
                    header: 'During calendar events',
                    footer:
                        'Uses a mode while an event that shows you as busy is running, then switches back. A mode you pick yourself is never overridden. Checked every few minutes.',
                    children: [
                      InsetTile(
                        title: 'Switch mode during events',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.calendar,
                        ),
                        trailing: BrandSwitch(
                          value: calOn && calGranted,
                          onChanged: (v) async {
                            if (v && !calGranted) {
                              await Native.requestAutoPermission(
                                _calendarPermission,
                              );
                              return;
                            }
                            await _set(
                              app,
                              'calendar_mode_enabled',
                              v ? '1' : '0',
                            );
                          },
                        ),
                      ),
                      if (calOn && calGranted)
                        InsetTile(
                          title: 'Mode',
                          value: _modeName(id('calendar_mode_id')),
                          showChevron: true,
                          onTap: () => _pickMode(
                            app,
                            'calendar_mode_id',
                            'Mode during events',
                            id('calendar_mode_id'),
                          ),
                        ),
                    ],
                  ),
                  InsetSection(
                    header: 'In the car',
                    footer:
                        'Uses a mode while your car\'s Bluetooth is connected. Works without location access.',
                    children: [
                      InsetTile(
                        title: 'Switch mode in the car',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.car_detailed,
                        ),
                        trailing: BrandSwitch(
                          value: carOn,
                          onChanged: (v) =>
                              _set(app, 'driving_mode_enabled', v ? '1' : '0'),
                        ),
                      ),
                      if (carOn) ...[
                        InsetTile(
                          title: 'Car',
                          value: carName.isEmpty ? 'Choose' : carName,
                          showChevron: true,
                          onTap: () => _pickCar(app),
                        ),
                        InsetTile(
                          title: 'Mode',
                          value: _modeName(id('driving_mode_id')),
                          showChevron: true,
                          onTap: () => _pickMode(
                            app,
                            'driving_mode_id',
                            'Mode in the car',
                            id('driving_mode_id'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
      ),
    );
  }
}
