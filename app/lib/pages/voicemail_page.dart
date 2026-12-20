import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets.dart';
import 'favorites_page.dart';
import 'guide_page.dart';
import 'modes_page.dart';
import 'schedules_page.dart';

String _formatMs(int ms) {
  final totalSec = (ms / 1000).floor().clamp(0, 3599);
  final m = totalSec ~/ 60;
  final s = totalSec % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Reusable inline control for attaching, recording, playing, or removing a custom
/// voicemail voice recording, plus previewing text-to-speech.
class VoiceGreetingRecorderControl extends StatefulWidget {
  const VoiceGreetingRecorderControl({
    super.key,
    required this.prefix,
    required this.filePath,
    required this.ttsPreviewText,
    required this.onFileChanged,
    this.withBeepOnPreview = false,
  });

  final String prefix;
  final String? filePath;
  final String Function() ttsPreviewText;
  final void Function(String? newPath) onFileChanged;
  final bool withBeepOnPreview;

  @override
  State<VoiceGreetingRecorderControl> createState() =>
      _VoiceGreetingRecorderControlState();
}

class _VoiceGreetingRecorderControlState
    extends State<VoiceGreetingRecorderControl> {
  Timer? _pollTimer;
  bool _recording = false;
  int _elapsedMs = 0;
  bool _playing = false;
  String? _playingMode;
  bool _busy = false;

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_recording) {
      Native.stopGreetingRecording(save: false).catchError(
        (_) => const RecordingStatus(recording: false),
      );
    }
    if (_playing) {
      Native.stopVoicemailPlayback().catchError(
        (_) => const PlaybackStatus(playing: false),
      );
    }
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
      if (!mounted) return;
      if (_recording) {
        try {
          final st = await Native.greetingRecordingStatus();
          if (!mounted) return;
          setState(() {
            _recording = st.recording;
            _elapsedMs = st.elapsedMs;
          });
          if (!st.recording) _pollTimer?.cancel();
        } catch (_) {}
      } else if (_playing) {
        try {
          final st = await Native.voicemailPlaybackStatus();
          if (!mounted) return;
          if (!st.playing) {
            setState(() {
              _playing = false;
              _playingMode = null;
            });
            _pollTimer?.cancel();
          }
        } catch (_) {}
      } else {
        _pollTimer?.cancel();
      }
    });
  }

  Future<void> _startRecording() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Native.startGreetingRecording(prefix: widget.prefix);
      if (!mounted) return;
      setState(() {
        _recording = true;
        _playing = false;
        _playingMode = null;
        _elapsedMs = 0;
      });
      _startPolling();
    } catch (e) {
      if (mounted) await showError(context, e, title: 'Cannot record');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopRecording({required bool save}) async {
    if (_busy) return;
    setState(() => _busy = true);
    _pollTimer?.cancel();
    try {
      final st = await Native.stopGreetingRecording(save: save);
      if (!mounted) return;
      setState(() {
        _recording = false;
        _elapsedMs = 0;
      });
      if (save && st.filePath != null && st.filePath!.isNotEmpty) {
        widget.onFileChanged(st.filePath);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _recording = false;
          _elapsedMs = 0;
        });
        await showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePlayFile() async {
    final path = widget.filePath;
    if (path == null || path.isEmpty || _busy) return;
    if (_playing && _playingMode == 'audio') {
      await _stopPlayback();
      return;
    }
    setState(() => _busy = true);
    try {
      await Native.playVoicemailAudio(path);
      if (!mounted) return;
      setState(() {
        _playing = true;
        _playingMode = 'audio';
      });
      _startPolling();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePreviewTts() async {
    if (_busy) return;
    if (_playing && _playingMode == 'tts') {
      await _stopPlayback();
      return;
    }
    final text = widget.ttsPreviewText().trim();
    if (text.isEmpty) {
      await showError(
        context,
        'Enter message text first to preview its spoken voice.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await Native.previewVoicemailTts(
        text,
        withBeep: widget.withBeepOnPreview,
      );
      if (!mounted) return;
      setState(() {
        _playing = true;
        _playingMode = 'tts';
      });
      _startPolling();
    } catch (e) {
      if (mounted) await showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopPlayback() async {
    _pollTimer?.cancel();
    try {
      await Native.stopVoicemailPlayback();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _playing = false;
        _playingMode = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hasFile = widget.filePath != null && widget.filePath!.isNotEmpty;

    if (_recording) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.danger.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: colors.danger.withValues(alpha: 0.4),
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.mic_fill, color: colors.danger, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Recording… ${_formatMs(_elapsedMs)}',
                style: AppText.subhead.copyWith(
                  color: colors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              onPressed: _busy ? null : () => _stopRecording(save: false),
              child: Text(
                'Cancel',
                style: AppText.caption.copyWith(color: colors.secondaryLabel),
              ),
            ),
            const SizedBox(width: 4),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
              color: colors.danger,
              borderRadius: BorderRadius.circular(AppRadius.chip),
              onPressed: _busy ? null : () => _stopRecording(save: true),
              child: Text(
                'Save',
                style: AppText.caption.copyWith(
                  color: CupertinoColors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 34),
          color: colors.fill,
          borderRadius: BorderRadius.circular(AppRadius.chip),
          onPressed: _busy ? null : _togglePreviewTts,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _playing && _playingMode == 'tts'
                    ? CupertinoIcons.stop_fill
                    : CupertinoIcons.speaker_2_fill,
                size: 14,
                color: colors.tint,
              ),
              const SizedBox(width: 6),
              Text(
                _playing && _playingMode == 'tts'
                    ? 'Stop voice'
                    : 'Preview text voice',
                style: AppText.caption.copyWith(
                  color: colors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 34),
          color: hasFile ? colors.fill : colors.tint.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppRadius.chip),
          onPressed: _busy ? null : _startRecording,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.mic_fill,
                size: 14,
                color: colors.tint,
              ),
              const SizedBox(width: 6),
              Text(
                hasFile ? 'Re-record voice' : 'Record my voice',
                style: AppText.caption.copyWith(
                  color: colors.tint,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (hasFile) ...[
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            minimumSize: const Size(0, 34),
            color: colors.tint,
            borderRadius: BorderRadius.circular(AppRadius.chip),
            onPressed: _busy ? null : _togglePlayFile,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _playing && _playingMode == 'audio'
                      ? CupertinoIcons.stop_fill
                      : CupertinoIcons.play_fill,
                  size: 14,
                  color: colors.onTint,
                ),
                const SizedBox(width: 6),
                Text(
                  _playing && _playingMode == 'audio'
                      ? 'Stop'
                      : 'Play recording',
                  style: AppText.caption.copyWith(
                    color: colors.onTint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(0, 34),
            color: colors.danger.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppRadius.chip),
            onPressed: _busy
                ? null
                : () async {
                    if (_playing) await _stopPlayback();
                    widget.onFileChanged(null);
                  },
            child: Text(
              'Remove voice',
              style: AppText.caption.copyWith(
                color: colors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Full Voicemail screen: Inbox playback + Auto-answer settings + Text-to-Voice &
/// custom voice recording greetings.
class VoicemailPage extends StatefulWidget {
  const VoicemailPage({super.key});

  @override
  State<VoicemailPage> createState() => _VoicemailPageState();
}

class _VoicemailPageState extends State<VoicemailPage> {
  List<VoicemailItem> _voicemails = const [];
  VoicemailStorageStats? _storage;
  bool _cleaning = false;
  bool _showMore = false;
  bool _loading = true;
  bool _micGranted = true;
  bool _answerGranted = true;

  Timer? _playTimer;
  int? _playingVmId;
  int _playPosMs = 0;
  int _playDurMs = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    if (_playingVmId != null) {
      Native.stopVoicemailPlayback().catchError(
        (_) => const PlaybackStatus(playing: false),
      );
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        Native.voicemails(),
        Native.setupStatus(),
        Native.voicemailStorageStats(),
      ]);
      final payload = results[0] as VoicemailsPayload;
      final setup = results[1] as SetupStatus;
      final storage = results[2] as VoicemailStorageStats;
      final micOk = setup.permissions
          .where((p) => p.permission == 'android.permission.RECORD_AUDIO')
          .every((p) => p.granted);
      final answerOk = setup.permissions
          .where(
            (p) => p.permission == 'android.permission.ANSWER_PHONE_CALLS',
          )
          .every((p) => p.granted);
      if (!mounted) return;
      setState(() {
        _voicemails = payload.voicemails;
        _storage = storage;
        _micGranted = micOk;
        _answerGranted = answerOk;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showError(context, e);
    }
  }

  Future<void> _togglePlayVoicemail(VoicemailItem vm) async {
    if (_playingVmId == vm.id) {
      _playTimer?.cancel();
      await Native.stopVoicemailPlayback();
      if (mounted) {
        setState(() {
          _playingVmId = null;
          _playPosMs = 0;
          _playDurMs = 0;
        });
      }
      return;
    }
    try {
      final st = await Native.playVoicemailAudio(
        vm.filePath,
        voicemailId: vm.id,
      );
      if (!mounted) return;
      setState(() {
        _playingVmId = vm.id;
        _playPosMs = 0;
        _playDurMs = st.durationMs > 0 ? st.durationMs : vm.durationMs;
      });
      // Start the progress timer first; the unread badge refresh must not delay or break it.
      final app = AppScope.of(context);
      unawaited(
        _load().then((_) => app.refresh()).catchError((Object _) {}),
      );
      _playTimer?.cancel();
      _playTimer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
        if (!mounted) return;
        try {
          final cur = await Native.voicemailPlaybackStatus();
          if (!mounted) return;
          if (!cur.playing) {
            _playTimer?.cancel();
            setState(() {
              _playingVmId = null;
              _playPosMs = 0;
              _playDurMs = 0;
            });
          } else {
            setState(() {
              _playPosMs = cur.positionMs;
              if (cur.durationMs > 0) _playDurMs = cur.durationMs;
            });
          }
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _toggleRead(VoicemailItem vm) async {
    try {
      final payload = await Native.markVoicemailRead(vm.id, isRead: !vm.isRead);
      if (!mounted) return;
      setState(() => _voicemails = payload.voicemails);
      await AppScope.of(context).refresh();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _deleteVoicemail(VoicemailItem vm) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Delete this voicemail?',
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('The recording from ${vm.display} will be permanently removed.'),
      ),
      actionsBuilder: (dialogContext) => [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    );
    if (confirmed != true) return;
    if (_playingVmId == vm.id) {
      _playTimer?.cancel();
      await Native.stopVoicemailPlayback();
      _playingVmId = null;
    }
    try {
      final payload = await Native.deleteVoicemail(vm.id);
      if (!mounted) return;
      setState(() => _voicemails = payload.voicemails);
      await AppScope.of(context).refresh();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: 'Delete all voicemails?',
      content: const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text(
          'All saved voicemail recordings stored on this phone will be permanently removed.',
        ),
      ),
      actionsBuilder: (dialogContext) => [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete all'),
        ),
      ],
    );
    if (confirmed != true) return;
    _playTimer?.cancel();
    await Native.stopVoicemailPlayback();
    try {
      final payload = await Native.clearVoicemails();
      if (!mounted) return;
      setState(() {
        _playingVmId = null;
        _voicemails = payload.voicemails;
      });
      await AppScope.of(context).refresh();
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  Future<void> _editGreetingText(AppController app, String current) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => _VoicemailGreetingTextSheet(
        app: app,
        initialText: current,
      ),
    );
  }

  Future<void> _pickAndSave<T>({
    required String title,
    required List<T> options,
    required List<String> labels,
    required T current,
    required Future<void> Function(T) onPicked,
  }) async {
    final picked = await showOptionPicker<T>(
      context: context,
      title: title,
      options: options,
      labels: labels,
      current: current,
    );
    if (picked == null) return;
    try {
      await onPicked(picked);
    } catch (e) {
      if (mounted) await showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final status = app.status;
    final colors = AppColors.of(context);

    if (status == null) {
      return const CupertinoPageScaffold(
        child: Center(child: CupertinoActivityIndicator()),
      );
    }

    final needsPermission = !_micGranted || !_answerGranted;
    final isRecordingMode = status.voicemailGreetingMode == 'recording';

    return CupertinoPageScaffold(
      backgroundColor: colors.background,
      child: GlassPageBackdrop(
        child: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('Voicemail'),
              backgroundColor: colors.background.withValues(alpha: 0.78),
              border: Border(
                bottom: BorderSide(color: colors.glassSeparator, width: 0.6),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(32, 32),
                    onPressed: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => const GuidePage(),
                      ),
                    ),
                    child: Icon(
                      CupertinoIcons.question_circle,
                      color: colors.tint,
                    ),
                  ),
                  if (_voicemails.isNotEmpty)
                    CupertinoButton(
                      padding: const EdgeInsets.only(left: 8),
                      onPressed: _clearAll,
                      child: Text(
                        'Clear',
                        style: AppText.subhead.copyWith(color: colors.danger),
                      ),
                    ),
                ],
              ),
            ),
            CupertinoSliverRefreshControl(
              onRefresh: () async {
                await Future.wait([_load(), app.refresh()]);
              },
            ),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (needsPermission)
                    InsetSection(
                      header: 'Permissions needed',
                      margin: const EdgeInsetsDirectional.fromSTEB(
                        AppSpace.page,
                        AppSpace.sm,
                        AppSpace.page,
                        0,
                      ),
                      children: [
                        InsetTile(
                          title: 'Grant microphone & call access',
                          subtitle:
                              'Needed to auto-answer calls, record your greeting, and save caller replies.',
                          leading: GlyphBadge(
                            icon: CupertinoIcons.mic_slash_fill,
                            color: colors.warning,
                          ),
                          showChevron: true,
                          onTap: () async {
                            await Native.requestPermissions();
                            await Future<void>.delayed(
                              const Duration(milliseconds: 500),
                            );
                            await _load();
                          },
                        ),
                      ],
                    ),
                  _summarySection(status, colors),
                  _inboxSection(colors),
                  _settingsSection(app, status, colors),
                  _greetingSection(app, status, colors, isRecordingMode),
                  InsetSection(
                    children: [
                      InsetTile(
                        title: _showMore ? 'Hide more options' : 'More options',
                        subtitle: 'Per-person and per-mode greetings, storage',
                        leading: const GlyphBadge(
                          icon: CupertinoIcons.slider_horizontal_3,
                        ),
                        showChevron: true,
                        onTap: () => setState(() => _showMore = !_showMore),
                      ),
                    ],
                  ),
                  if (_showMore) ...[
                    _voicemailRulesSection(app, status, colors),
                    _storageSection(app, status, colors),
                  ],
                  SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// At-a-glance state so the user can tell whether voicemail will actually pick up.
  Widget _summarySection(AppStatus status, AppColors colors) {
    final on = status.voicemailSettingEnabled;
    final unread = _voicemails.where((v) => !v.isRead).length;
    final ready = on && _micGranted && _answerGranted;
    return InsetSection(
      header: 'Status',
      children: [
        InsetTile(
          title: !on
              ? 'Voicemail is off'
              : ready
              ? 'Voicemail is ready'
              : 'Voicemail needs permissions',
          subtitle: !on
              ? 'Turn it on under Auto-answer voicemail below.'
              : ready
              ? 'Answers after ${status.voicemailAnswerDelaySeconds}s of ringing · '
                    '$unread unread · ${_voicemails.length} saved'
              : 'Allow microphone and answering calls so calls can be picked up.',
          leading: GlyphBadge(
            icon: ready
                ? CupertinoIcons.checkmark_seal_fill
                : CupertinoIcons.exclamationmark_triangle_fill,
            color: ready ? colors.tint : colors.warning,
          ),
        ),
      ],
    );
  }

  Widget _playbackBar(AppColors colors, VoicemailItem vm) {
    final dur = _playDurMs > 0 ? _playDurMs : vm.durationMs;
    final frac = dur > 0 ? (_playPosMs / dur).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Container(
          height: 4,
          color: colors.fill,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: frac,
            child: Container(color: colors.tint),
          ),
        ),
      ),
    );
  }

  Widget _settingsSection(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final audienceLabel = switch (status.voicemailAudience) {
      'favorites' => 'Favorites only',
      'mode_only' => 'Active mode only',
      _ => 'Everyone',
    };

    return InsetSection(
      header: 'Auto-answer voicemail',
      footer:
          'When a call rings to the configured delay, ReplyX answers it, speaks your greeting, and saves the caller\'s reply on your phone. '
          'Note: On stock (non-rooted) Android, ReplyX uses speakerphone audio coupling because the OS restricts direct cellular audio injection.',
      children: [
        InsetTile(
          title: 'Voicemail',
          subtitle: status.voicemailSettingEnabled
              ? 'Answers after ${status.voicemailAnswerDelaySeconds}s · ${status.voicemailMaxDurationSeconds}s max'
              : 'Off',
          leading: GlyphBadge(
            icon: CupertinoIcons.recordingtape,
            color: status.voicemailSettingEnabled ? colors.tint : null,
          ),
          trailing: BrandSwitch(
            value: status.voicemailSettingEnabled,
            onChanged: (v) => app.set('voicemail_enabled', v ? '1' : '0'),
          ),
        ),
        InsetTile(
          title: 'Answer after',
          subtitle: 'Seconds of ringing before voicemail starts',
          leading: const GlyphBadge(icon: CupertinoIcons.clock),
          value: '${status.voicemailAnswerDelaySeconds}s',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Answer after',
            options: const [10, 15, 20, 25, 30],
            labels: const [
              '10 seconds',
              '15 seconds',
              '20 seconds',
              '25 seconds',
              '30 seconds',
            ],
            current: status.voicemailAnswerDelaySeconds,
            onPicked: (v) => app.set('voicemail_answer_delay_seconds', '$v'),
          ),
        ),
        InsetTile(
          title: 'Max reply length',
          leading: const GlyphBadge(icon: CupertinoIcons.timer),
          value: '${status.voicemailMaxDurationSeconds}s',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Max reply length',
            options: const [30, 60, 120],
            labels: const ['30 seconds', '1 minute', '2 minutes'],
            current: status.voicemailMaxDurationSeconds,
            onPicked: (v) => app.set('voicemail_max_duration_seconds', '$v'),
          ),
        ),
        InsetTile(
          title: 'Who gets voicemail',
          leading: const GlyphBadge(icon: CupertinoIcons.person_2_fill),
          value: audienceLabel,
          showChevron: true,
          onTap: () => _pickAndSave<String>(
            title: 'Who gets voicemail',
            options: const ['all', 'favorites', 'mode_only'],
            labels: const [
              'Everyone',
              'Favorites only',
              'Only when a Mode is active',
            ],
            current: status.voicemailAudience,
            onPicked: (v) => app.set('voicemail_audience', v),
          ),
        ),
        InsetTile(
          title: 'Beep before recording',
          leading: const GlyphBadge(icon: CupertinoIcons.waveform),
          trailing: BrandSwitch(
            value: status.voicemailBeepEnabled,
            onChanged: (v) => app.set('voicemail_beep_enabled', v ? '1' : '0'),
          ),
        ),
      ],
    );
  }

  Widget _voicemailRulesSection(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final timeRules = app.rules.where((r) => r.isTimeRule).toList();
    final vmSchedules = timeRules.where((r) => r.hasCustomVoicemail).length;

    return InsetSection(
      header: 'Custom, schedule & favorite voicemail',
      footer:
          'Priority order: Favorite person → Active Mode → Schedule / Rule → Default greeting.',
      children: [
        InsetTile(
          title: 'Favorite callers\' voicemail',
          subtitle: 'Set custom spoken text or voice recording per person & mode',
          leading: GlyphBadge(
            icon: CupertinoIcons.heart_fill,
            color: status.favoritesCount > 0 ? colors.tint : null,
          ),
          value: '${status.favoritesCount}',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const FavoritesPage()),
          ),
        ),
        InsetTile(
          title: 'Voicemail by Mode',
          subtitle: status.activeModeName != null
              ? 'Active mode: ${status.activeModeName} · Tap to customize'
              : 'Set custom voice or turn voicemail off per mode',
          leading: GlyphBadge(
            icon: CupertinoIcons.sparkles,
            color: status.activeModeId > 0 ? colors.tint : null,
          ),
          value: status.activeModeName ?? 'Normal',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const ModesPage()),
          ),
        ),
        InsetTile(
          title: 'Voicemail schedules',
          subtitle: vmSchedules > 0
              ? '$vmSchedules of ${timeRules.length} schedules customized for voicemail'
              : 'Set time-based voicemail greetings or turn off by schedule',
          leading: GlyphBadge(
            icon: CupertinoIcons.clock_fill,
            color: vmSchedules > 0 ? colors.tint : null,
          ),
          value: timeRules.isEmpty ? 'None' : '${timeRules.length}',
          showChevron: true,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute<void>(builder: (_) => const SchedulesPage()),
          ),
        ),
      ],
    );
  }

  Widget _storageSection(
    AppController app,
    AppStatus status,
    AppColors colors,
  ) {
    final st = _storage;
    final usedLabel = st == null
        ? '—'
        : st.totalBytes < 1024 * 1024
        ? '${(st.totalBytes / 1024).round()} KB'
        : '${(st.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';

    return InsetSection(
      header: 'Storage & battery optimization',
      footer:
          'Voice-optimized 32 kbps AAC mono uses ~240 KB per minute. Auto-delete clears old audio files automatically to save space.',
      children: [
        InsetTile(
          title: 'Keep voicemails',
          leading: const GlyphBadge(icon: CupertinoIcons.tray_full),
          value: status.voicemailRetentionDays == 0
              ? 'Forever'
              : '${status.voicemailRetentionDays} days',
          showChevron: true,
          onTap: () => _pickAndSave<int>(
            title: 'Keep voicemails',
            options: const [0, 7, 30, 90],
            labels: const ['Forever', '7 days', '30 days', '90 days'],
            current: status.voicemailRetentionDays,
            onPicked: (v) async {
              await app.set('voicemail_retention_days', '$v');
              await _load();
            },
          ),
        ),
        InsetTile(
          title: 'Clean unused files',
          subtitle: st == null
              ? 'Calculating storage…'
              : '$usedLabel used · ${st.voicemailCount} replies · ${st.greetingCount} greetings'
                    '${st.orphanCount > 0 ? ' · ${st.orphanCount} unused' : ''}',
          leading: const GlyphBadge(icon: CupertinoIcons.sparkles),
          trailing: _cleaning
              ? const CupertinoActivityIndicator(radius: 8)
              : null,
          showChevron: !_cleaning,
          onTap: _cleaning ? null : _cleanupStorage,
        ),
      ],
    );
  }

  Future<void> _cleanupStorage() async {
    setState(() => _cleaning = true);
    try {
      final res = await Native.cleanupVoicemailStorage();
      if (!mounted) return;
      setState(() {
        _storage = res;
        _cleaning = false;
      });
      await _load();
      if (!mounted) return;
      await AppScope.of(context).refresh();
    } catch (e) {
      if (mounted) {
        setState(() => _cleaning = false);
        await showError(context, e);
      }
    }
  }

  Widget _greetingSection(
    AppController app,
    AppStatus status,
    AppColors colors,
    bool isRecordingMode,
  ) {
    final speedLabel = switch (status.voicemailTtsRate) {
      '0.85' => 'Slow (0.85×)',
      '1.15' => 'Fast (1.15×)',
      _ => 'Normal (1.0×)',
    };
    final hasGreetingFile = status.voicemailGreetingFile.isNotEmpty;

    return InsetSection(
      header: 'Default greeting voice',
      footer:
          'Favorites and active Modes automatically override this default with their own custom message or voice recording.',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            12,
            AppSpace.page,
            12,
          ),
          child: BrandSegmentedControl<String>(
            groupValue: isRecordingMode ? 'recording' : 'tts',
            onValueChanged: (v) {
              if (v != null && v != status.voicemailGreetingMode) {
                app.set('voicemail_greeting_mode', v);
              }
            },
            labels: const {
              'tts': 'Text to voice',
              'recording': 'My recording',
            },
          ),
        ),
        if (!isRecordingMode) ...[
          InsetTile(
            title: status.voicemailGreetingText,
            maxTitleLines: 4,
            subtitle: 'Tap to edit · Supports {name}, {reason}, {callback_time}',
            leading: const GlyphBadge(icon: CupertinoIcons.text_bubble_fill),
            showChevron: true,
            onTap: () => _editGreetingText(app, status.voicemailGreetingText),
          ),
          InsetTile(
            title: 'Voice speed',
            leading: const GlyphBadge(icon: CupertinoIcons.speedometer),
            value: speedLabel,
            showChevron: true,
            onTap: () => _pickAndSave<String>(
              title: 'Voice speed',
              options: const ['0.85', '1.0', '1.15'],
              labels: const ['Slow (0.85×)', 'Normal (1.0×)', 'Fast (1.15×)'],
              current: status.voicemailTtsRate,
              onPicked: (v) => app.set('voicemail_tts_rate', v),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.page,
            12,
            AppSpace.page,
            14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isRecordingMode) ...[
                Text(
                  hasGreetingFile
                      ? 'Custom voice recording saved on this phone.'
                      : 'No voice recording saved yet. Tap "Record my voice" below.',
                  style: AppText.footnote.copyWith(
                    color: hasGreetingFile
                        ? colors.secondaryLabel
                        : colors.warning,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              VoiceGreetingRecorderControl(
                prefix: 'default',
                filePath: hasGreetingFile ? status.voicemailGreetingFile : null,
                ttsPreviewText: () => status.voicemailGreetingText,
                withBeepOnPreview: status.voicemailBeepEnabled,
                onFileChanged: (newPath) async {
                  try {
                    final updated = await Native.setVoicemailGreetingFile(
                      newPath,
                    );
                    if (mounted) app.adopt(updated);
                  } catch (e) {
                    if (mounted) await showError(context, e);
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _inboxSection(AppColors colors) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }
    if (_voicemails.isEmpty) {
      return const EmptyState(
        icon: CupertinoIcons.recordingtape,
        title: 'No voicemails yet',
        message:
            'Caller replies recorded by voicemail will be stored privately here on your phone.',
      );
    }

    return InsetSection(
      header: 'Saved voicemails',
      children: [
        for (final vm in _voicemails) ...[
          _voicemailTile(colors, vm),
          if (_playingVmId == vm.id) _playbackBar(colors, vm),
        ],
      ],
    );
  }

  Widget _voicemailTile(AppColors colors, VoicemailItem vm) {
    final isPlaying = _playingVmId == vm.id;
    final durLabel = isPlaying
        ? '${_formatMs(_playPosMs)} / ${_formatMs(_playDurMs > 0 ? _playDurMs : vm.durationMs)}'
        : _formatMs(vm.durationMs);
    final subtitleParts = <String>[
      When.stamp(vm.createdAt),
      durLabel,
      if (vm.greetingLabel != null && vm.greetingLabel!.isNotEmpty)
        vm.greetingLabel!,
    ];

    return InsetTile(
      title: vm.display,
      subtitle: subtitleParts.join(' · '),
      maxSubtitleLines: 2,
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          GlyphBadge(
            icon: isPlaying
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_fill,
            color: isPlaying ? colors.tint : null,
          ),
          if (!vm.isRead)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: colors.tint,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: Size.zero,
            onPressed: () => _toggleRead(vm),
            child: Icon(
              vm.isRead
                  ? CupertinoIcons.envelope_open
                  : CupertinoIcons.envelope_badge,
              size: 18,
              color: colors.secondaryLabel,
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: Size.zero,
            onPressed: () => _deleteVoicemail(vm),
            child: Icon(
              CupertinoIcons.trash,
              size: 17,
              color: colors.danger,
            ),
          ),
        ],
      ),
      onTap: () => _togglePlayVoicemail(vm),
    );
  }
}

class _VoicemailGreetingTextSheet extends StatefulWidget {
  const _VoicemailGreetingTextSheet({
    required this.app,
    required this.initialText,
  });

  final AppController app;
  final String initialText;

  @override
  State<_VoicemailGreetingTextSheet> createState() =>
      _VoicemailGreetingTextSheetState();
}

class _VoicemailGreetingTextSheetState
    extends State<_VoicemailGreetingTextSheet> {
  late final TextEditingController _controller;
  MessageShape? _shape;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _controller.addListener(_describe);
    _describe();
  }

  Future<void> _describe() async {
    final text = _controller.text;
    if (text.isEmpty) {
      if (mounted) setState(() => _shape = null);
      return;
    }
    try {
      final shape = await Native.describeMessage(
        text,
        substitute: text.contains('{'),
      );
      if (mounted) setState(() => _shape = shape);
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      await showError(context, 'Enter a voicemail greeting first.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.app.set('voicemail_greeting_text', text);
      await widget.app.set('voicemail_greeting_mode', 'tts');
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FormSheet(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 14, AppSpace.page, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Voicemail greeting',
                style: AppText.headline.copyWith(color: colors.label),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 32),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: AppText.subhead.copyWith(color: colors.secondaryLabel),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MessageComposerField(
            controller: _controller,
            placeholder: "Hi, I can't take your call. Please leave a message.",
            shape: _shape,
            autofocus: true,
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Save greeting',
            busy: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
