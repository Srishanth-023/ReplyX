import '../../native.dart';

/// Deterministic lifecycle states for the ReplyX tutorial controller.
enum TutorialLifecycleState {
  idle,
  loadingProgress,
  welcome,
  preparingSandbox,
  navigatingToTarget,
  resolvingTarget,
  transitioning,
  awaitingInteraction,
  displayingInstruction,
  interactiveModalOpen,
  suspended,
  completing,
  completed,
  skipped,
  cancelled,
  failed,
}

enum TutorialDirection { forward, backward, jump }

enum TutorialCutoutShape { roundedRect, circle }

enum TutorialRouteTarget {
  home,
  log,
  detail,
  settings,
  rules,
  ruleEditor,
  schedules,
  numbers,
  templates,
  modes,
  favorites,
  whatsappDelivery,
  permissionsReview,
}

enum TutorialActionKind {
  readOnly,
  toggleSwitch,
  editDefaultReply,
  pickOption,
  simulateMissedCall,
  simulateCallback,
  openLogDetail,
  toggleCallbackDone,
  simulateRetry,
  editRuleAndSimulate,
  createSchedule,
  addNumberFilter,
  createTemplate,
  inspectCommunication,
  inspectBackupOrDiagnostics,
}

enum TutorialCategory {
  gettingStarted,
  automation,
  communication,
  privacyReliability,
}

/// Stable widget target identifiers registered only by tutorial-tagged widgets.
abstract final class TutorialTargetId {
  static const homeOverviewSection = 'home_overview_section';
  static const homeAutomationSwitch = 'home_automation_switch';
  static const homePauseControl = 'home_pause_control';
  static const homeTodayActivity = 'home_today_activity';
  static const homeDefaultChannel = 'home_default_channel';
  static const homeDefaultReply = 'home_default_reply';
  static const homeSchedulesSummary = 'home_schedules_summary';
  static const homeTemplatesAndModes = 'home_templates_and_modes';
  static const homeQuickAccess = 'home_quick_access';
  static const homeCallbacksBanner = 'home_callbacks_banner';

  static const navTabHome = 'nav_tab_home';
  static const navTabLog = 'nav_tab_log';
  static const navTabSettings = 'nav_tab_settings';

  static const logFilterBar = 'log_filter_bar';
  static const logFirstEntry = 'log_first_entry';

  static const detailOutcomeSection = 'detail_outcome_section';
  static const detailCallbackSwitch = 'detail_callback_switch';
  static const detailMessageCard = 'detail_message_card';

  static const settingsRulesEntry = 'settings_rules_entry';
  static const settingsDelaySelector = 'settings_delay_selector';
  static const settingsDedupeSelector = 'settings_dedupe_selector';
  static const settingsDefaultSms = 'settings_default_sms';
  static const settingsCommunicationSection = 'settings_communication_section';
  static const settingsSimSelector = 'settings_sim_selector';
  static const settingsWhatsAppDelivery = 'settings_whatsapp_delivery';
  static const settingsSmsFallback = 'settings_sms_fallback';
  static const settingsAccessibilityStatus = 'settings_accessibility_status';
  static const settingsQuietHours = 'settings_quiet_hours';
  static const settingsNumberList = 'settings_number_list';
  static const settingsSafeguards = 'settings_safeguards';
  static const settingsBackupDiagnostics = 'settings_backup_diagnostics';
  static const settingsPermissionsEntry = 'settings_permissions_entry';
  static const settingsHelpTutorials = 'settings_help_tutorials';

  static const rulesListSection = 'rules_list_section';
  static const rulesAddTile = 'rules_add_tile';
  static const rulesSimulatorTile = 'rules_simulator_tile';

  static const ruleEditorCondition = 'rule_editor_condition';
  static const ruleEditorChannel = 'rule_editor_channel';
  static const ruleEditorMessage = 'rule_editor_message';

  static const schedulesAddTile = 'schedules_add_tile';
  static const numbersModeSegment = 'numbers_mode_segment';
  static const numbersListSection = 'numbers_list_section';
  static const templatesAddTile = 'templates_add_tile';
  static const whatsappModeSegment = 'whatsapp_mode_segment';
  static const permissionsBackgroundSection = 'permissions_background_section';
}

/// Action bar attached above/with the tutorial card for safe deterministic sandbox demos.
class TutorialDemoAction {
  const TutorialDemoAction({
    required this.id,
    required this.label,
    this.completedLabel,
  });

  final String id;
  final String label;
  final String? completedLabel;
}

class TutorialStep {
  const TutorialStep({
    required this.id,
    required this.title,
    required this.description,
    required this.route,
    required this.targetId,
    this.secondaryTargetIds = const [],
    this.interactionHint,
    this.actionKind = TutorialActionKind.readOnly,
    this.autoAdvanceOnComplete = false,
    this.allowNextBeforeInteraction = true,
    this.suspendDuringModal = true,
    this.targetPadding = 2.0,
    this.borderRadius = 12.0,
    this.shape = TutorialCutoutShape.roundedRect,
    this.demoAction,
    this.capabilityCheck,
    this.fallbackDescription,
  });

