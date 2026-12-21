import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'features/tutorial/tutorial_controller.dart';
import 'features/tutorial/tutorial_models.dart';
import 'features/tutorial/tutorial_overlay.dart';
import 'features/tutorial/tutorial_sandbox.dart';
import 'features/tutorial/tutorial_target_registry.dart';
import 'native.dart';
import 'pages/configuration_page.dart';
import 'pages/detail_page.dart';
import 'pages/favorites_page.dart';
import 'pages/guide_page.dart';
import 'pages/home_page.dart';
import 'pages/log_page.dart';
import 'pages/modes_page.dart';
import 'pages/numbers_page.dart';
import 'pages/rule_editor_page.dart';
import 'pages/schedules_page.dart';
import 'pages/settings_page.dart';
import 'pages/setup_page.dart';
import 'pages/templates_page.dart';
import 'pages/whatsapp_link_page.dart';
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
  const ReplyXApp({super.key, this.tutorialController});

  final TutorialController? tutorialController;

  @override
  State<ReplyXApp> createState() => _ReplyXAppState();
}

typedef _ShellSnapshot = ({
  bool loading,
  bool hasStatus,
  bool setupComplete,
  String theme,
  bool sandboxMounted,
});

class _ReplyXAppState extends State<ReplyXApp>
    with WidgetsBindingObserver
    implements TutorialNavigationDelegate {
  final AppController _controller = AppController();
  AppController? _sandboxController;
  late final TutorialController _tutorialController =
      widget.tutorialController ?? TutorialController();
  late final bool _ownsTutorialController = widget.tutorialController == null;
  late final NavigatorObserver _rootNavObserver = _tutorialController
      .createNavigatorObserver();
  final GlobalKey<_RootTabsState> _tabsKey = GlobalKey<_RootTabsState>();
  late final ValueNotifier<_ShellSnapshot> _shellState = ValueNotifier(
    _snapshot(),
  );
  String? _pendingRoute;

  AppController get _activeController =>
      (_tutorialController.isSandboxMounted && _sandboxController != null)
      ? _sandboxController!
      : _controller;

  _ShellSnapshot _snapshot() {
    final active =
        (_tutorialController.isSandboxMounted && _sandboxController != null)
        ? _sandboxController!
        : _controller;
    return (
      loading: active.loading,
      hasStatus: active.status != null,
      setupComplete: active.status?.setupComplete ?? false,
      theme: active.status?.theme ?? 'dark',
      sandboxMounted: _tutorialController.isSandboxMounted,
    );
  }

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
    _tutorialController.attachNavigationDelegate(this);

    Native.listen(
      onNavigate: _handleRoute,
      onPermissionsChanged: () {
        if (!_tutorialController.isSandboxMounted) {
          _controller.refresh();
        }
      },
      onStateChanged: () {
        if (!_tutorialController.isSandboxMounted) {
          _controller.refresh(force: true);
        }
      },
    );

    _controller.refresh(force: true).then((_) async {
      final route = await Native.takeInitialRoute();
      if (route != null) _handleRoute(route);
      if (mounted) {
        await _tutorialController.initialize(
          allowAutoWelcome: _controller.status?.setupComplete ?? false,
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_tutorialController.isSandboxMounted) {
      _controller.refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_syncShellState);
    _sandboxController?.removeListener(_syncShellState);
    _sandboxController?.dispose();
    _tutorialController.attachNavigationDelegate(null);
    if (_ownsTutorialController) {
      _tutorialController.dispose();
    }
    _shellState.dispose();
    _controller.dispose();
    super.dispose();
  }

  // ---- TutorialNavigationDelegate ----------------------------------------------

  @override
  int get currentTabIndex => _tabsKey.currentState?.currentTabIndex ?? 0;

  @override
  AppStatus? get liveStatus => _controller.status;

  @override
  Future<void> onSandboxActivated(TutorialSandbox sandbox) async {
    _sandboxController?.removeListener(_syncShellState);
    _sandboxController?.dispose();
    final ctrl = AppController();
    ctrl.addListener(_syncShellState);
    _sandboxController = ctrl;
    await ctrl.refresh(force: true);
    _syncShellState();
  }

  @override
  Future<void> onSandboxDeactivated() async {
    _sandboxController?.removeListener(_syncShellState);
    _sandboxController?.dispose();
    _sandboxController = null;
    _syncShellState();
    await _controller.refresh(force: true);
  }

  @override
  Future<void> refreshSandboxData() async {
    await _sandboxController?.refresh(force: true);
  }

  @override
  Future<void> switchToTab(int tabIndex) async {
    _tabsKey.currentState?.switchTab(tabIndex);
  }

  @override
  Future<void> popTabToRoot(int tabIndex) async {
    _tabsKey.currentState?.popTabToRoot(tabIndex);
  }

  @override
  Future<void> popSubRoutes() async {
    _tabsKey.currentState?.popAllSubRoutes();
  }

  @override
  Future<void> openRoute(
    TutorialRouteTarget target,
    TutorialSandbox sandbox,
  ) async {
    final tabs = _tabsKey.currentState;
    if (tabs == null) return;
    await tabs.navigateForTutorial(target, sandbox);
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
    return TutorialScope(
      notifier: _tutorialController,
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

          return AppScope(
            notifier: _activeController,
            child: CupertinoApp(
              title: 'ReplyX',
              debugShowCheckedModeBanner: false,
              theme: theme,
              navigatorObservers: [_rootNavObserver],
              builder: (context, child) =>
                  AnnotatedRegion<SystemUiOverlayStyle>(
                    value: overlay,
                    child: ColoredBox(
                      color: theme.scaffoldBackgroundColor,
                      child: Stack(
                        children: [
                          SafeArea(top: false, bottom: false, child: child!),
                          TutorialOverlayHost(controller: _tutorialController),
                        ],
                      ),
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
                      error: _activeController.error,
                      onRetry: _activeController.refresh,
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
  List<NavigatorObserver>? _tabObservers;

  int? _logDayFilter;
  TutorialRouteTarget? _tutorialSubRoute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tutorial = TutorialScope.maybeOf(context);
    _tabObservers ??= tutorial == null
        ? null
        : List.generate(3, (_) => tutorial.createNavigatorObserver());
  }

  int get currentTabIndex => _tabController.index;

  void switchTab(int index) {
    if (_tabController.index != index) {
      setState(() => _tabController.index = index);
    }
  }

  void popTabToRoot(int index) {
    _navKeys[index].currentState?.popUntil((r) => r.isFirst);
  }

  void popAllSubRoutes() {
    for (final key in _navKeys) {
      key.currentState?.popUntil((r) => r.isFirst);
    }
    _tutorialSubRoute = null;
  }

  Future<void> navigateForTutorial(
    TutorialRouteTarget target,
    TutorialSandbox sandbox,
  ) async {
    final targetTab = switch (target) {
      TutorialRouteTarget.home ||
      TutorialRouteTarget.schedules ||
      TutorialRouteTarget.templates ||
      TutorialRouteTarget.modes ||
      TutorialRouteTarget.favorites => 0,
      TutorialRouteTarget.log || TutorialRouteTarget.detail => 1,
      TutorialRouteTarget.settings ||
      TutorialRouteTarget.rules ||
      TutorialRouteTarget.ruleEditor ||
      TutorialRouteTarget.numbers ||
      TutorialRouteTarget.whatsappDelivery ||
      TutorialRouteTarget.permissionsReview => 2,
    };

    if (_tutorialSubRoute == target && _tabController.index == targetTab) {
      return;
    }

    popAllSubRoutes();
    switchTab(targetTab);

    if (target == TutorialRouteTarget.home ||
        target == TutorialRouteTarget.log ||
        target == TutorialRouteTarget.settings) {
      _tutorialSubRoute = target;
      return;
    }

    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    final nav = _navKeys[targetTab].currentState;
    if (nav == null) return;

    final page = switch (target) {
      TutorialRouteTarget.detail => DetailPage(
        callId: sandbox.recentEntries.isNotEmpty
            ? sandbox.recentEntries.first.id
            : 1,
      ),
      TutorialRouteTarget.rules => const ConfigurationPage(),
      TutorialRouteTarget.ruleEditor => const RuleEditorPage(),
      TutorialRouteTarget.schedules => const SchedulesPage(),
      TutorialRouteTarget.numbers => const NumbersPage(),
      TutorialRouteTarget.templates => const TemplatesPage(),
      TutorialRouteTarget.modes => const ModesPage(),
      TutorialRouteTarget.favorites => const FavoritesPage(),
      TutorialRouteTarget.whatsappDelivery => const WhatsAppLinkPage(),
      TutorialRouteTarget.permissionsReview => SetupPage(
        reviewMode: true,
        onFinished: () async {},
      ),
      _ => null,
    };
    if (page == null) return;
    _tutorialSubRoute = target;
    unawaited(nav.push(CupertinoPageRoute<void>(builder: (_) => page)));
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion) {
      // Wait for CupertinoPageRoute's 500ms horizontal push slide to settle
      // before TutorialTargetRegistry resolves target coordinates.
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
  }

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

    if (segments.first == 'modes') {
      _tabController.index = 0;
      _navKeys[0].currentState?.push(
        CupertinoPageRoute<void>(builder: (_) => const ModesPage()),
      );
      return;
    }

    if (segments.first == 'guide') {
      _tabController.index = 0;
      _navKeys[0].currentState?.push(
        CupertinoPageRoute<void>(builder: (_) => const GuidePage()),
      );
      return;
    }

    if (segments.first == 'permissions') {
      _tabController.index = 2;
      _navKeys[2].currentState?.push(
        CupertinoPageRoute<void>(
          builder: (_) => SetupPage(reviewMode: true, onFinished: () async {}),
        ),
      );
      return;
    }

    if (segments.first == 'whatsapp') {
      _tabController.index = 2;
      _navKeys[2].currentState?.push(
        CupertinoPageRoute<void>(builder: (_) => const WhatsAppLinkPage()),
      );
      return;
    }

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
    final tutorial = TutorialScope.maybeOf(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (tutorial != null && await tutorial.handleBackPressed()) {
          return;
        }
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
              icon: TutorialTarget(
                id: TutorialTargetId.navTabHome,
                child: Icon(CupertinoIcons.house_fill),
              ),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: TutorialTarget(
                id: TutorialTargetId.navTabLog,
                child: Icon(CupertinoIcons.list_bullet),
              ),
              label: 'Log',
            ),
            BottomNavigationBarItem(
              icon: TutorialTarget(
                id: TutorialTargetId.navTabSettings,
                child: Icon(CupertinoIcons.gear_alt_fill),
              ),
              label: 'Settings',
            ),
          ],
        ),
        tabBuilder: (context, index) => CupertinoTabView(
          navigatorKey: _navKeys[index],
          navigatorObservers: _tabObservers != null
              ? [_tabObservers![index]]
              : const <NavigatorObserver>[],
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
