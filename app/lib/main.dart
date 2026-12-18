import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'native.dart';
import 'pages/detail_page.dart';
import 'pages/home_page.dart';
import 'pages/log_page.dart';
import 'pages/settings_page.dart';
import 'pages/setup_page.dart';
import 'theme.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ReplyXApp());
}

/// Shared app state. The native Kotlin layer owns the database; this caches its state.
class AppController extends ChangeNotifier {
  AppStatus? _status;
  List<Rule> _rules = const [];
  List<String> _conflicts = const [];
  List<MessageTemplate> _templates = const [];
  Object? _error;
  bool _loading = true;

  AppStatus? get status => _status;
  List<Rule> get rules => _rules;
  List<String> get conflicts => _conflicts;
  List<MessageTemplate> get templates => _templates;
  Object? get error => _error;
  bool get loading => _loading;
  Future<void>? _inFlightRefresh;
  DateTime? _lastRefreshAt;

  Future<void> refresh({bool force = false}) {
    final existing = _inFlightRefresh;
    if (existing != null) return existing;
    final last = _lastRefreshAt;
    if (!force &&
        last != null &&
        _status != null &&
        DateTime.now().difference(last).inMilliseconds < 250) {
      return Future.value();
    }
    _lastRefreshAt = DateTime.now();
    final future = _performRefresh().whenComplete(() {
      _inFlightRefresh = null;
    });
    _inFlightRefresh = future;
    return future;
  }