  final String id;
  final String title;
  final String description;
  final TutorialRouteTarget route;
  final String targetId;
  final List<String> secondaryTargetIds;
  final String? interactionHint;
  final TutorialActionKind actionKind;
  final bool autoAdvanceOnComplete;
  final bool allowNextBeforeInteraction;
  final bool suspendDuringModal;
  final double targetPadding;
  final double borderRadius;
  final TutorialCutoutShape shape;
  final TutorialDemoAction? demoAction;
  final bool Function(AppStatus status)? capabilityCheck;
  final String? fallbackDescription;

  bool isSupported(AppStatus? status) =>
      capabilityCheck == null || status == null || capabilityCheck!(status);
}

class TutorialModule {
  const TutorialModule({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.steps,
    this.featureKey,
    this.isEssential = false,
    this.capabilityCheck,
    this.isInstructionalOnly = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final TutorialCategory category;
  final List<TutorialStep> steps;
  final String? featureKey;
  final bool isEssential;
  final bool Function(AppStatus status)? capabilityCheck;
  final bool isInstructionalOnly;

  List<TutorialStep> activeSteps(AppStatus? status) =>
      steps.where((s) => s.isSupported(status)).toList();
}

/// Persistent versioned progress stored separately in `replyx_tutorial_prefs`.
class TutorialProgress {
  const TutorialProgress({
    this.version = currentVersion,
    this.catalogVersion = currentCatalogVersion,
    this.initialized = true,
    this.storageAvailable = true,
    this.completed = false,
    this.skipped = false,
    this.contextualTipsEnabled = true,
    this.activeTutorialId,
    this.activeStepId,
    this.seenFeatures = const [],
    this.completedModules = const [],
  });

  static const int currentVersion = 1;
  static const int currentCatalogVersion = 1;

  final int version;
  final int catalogVersion;
  final bool initialized;
  final bool storageAvailable;
  final bool completed;
  final bool skipped;
  final bool contextualTipsEnabled;
  final String? activeTutorialId;
  final String? activeStepId;
  final List<String> seenFeatures;
  final List<String> completedModules;

  bool get isFirstRun =>
      storageAvailable &&
      !initialized &&
      !completed &&
      !skipped &&
      activeTutorialId == null;

  bool get hasInterruptedSession =>
      activeTutorialId != null && activeStepId != null;

  TutorialProgress copyWith({
    int? version,
    int? catalogVersion,
    bool? initialized,
    bool? storageAvailable,
    bool? completed,
    bool? skipped,
    bool? contextualTipsEnabled,
    Object? activeTutorialId = _unset,
    Object? activeStepId = _unset,
    List<String>? seenFeatures,
    List<String>? completedModules,
  }) => TutorialProgress(
    version: version ?? this.version,
    catalogVersion: catalogVersion ?? this.catalogVersion,
    initialized: initialized ?? this.initialized,
    storageAvailable: storageAvailable ?? this.storageAvailable,
    completed: completed ?? this.completed,
    skipped: skipped ?? this.skipped,
    contextualTipsEnabled: contextualTipsEnabled ?? this.contextualTipsEnabled,
    activeTutorialId: activeTutorialId == _unset
        ? this.activeTutorialId
        : activeTutorialId as String?,
    activeStepId: activeStepId == _unset
        ? this.activeStepId
        : activeStepId as String?,
    seenFeatures: seenFeatures ?? this.seenFeatures,
    completedModules: completedModules ?? this.completedModules,
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    'catalogVersion': catalogVersion,
    'initialized': initialized,
    'completed': completed,
    'skipped': skipped,
    'contextualTipsEnabled': contextualTipsEnabled,
    'activeTutorialId': activeTutorialId,
    'activeStepId': activeStepId,
    'seenFeatures': seenFeatures,
    'completedModules': completedModules,
  };

  factory TutorialProgress.fromJson(
    Map<String, dynamic>? json, {
    bool storageAvailable = true,
  }) {
    if (json == null || json.isEmpty) {
      return TutorialProgress(
        initialized: false,
        storageAvailable: storageAvailable,
      );
    }
    try {
      final rawVersion = (json['version'] as num?)?.toInt() ?? currentVersion;
      final rawCatalog =
          (json['catalogVersion'] as num?)?.toInt() ?? currentCatalogVersion;
      final initialized = json['initialized'] as bool? ?? true;
      final seen = ((json['seenFeatures'] as List?) ?? const [])
          .map((e) => '$e')
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      final modules = ((json['completedModules'] as List?) ?? const [])
          .map((e) => '$e')
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();

      return TutorialProgress(
        version: rawVersion < 1 ? currentVersion : rawVersion,
        catalogVersion: rawCatalog < 1 ? currentCatalogVersion : rawCatalog,
        initialized: initialized,
        storageAvailable: storageAvailable,
        completed: json['completed'] as bool? ?? false,
        skipped: json['skipped'] as bool? ?? false,
        contextualTipsEnabled: json['contextualTipsEnabled'] as bool? ?? true,
        activeTutorialId:
            (json['activeTutorialId'] as String?)?.trim().isEmpty == true
            ? null
            : json['activeTutorialId'] as String?,
        activeStepId: (json['activeStepId'] as String?)?.trim().isEmpty == true
            ? null
            : json['activeStepId'] as String?,
        seenFeatures: seen,
        completedModules: modules,
      );
    } catch (_) {
      return TutorialProgress(
        initialized: false,
        storageAvailable: storageAvailable,
      );
    }
  }
}

const Object _unset = Object();
