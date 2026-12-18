import 'tutorial_models.dart';

/// Complete capability-aware catalog of ReplyX interactive walkthroughs and feature modules.
class TutorialCatalog {
  const TutorialCatalog._();

  static const String essentialId = 'essential_walkthrough';

  static final TutorialModule essentialWalkthrough = TutorialModule(
    id: essentialId,
    title: 'Essential walkthrough',
    subtitle:
        'Replies, call simulation, callbacks, log review, and pause controls',
    category: TutorialCategory.gettingStarted,
    isEssential: true,
    steps: [
      TutorialStep(
        id: 'home_dashboard',
        title: 'Home dashboard',
        description:
            'Review automation readiness, active schedules, pending callbacks, and your default reply from one screen.',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homeOverviewSection,
        borderRadius: 16,
      ),
      TutorialStep(
        id: 'master_switch',
        title: 'Master automation switch',
        description:
            'Turn automated missed-call replies on or off anytime. The status indicator updates immediately.',
        interactionHint: 'Tap the Auto-reply switch to test toggling it.',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homeAutomationSwitch,
        actionKind: TutorialActionKind.toggleSwitch,
        autoAdvanceOnComplete: true,
      ),
      TutorialStep(
        id: 'default_reply',
        title: 'Default reply message',
        description:
            'Sent when no custom rule matches. Supports placeholders like {name} and shows live GSM-7 (160 chars) or Unicode (70 chars) SMS part counts.',
        interactionHint: 'Tap the message row to open the composer and save.',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homeDefaultReply,
        actionKind: TutorialActionKind.editDefaultReply,
        autoAdvanceOnComplete: true,
      ),
      TutorialStep(
        id: 'reply_timing',
        title: 'Reply timing',
        description:
            'Choose Immediate dispatch or wait 30s to 10m before sending so you can return urgent calls first.',
        interactionHint: 'Tap Wait before replying to pick a practice delay.',
        route: TutorialRouteTarget.settings,
        targetId: TutorialTargetId.settingsDelaySelector,
        actionKind: TutorialActionKind.pickOption,
      ),
      TutorialStep(
        id: 'communication_channels',
        title: 'Communication channels',
        description:
            'Native SMS and WhatsApp Server Bridge run without Android Accessibility. Optional on-screen automation uses Accessibility and may restrict Google Pay or banking apps.',
        route: TutorialRouteTarget.settings,
        targetId: TutorialTargetId.settingsCommunicationSection,
        borderRadius: 16,
      ),
      TutorialStep(
        id: 'simulated_missed_call',
        title: 'Missed call flow',
        description:
            'Practice how Alex (Demo) triggers rule matching and logs a simulated reply without calling carrier SMS or WhatsApp.',
        interactionHint: 'Tap Simulate missed call above.',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homeTodayActivity,
        actionKind: TutorialActionKind.simulateMissedCall,
        demoAction: TutorialDemoAction(
          id: 'simulate_missed_call',
          label: 'Simulate missed call',
          completedLabel: 'Alex (Demo) simulated — reply logged',
        ),
      ),
      TutorialStep(
        id: 'callback_cancellation',
        title: 'Callback cancellation',
        description:
            'If you return a call before a delayed reply is due, ReplyX cancels the pending message automatically.',
        interactionHint: 'Tap Simulate callback to cancel Jamie (Demo).',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homeCallbacksBanner,
        actionKind: TutorialActionKind.simulateCallback,
        demoAction: TutorialDemoAction(
          id: 'simulate_callback',
          label: 'Simulate callback',
          completedLabel: 'Jamie (Demo) reply cancelled',
        ),
      ),
      TutorialStep(
        id: 'call_history',
        title: 'Call history',
        description:
            'Inspect Sent (handed to network), Delivered (confirmed), Submitted (queued), Pending, Failed, and Cancelled entries.',
        route: TutorialRouteTarget.log,
        targetId: TutorialTargetId.logFilterBar,
        borderRadius: 16,
      ),
      TutorialStep(
        id: 'call_details',
        title: 'Open call details',
        description:
            'Tap any log row to inspect rule matching, message status, cancellation reasons, and callback tracking.',
        interactionHint: 'Tap the first call entry to open Call details.',
        route: TutorialRouteTarget.log,
        targetId: TutorialTargetId.logFirstEntry,
        actionKind: TutorialActionKind.openLogDetail,
        autoAdvanceOnComplete: true,
      ),
      TutorialStep(
        id: 'call_details_inspect',
        title: 'Call details & retry',
        description:
            'Check Outcome, delivery parts, or Retry failed demo messages and toggle Called back follow-ups here.',
        route: TutorialRouteTarget.detail,
        targetId: TutorialTargetId.detailOutcomeSection,
        secondaryTargetIds: [TutorialTargetId.detailMessageCard],
        borderRadius: 16,
      ),
      TutorialStep(
        id: 'settings_automation',
        title: 'Advanced automation',
        description:
            'Build ordered rules by caller type, known contacts, repeat attempts, or schedules. A full Rules walkthrough is available in Help & tutorials.',
        route: TutorialRouteTarget.settings,
        targetId: TutorialTargetId.settingsRulesEntry,
      ),
      TutorialStep(
        id: 'temporary_pause',
        title: 'Temporary pause',
        description:
            'Pause auto-replies for 1 hour, 3 hours, or until 8:00 AM. Missed calls continue logging and automation resumes automatically.',
        interactionHint: 'Tap Pause temporarily to pick a simulated duration.',
        route: TutorialRouteTarget.home,
        targetId: TutorialTargetId.homePauseControl,
        actionKind: TutorialActionKind.pickOption,
      ),
      TutorialStep(
        id: 'background_reliability',
        title: 'Background reliability',
        description:
            'Android battery optimization and manufacturer autostart rules can suspend call monitoring. Review readiness in Permissions & background access anytime.',
        route: TutorialRouteTarget.settings,
        targetId: TutorialTargetId.settingsPermissionsEntry,
      ),
    ],
  );