  Future<void> _performRefresh() async {
    try {
      BootstrapPayload? boot;
      try {
        boot = await Native.bootstrap();
      } catch (_) {
        boot = null;
      }
      if (boot != null) {
        _status = boot.status;
        _rules = boot.rulesPayload.rules;
        _conflicts = boot.rulesPayload.conflicts;
        _templates = boot.templates;
      } else {
        final results = await Future.wait([
          Native.status(),
          Native.rulesWithConflicts(),
          Native.templates(),
        ]);
        _status = results[0] as AppStatus;
        final rulesPayload = results[1] as RulesPayload;
        _rules = rulesPayload.rules;
        _conflicts = rulesPayload.conflicts;
        _templates = results[2] as List<MessageTemplate>;
      }
      _error = null;
    } catch (e) {
      _error = e;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> refreshRules() async {
    final payload = await Native.rulesWithConflicts();
    _rules = payload.rules;
    _conflicts = payload.conflicts;
    notifyListeners();
  }

  void adoptRules(List<Rule> rules) {
    _rules = rules;
    notifyListeners();
  }

  void adoptRulesPayload(RulesPayload payload) {
    _rules = payload.rules;
    _conflicts = payload.conflicts;
    notifyListeners();
  }

  void adoptTemplates(List<MessageTemplate> templates) {
    _templates = templates;
    notifyListeners();
  }

  Future<void> set(String key, String value) async {
    _status = await Native.setSetting(key, value);
    notifyListeners();
  }

  Future<void> setPause({required int untilMs, bool? masterEnabled}) async {
    _status = await Native.setPause(
      untilMs: untilMs,
      masterEnabled: masterEnabled,
    );
    notifyListeners();
  }

  void adopt(AppStatus status) {
    _status = status;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController super.notifier,
    required super.child,
  });

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

class ReplyXApp extends StatefulWidget {
  const ReplyXApp({super.key});

  @override
  State<ReplyXApp> createState() => _ReplyXAppState();
}

typedef _ShellSnapshot = ({
  bool loading,
  bool hasStatus,
  bool setupComplete,
  String theme,
});

class _ReplyXAppState extends State<ReplyXApp> with WidgetsBindingObserver {
  final AppController _controller = AppController();
  final GlobalKey<_RootTabsState> _tabsKey = GlobalKey<_RootTabsState>();
  late final ValueNotifier<_ShellSnapshot> _shellState = ValueNotifier(
    _snapshot(),
  );
  String? _pendingRoute;

  _ShellSnapshot _snapshot() => (
    loading: _controller.loading,
    hasStatus: _controller.status != null,
    setupComplete: _controller.status?.setupComplete ?? false,
    theme: _controller.status?.theme ?? 'dark',
  );

  void _syncShellState() {
    final next = _snapshot();
    if (_shellState.value != next) {
      _shellState.value = next;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_syncShellState);

    Native.listen(
      onNavigate: _handleRoute,
      onPermissionsChanged: () => _controller.refresh(),
    );

    _controller.refresh(force: true).then((_) async {
      final route = await Native.takeInitialRoute();
      if (route != null) _handleRoute(route);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_syncShellState);
    _shellState.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleRoute(String route) {
    final tabs = _tabsKey.currentState;
    if (tabs == null) {
      _pendingRoute = route;
      return;
    }
    tabs.openRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.dark;
    return AppScope(
      notifier: _controller,
      child: ValueListenableBuilder<_ShellSnapshot>(
        valueListenable: _shellState,
        builder: (context, shell, _) {
          final theme = appTheme(shell.theme, platformBrightness);

          final overlay = theme.brightness == Brightness.dark
              ? SystemUiOverlayStyle.light.copyWith(
                  statusBarColor: const Color(0x00000000),
                  systemNavigationBarColor: theme.scaffoldBackgroundColor,
                  systemNavigationBarIconBrightness: Brightness.light,
                )
              : SystemUiOverlayStyle.dark.copyWith(
                  statusBarColor: const Color(0x00000000),
                  systemNavigationBarColor: theme.scaffoldBackgroundColor,
                  systemNavigationBarIconBrightness: Brightness.dark,
                );

          return CupertinoApp(
            title: 'ReplyX',
            debugShowCheckedModeBanner: false,
            theme: theme,
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlay,
              child: ColoredBox(
                color: theme.scaffoldBackgroundColor,
                child: SafeArea(top: false, bottom: false, child: child!),
              ),
            ),
            home: Builder(
              builder: (context) {
                if (shell.loading) {
                  return const CupertinoPageScaffold(
                    child: Center(child: CupertinoActivityIndicator()),
                  );
                }
                if (!shell.hasStatus) {
                  return _StartupFailure(
                    error: _controller.error,
                    onRetry: _controller.refresh,
                  );
                }
                if (!shell.setupComplete) {
                  return SetupPage(onFinished: _controller.refresh);
                }
                return _RootTabs(
                  key: _tabsKey,
                  initialRoute: _takePendingRoute(),
                );
              },
            ),
          );
        },
      ),
    );
  }

  String? _takePendingRoute() {
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.exclamationmark_triangle,
                size: 42,
                color: colors.warning,
              ),
              const SizedBox(height: 14),
              Text(
                'ReplyX could not start',
                style: AppText.headline.copyWith(color: colors.label),
              ),
              const SizedBox(height: 6),
              Text(
                '$error',
                textAlign: TextAlign.center,
                style: AppText.footnote.copyWith(color: colors.secondaryLabel),
              ),
              const SizedBox(height: 20),
              PrimaryButton(label: 'Try again', onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}

class _RootTabs extends StatefulWidget {
  const _RootTabs({super.key, this.initialRoute});

  final String? initialRoute;

  @override
  State<_RootTabs> createState() => _RootTabsState();
}

class _RootTabsState extends State<_RootTabs> {
  final CupertinoTabController _tabController = CupertinoTabController();
  final List<GlobalKey<NavigatorState>> _navKeys = List.generate(
    3,
    (_) => GlobalKey<NavigatorState>(),
  );

  int? _logDayFilter;

  @override
  void initState() {
    super.initState();
    final route = widget.initialRoute;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => openRoute(route));
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> openRoute(String route) async {
    final uri = Uri.parse(route);
    final segments = uri.pathSegments;
    if (segments.isEmpty) return;

    if (segments.first == 'log') {
      final day = uri.queryParameters['day'];
      setState(() {
        _logDayFilter = day == null ? null : int.tryParse(day);
      });
      _tabController.index = 1;

      if (segments.length >= 3 && segments[1] == 'outbox') {
        final outboxId = int.tryParse(segments[2]);
        if (outboxId == null) return;
        final detail = await Native.entryForOutbox(outboxId);
        if (detail == null || !mounted) return;
        _navKeys[1].currentState?.push(
          CupertinoPageRoute<void>(
            builder: (_) => DetailPage(callId: detail.id),
          ),
        );
      }
    }
  }

  void _openLogTab() {
    setState(() {
      _logDayFilter = null;
    });
    _tabController.index = 1;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final currentNav = _navKeys[_tabController.index].currentState;
        if (currentNav != null && await currentNav.maybePop()) {
          return;
        }
        if (_tabController.index != 0) {
          setState(() => _tabController.index = 0);
          return;
        }
        await SystemNavigator.pop();
      },
      child: CupertinoTabScaffold(
        controller: _tabController,
        tabBar: CupertinoTabBar(
          backgroundColor: colors.background,
          activeColor: colors.tint,
          inactiveColor: colors.tertiaryLabel,
          border: Border(
            top: BorderSide(color: colors.glassSeparator, width: 0.8),
          ),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.house_fill),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.list_bullet),
              label: 'Log',
            ),
            BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.gear_alt_fill),
              label: 'Settings',
            ),
          ],
        ),
        tabBuilder: (context, index) => CupertinoTabView(
          navigatorKey: _navKeys[index],
          builder: (context) => switch (index) {
            0 => HomePage(
              onOpenTab: (i) => _tabController.index = i,
              onOpenLog: _openLogTab,
            ),
            1 => LogPage(initialDayFilter: _logDayFilter),
            _ => const SettingsPage(),
          },
        ),
      ),
    );
  }
}
