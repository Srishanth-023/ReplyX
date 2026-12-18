import 'dart:convert';

import 'package:flutter/services.dart';

import 'tutorial_models.dart';

/// Persistence contract for ReplyX interactive tutorial state.
abstract interface class TutorialStorage {
  Future<TutorialProgress> load();
  Future<void> save(TutorialProgress progress);
  Future<void> reset();
}

/// Platform-backed progress storage using `replyx/tutorial` (separate SharedPreferences namespace).
class MethodChannelTutorialStorage implements TutorialStorage {
  const MethodChannelTutorialStorage({
    MethodChannel channel = const MethodChannel('replyx/tutorial'),
  }) : _channel = channel;

  final MethodChannel _channel;

  @override
  Future<TutorialProgress> load() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadProgress');
      if (raw == null || raw.isEmpty) {
        return const TutorialProgress(initialized: false);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const TutorialProgress(initialized: false);
      }
      return TutorialProgress.fromJson(decoded, storageAvailable: true);
    } on MissingPluginException {
      return const TutorialProgress(initialized: true, storageAvailable: false);
    } catch (_) {
      return const TutorialProgress(initialized: false, storageAvailable: true);
    }
  }

  @override
  Future<void> save(TutorialProgress progress) async {
    try {
      await _channel.invokeMethod<bool>('saveProgress', {
        'json': jsonEncode(progress.toJson()),
      });
    } on MissingPluginException {
      // Safe no-op when running without Android embedding (e.g. non-tutorial widget tests).
    } catch (_) {}
  }

  @override
  Future<void> reset() async {
    try {
      await _channel.invokeMethod<bool>('resetProgress');
    } on MissingPluginException {
      // Safe no-op in widget-only environments.
    } catch (_) {}
  }
}

/// Deterministic in-memory storage used in unit, widget, and sandbox isolation tests.
class InMemoryTutorialStorage implements TutorialStorage {
  InMemoryTutorialStorage([TutorialProgress? initial])
    : _progress =
          initial ??
          const TutorialProgress(initialized: false, storageAvailable: true);

  TutorialProgress _progress;
  int loadCalls = 0;
  int saveCalls = 0;
  int resetCalls = 0;

  TutorialProgress get current => _progress;

  @override
  Future<TutorialProgress> load() async {
    loadCalls++;
    return _progress;
  }

  @override
  Future<void> save(TutorialProgress progress) async {
    saveCalls++;
    _progress = progress.copyWith(initialized: true, storageAvailable: true);
  }

  @override
  Future<void> reset() async {
    resetCalls++;
    _progress = const TutorialProgress(
      initialized: false,
      storageAvailable: true,
    );
  }
}
