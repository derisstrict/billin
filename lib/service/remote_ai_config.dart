import 'package:billin/service/base_url_config.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Immutable snapshot of the remote OpenAI-compatible AI configuration
/// (e.g. OpenRouter) used for direct testing or fallback in [ReceiptService].
class RemoteAiSettings {
  const RemoteAiSettings({
    this.useRemoteDirectly = false,
    this.fallbackToRemote = false,
    this.baseUrl = defaultBaseUrl,
    this.model = '',
    this.apiKey = '',
  });

  static const String defaultBaseUrl = 'https://openrouter.ai/api/v1';

  final bool useRemoteDirectly;
  final bool fallbackToRemote;
  final String baseUrl;
  final String model;
  final String apiKey;

  bool get isConfigured =>
      BaseUrlConfig.validate(baseUrl) == null &&
      model.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty;

  RemoteAiSettings copyWith({
    bool? useRemoteDirectly,
    bool? fallbackToRemote,
    String? baseUrl,
    String? model,
    String? apiKey,
  }) {
    return RemoteAiSettings(
      useRemoteDirectly: useRemoteDirectly ?? this.useRemoteDirectly,
      fallbackToRemote: fallbackToRemote ?? this.fallbackToRemote,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      apiKey: apiKey ?? this.apiKey,
    );
  }
}

/// Reactive + persisted configuration for a remote OpenAI-compatible endpoint.
class RemoteAiConfig {
  RemoteAiConfig({this.prefsPrefix = 'remote_ai'});

  final String prefsPrefix;

  late final ValueNotifier<RemoteAiSettings> notifier =
      ValueNotifier<RemoteAiSettings>(const RemoteAiSettings());

  RemoteAiSettings get current => notifier.value;

  String get _useDirectlyKey => '${prefsPrefix}_use_directly';
  String get _fallbackKey => '${prefsPrefix}_fallback';
  String get _baseUrlKey => '${prefsPrefix}_base_url';
  String get _modelKey => '${prefsPrefix}_model';
  String get _apiKeyKey => '${prefsPrefix}_api_key';

  /// Loads any previously persisted settings from [SharedPreferences].
  Future<void> loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_baseUrlKey);
    final validUrl =
        savedUrl != null && BaseUrlConfig.validate(savedUrl) == null
        ? BaseUrlConfig.normalize(savedUrl)
        : RemoteAiSettings.defaultBaseUrl;

    notifier.value = RemoteAiSettings(
      useRemoteDirectly: prefs.getBool(_useDirectlyKey) ?? false,
      fallbackToRemote: prefs.getBool(_fallbackKey) ?? false,
      baseUrl: validUrl,
      model: (prefs.getString(_modelKey) ?? '').trim(),
      apiKey: (prefs.getString(_apiKeyKey) ?? '').trim(),
    );
  }

  /// Updates the toggle flags and persists them immediately.
  Future<void> setModes({
    bool? useRemoteDirectly,
    bool? fallbackToRemote,
  }) async {
    final updated = notifier.value.copyWith(
      useRemoteDirectly: useRemoteDirectly,
      fallbackToRemote: fallbackToRemote,
    );
    notifier.value = updated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_useDirectlyKey, updated.useRemoteDirectly);
    await prefs.setBool(_fallbackKey, updated.fallbackToRemote);
  }

  /// Validates, saves, and persists the remote endpoint credentials.
  Future<void> saveCredentials({
    required String baseUrl,
    required String model,
    required String apiKey,
  }) async {
    final urlError = BaseUrlConfig.validate(baseUrl);
    if (urlError != null) {
      throw ArgumentError(urlError);
    }

    final normalizedUrl = BaseUrlConfig.normalize(baseUrl);
    final trimmedModel = model.trim();
    final trimmedKey = apiKey.trim();

    notifier.value = notifier.value.copyWith(
      baseUrl: normalizedUrl,
      model: trimmedModel,
      apiKey: trimmedKey,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseUrlKey, normalizedUrl);
    await prefs.setString(_modelKey, trimmedModel);
    await prefs.setString(_apiKeyKey, trimmedKey);
  }

  /// Resets the remote endpoint settings to defaults and clears persistence.
  Future<void> reset() async {
    notifier.value = const RemoteAiSettings();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_useDirectlyKey);
    await prefs.remove(_fallbackKey);
    await prefs.remove(_baseUrlKey);
    await prefs.remove(_modelKey);
    await prefs.remove(_apiKeyKey);
  }
}