  static final List<TutorialModule> featureModules = [
    TutorialModule(
      id: 'module_rules',
      title: 'Automation rules & simulator',
      subtitle: 'Conditions, priorities, channels, and dry-run testing',
      category: TutorialCategory.automation,
      featureKey: 'rules',
      steps: [
        TutorialStep(
          id: 'rules_priority',
          title: 'Priority list',
          description:
              'Rules evaluate top-down and stop at the first match. Put specific contact or repeat rules above broad schedules.',
          route: TutorialRouteTarget.rules,
          targetId: TutorialTargetId.rulesListSection,
          borderRadius: 16,
        ),
        TutorialStep(
          id: 'rules_add',
          title: 'Create a rule',
          description:
              'Configure attempt conditions, active weekdays, channels (SMS, WhatsApp, or Both), delays, and custom text.',
          interactionHint:
              'Tap Add rule to explore the rule editor, or tap Next.',
          route: TutorialRouteTarget.rules,
          targetId: TutorialTargetId.rulesAddTile,
          actionKind: TutorialActionKind.editRuleAndSimulate,
        ),
        TutorialStep(
          id: 'rules_simulator',
          title: 'Rule Simulator',
          description:
              'Dry-run any caller number, call attempt, and time of day without sending real SMS or WhatsApp messages.',
          route: TutorialRouteTarget.rules,
          targetId: TutorialTargetId.rulesSimulatorTile,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_schedules_quiet',
      title: 'Schedules & quiet hours',
      subtitle: 'Time windows, overnight ranges, and quiet overrides',
      category: TutorialCategory.automation,
      featureKey: 'schedules',
      steps: [
        TutorialStep(
          id: 'sched_overview',
          title: 'Time schedules',
          description:
              'Set weekday windows (including overnight wrap-around) with independent channels and 6-second scheduled auto-cut.',
          route: TutorialRouteTarget.schedules,
          targetId: TutorialTargetId.schedulesAddTile,
        ),
        TutorialStep(
          id: 'sched_quiet',
          title: 'Quiet hours & overrides',
          description:
              'Keep regular replies silent overnight while allowing urgent rules marked with Quiet override to still respond.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsQuietHours,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_repeated_calls',
      title: 'Repeated-call automation',
      subtitle: 'Escalating replies, duplicate cooldowns, and counter resets',
      category: TutorialCategory.automation,
      featureKey: 'repeated_calls',
      steps: [
        TutorialStep(
          id: 'repeat_dedupe',
          title: 'Repeat cooldowns',
          description:
              'Prevent spam by ignoring repeat calls from the same caller within 5 to 60 minutes, while still logging missed calls.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsDedupeSelector,
        ),
        TutorialStep(
          id: 'repeat_rules',
          title: 'Nth & escalating rules',
          description:
              'Create separate rules in Advanced rules for #2, #3+, or Call #2-#4 attempts with optional Quiet override.',
          route: TutorialRouteTarget.rules,
          targetId: TutorialTargetId.rulesListSection,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_contact_filters',
      title: 'Contact & number filters',
      subtitle:
          'Allowlist, blocklist, known vs unknown callers, and sandbox search',
      category: TutorialCategory.privacyReliability,
      featureKey: 'numbers',
      steps: [
        TutorialStep(
          id: 'numbers_mode',
          title: 'Allowlist & blocklist',
          description:
              'Switch between Off, Block these (ignore blocked callers), and Only these (reply only to listed numbers).',
          route: TutorialRouteTarget.numbers,
          targetId: TutorialTargetId.numbersModeSegment,
        ),
        TutorialStep(
          id: 'numbers_list',
          title: 'Demo contacts & validation',
          description:
              'Phone numbers are canonicalized to E.164. Emergency and invalid short codes never receive automated replies.',
          route: TutorialRouteTarget.numbers,
          targetId: TutorialTargetId.numbersListSection,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_templates',
      title: 'Message templates & modes',
      subtitle: 'Placeholders, Unicode part counts, and 1-tap mode profiles',
      category: TutorialCategory.automation,
      featureKey: 'templates',
      steps: [
        TutorialStep(
          id: 'tpl_add',
          title: 'Reusable templates',
          description:
              'Save templates with {name}, {time}, {reason}, and {callback_time} placeholders and link any template to a Reply Mode.',
          route: TutorialRouteTarget.templates,
          targetId: TutorialTargetId.templatesAddTile,
        ),
        TutorialStep(
          id: 'tpl_default',
          title: 'Quick channel & text switch',
          description:
              'Templates integrate with Home so switching Modes updates your active auto-reply in one tap.',
          route: TutorialRouteTarget.home,
          targetId: TutorialTargetId.homeTemplatesAndModes,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_communication',
      title: 'Communication transports & SIMs',
      subtitle:
          'SMS, Server Bridge, Linked Devices, fallback, and banking safety',
      category: TutorialCategory.communication,
      featureKey: 'communication',
      steps: [
        TutorialStep(
          id: 'comm_settings',
          title: 'Independent transports',
          description:
              'Native SMS and Server Bridge operate without Accessibility so Google Pay and banking apps remain unaffected.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsCommunicationSection,
          borderRadius: 16,
        ),
        TutorialStep(
          id: 'comm_sim',
          title: 'Dual-SIM selection',
          description:
              'Reply from Match incoming SIM so replies leave from whichever SIM missed the call, or pin SIM 1 / SIM 2.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsSimSelector,
        ),
        TutorialStep(
          id: 'comm_wa_modes',
          title: 'WhatsApp delivery modes',
          description:
              'Server Bridge and Linked Devices send in the background when locked. On-Screen mode is optional and requires Accessibility.',
          route: TutorialRouteTarget.whatsappDelivery,
          targetId: TutorialTargetId.whatsappModeSegment,
        ),
        TutorialStep(
          id: 'comm_fallback',
          title: 'Opt-in SMS fallback',
          description:
              'Enable SMS fallback only for definitive pre-send failures. Uncertain network states never double-send.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsSmsFallback,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_callbacks',
      title: 'Callback management',
      subtitle: 'Call-back banner, automatic cancellation, and Log follow-ups',
      category: TutorialCategory.automation,
      featureKey: 'callbacks',
      steps: [
        TutorialStep(
          id: 'cb_banner',
          title: 'Pending follow-ups banner',
          description:
              'When callers have not been returned within 7 days, Home highlights the follow-up counter.',
          route: TutorialRouteTarget.home,
          targetId: TutorialTargetId.homeCallbacksBanner,
        ),
        TutorialStep(
          id: 'cb_detail_switch',
          title: 'Mark called back',
          description:
              'Returning a call cancels pending delayed replies automatically, or you can toggle Called back manually here.',
          route: TutorialRouteTarget.detail,
          targetId: TutorialTargetId.detailCallbackSwitch,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_safety_privacy',
      title: 'Safety limits & lock-screen privacy',
      subtitle:
          'Daily caps, expiration, emergency guards, and notification redaction',
      category: TutorialCategory.privacyReliability,
      featureKey: 'safety',
      steps: [
        TutorialStep(
          id: 'safety_section',
          title: 'Safeguards & Privacy',
          description:
              'Set per-caller and total daily SMS caps, enable no-service retry, choose history retention, and hide sensitive details on lock-screen notifications.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsSafeguards,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_background',
      title: 'Background reliability',
      subtitle: 'Battery exemption, exact alarms, and OEM autostart setup',
      category: TutorialCategory.privacyReliability,
      featureKey: 'background',
      steps: [
        TutorialStep(
          id: 'bg_entry',
          title: 'Permissions & background access',
          description:
              'Review Phone/SMS permissions, battery exemption, exact alarms, and device-specific OEM steps.',
          route: TutorialRouteTarget.permissionsReview,
          targetId: TutorialTargetId.permissionsBackgroundSection,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_backup_diagnostics',
      title: 'Encrypted backup & diagnostics',
      subtitle: 'AES-256-GCM configuration backup and PII-redacted diagnostics',
      category: TutorialCategory.privacyReliability,
      featureKey: 'backup',
      steps: [
        TutorialStep(
          id: 'backup_section',
          title: 'Backup & Diagnostics',
          description:
              'Export rules, templates, numbers, and settings encrypted with a passphrase (AES-256-GCM) or copy redacted health diagnostics without exposing call logs.',
          route: TutorialRouteTarget.settings,
          targetId: TutorialTargetId.settingsBackupDiagnostics,
          borderRadius: 16,
        ),
      ],
    ),
    TutorialModule(
      id: 'module_quick_controls',
      title: 'Quick controls & Android tiles',
      subtitle:
          'Temporary pause, Quick Settings tiles, notifications, and widget',
      category: TutorialCategory.gettingStarted,
      isInstructionalOnly: true,
      steps: [
        TutorialStep(
          id: 'qc_pause',
          title: 'In-app pause & tiles overview',
          description:
              'In addition to Pause temporarily, ReplyX provides Android Quick Settings tiles ("ReplyX" auto-reply toggle & "ReplyX Access." turn-off tile), notification Pause/Resume/Reply actions, and a Home screen widget.',
          route: TutorialRouteTarget.home,
          targetId: TutorialTargetId.homePauseControl,
        ),
      ],
    ),
  ];

  static TutorialModule? findById(String id) {
    if (id == essentialId) return essentialWalkthrough;
    for (final m in featureModules) {
      if (m.id == id) return m;
    }
    return null;
  }

  static TutorialModule? findByFeatureKey(String featureKey) {
    for (final m in featureModules) {
      if (m.featureKey == featureKey) return m;
    }
    return null;
  }
}
