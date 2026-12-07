import 'dart:convert';

import 'package:billin/model/receipt.dart';
import 'package:billin/service/base_url_config.dart';
import 'package:billin/service/remote_ai_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _promptAsset = 'assets/prompts/receipt_extraction.json';

// Override for an Android emulator or a physical device, e.g.:
//   flutter run --dart-define=LLAMA_BASE_URL=http://10.0.2.2:9931
// The llama.cpp server must also listen on 0.0.0.0 (`--host 0.0.0.0`).
const _defaultBaseUrl = String.fromEnvironment(
  'LLAMA_BASE_URL',
  defaultValue: 'http://10.0.2.2:9931',
);

class ReceiptService {
  ReceiptService({
    Dio? dio,
    String? baseUrl,
    RemoteAiConfig? remoteConfig,
  }) : _useGlobalBaseUrl = dio == null && baseUrl == null,
       _remoteConfig = remoteConfig,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: BaseUrlConfig.normalize(baseUrl ?? baseUrlNotifier.value),
               connectTimeout: const Duration(seconds: 10),
               sendTimeout: const Duration(minutes: 1),
               receiveTimeout: const Duration(minutes: 5),
               headers: const {'Content-Type': 'application/json'},
             ),
           );

  /// Reactive base URL config used by default-constructed [ReceiptService] instances.
  static final BaseUrlConfig baseUrlConfig = BaseUrlConfig(
    prefsKey: 'llama_base_url',
    defaultUrlBuilder: () => _defaultBaseUrl,
  );

  /// Reactive remote AI config (e.g. OpenRouter) for testing or fallback.
  static final RemoteAiConfig remoteAiConfig = RemoteAiConfig();

  static ValueNotifier<String> get baseUrlNotifier => baseUrlConfig.notifier;
  static String get defaultBaseUrl => baseUrlConfig.defaultUrl;
  static String get currentBaseUrl => baseUrlConfig.currentUrl;
  static String? validateBaseUrl(String value) => BaseUrlConfig.validate(value);
  static Future<void> loadSavedBaseUrl() => baseUrlConfig.loadSaved();
  static Future<void> loadSavedRemoteAiConfig() => remoteAiConfig.loadSaved();
  static Future<void> setBaseUrl(String url) => baseUrlConfig.setUrl(url);
  static Future<void> resetBaseUrl() => baseUrlConfig.resetUrl();

  final Dio _dio;
  final bool _useGlobalBaseUrl;
  final RemoteAiConfig? _remoteConfig;
  String? _templateJson;

  String get activeBaseUrl =>
      _useGlobalBaseUrl ? baseUrlNotifier.value : _dio.options.baseUrl;

  /// Resolves the full chat-completions endpoint URL from a configured base URL.
  static String resolveChatCompletionsUrl(String baseUrl) {
    final normalized = BaseUrlConfig.normalize(baseUrl);
    if (normalized.endsWith('/chat/completions')) {
      return normalized;
    }
    if (normalized.endsWith('/v1')) {
      return '$normalized/chat/completions';
    }
    return '$normalized/v1/chat/completions';
  }

  Future<ReceiptData> extractFromImage(
    Uint8List imageBytes, {
    String mimeType = 'image/jpeg',
  }) async {
    if (imageBytes.isEmpty) {
      throw const ReceiptException('Gambar struk kosong.');
    }

    if (_useGlobalBaseUrl) {
      _dio.options.baseUrl = baseUrlNotifier.value;
    }

    final dataUrl = 'data:$mimeType;base64,${base64Encode(imageBytes)}';
    final remoteSettings =
        (_remoteConfig ?? (_useGlobalBaseUrl ? remoteAiConfig : null))?.current;

    if (remoteSettings != null && remoteSettings.useRemoteDirectly) {
      _assertRemoteConfigured(remoteSettings);
      return _extractFromRemote(dataUrl, remoteSettings);
    }

    try {
      return await _extractFromEndpoint(
        dataUrl: dataUrl,
        baseUrl: activeBaseUrl,
        isRemote: false,
      );
    } on DioException catch (error) {
      if (remoteSettings != null &&
          remoteSettings.fallbackToRemote &&
          remoteSettings.isConfigured) {
        return _extractFromRemote(dataUrl, remoteSettings);
      }
      throw ReceiptException(
        _messageFor(error, isRemote: false, baseUrl: activeBaseUrl),
      );
    }
  }

  void _assertRemoteConfigured(RemoteAiSettings settings) {
    if (BaseUrlConfig.validate(settings.baseUrl) != null) {
      throw const ReceiptException('URL Remote AI belum valid.');
    }
    if (settings.model.trim().isEmpty) {
      throw const ReceiptException(
        'Model Remote AI belum diisi di Developer Setting.',
      );
    }
    if (settings.apiKey.trim().isEmpty) {
      throw const ReceiptException(
        'API Key Remote AI belum diisi di Developer Setting.',
      );
    }
  }

  Future<ReceiptData> _extractFromRemote(
    String dataUrl,
    RemoteAiSettings settings,
  ) async {
    try {
      return await _extractFromEndpoint(
        dataUrl: dataUrl,
        baseUrl: settings.baseUrl,
        isRemote: true,
        model: settings.model.trim(),
        apiKey: settings.apiKey.trim(),
      );
    } on DioException catch (error) {
      throw ReceiptException(
        _messageFor(error, isRemote: true, baseUrl: settings.baseUrl),
      );
    }
  }

  Future<ReceiptData> _extractFromEndpoint({
    required String dataUrl,
    required String baseUrl,
    required bool isRemote,
    String? model,
    String? apiKey,
  }) async {
    try {
      final body = await _buildBody(
        dataUrl,
        isRemote: isRemote,
        model: model,
      );
      final headers = <String, dynamic>{
        'Content-Type': 'application/json',
        if (apiKey != null && apiKey.isNotEmpty)
          'Authorization': 'Bearer $apiKey',
      };
      final response = await _dio.post<dynamic>(
        resolveChatCompletionsUrl(baseUrl),
        data: body,
        options: Options(
          responseType: ResponseType.json,
          headers: headers,
        ),
      );

      final data = response.data;
      if (data is! Map) {
        throw const ReceiptException('Respons server tidak valid.');
      }

      final content = _extractContent(Map<String, dynamic>.from(data));
      return ReceiptData.fromJson(_decodeContent(content));
    } on ReceiptException {
      rethrow;
    } on FormatException {
      throw const ReceiptException(
        'Hasil model bukan JSON yang valid. Coba pindai ulang.',
      );
    }
  }

  Future<Map<String, dynamic>> _buildBody(
    String dataUrl, {
    required bool isRemote,
    String? model,
  }) async {
    _templateJson ??= await rootBundle.loadString(_promptAsset);
    final decoded = jsonDecode(_templateJson!);
    if (decoded is! Map<String, dynamic>) {
      throw const ReceiptException('Template prompt tidak valid.');
    }

    if (!_replaceImageUrl(decoded, dataUrl)) {
      throw const ReceiptException(
        'Placeholder {{receipt_image}} tidak ditemukan pada template prompt.',
      );
    }

    if (isRemote) {
      // llama.cpp-specific template kwargs are rejected by some hosted APIs.
      decoded.remove('chat_template_kwargs');
      if (model != null && model.isNotEmpty) {
        decoded['model'] = model;
      }
    }

    return decoded;
  }

  /// Replaces `{{receipt_image}}` anywhere in the template and returns whether
  /// it found the placeholder.
  bool _replaceImageUrl(dynamic node, String dataUrl) {
    var replaced = false;

    if (node is Map) {
      for (final key in node.keys.toList()) {
        final value = node[key];
        if (key == 'url' && value == '{{receipt_image}}') {
          node[key] = dataUrl;
          replaced = true;
        } else {
          replaced = _replaceImageUrl(value, dataUrl) || replaced;
        }
      }
    } else if (node is List) {
      for (final item in node) {
        replaced = _replaceImageUrl(item, dataUrl) || replaced;
      }
    }

    return replaced;
  }

  String _extractContent(Map<String, dynamic> data) {
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const ReceiptException('Model tidak mengembalikan hasil.');
    }

    final first = choices.first;
    if (first is! Map) {
      throw const ReceiptException('Format respons model tidak dikenal.');
    }

    final message = first['message'];
    final content = message is Map ? message['content'] : null;
    if (content is! String || content.trim().isEmpty) {
      throw const ReceiptException('Model tidak mengembalikan hasil.');
    }

    return content;
  }

  Map<String, dynamic> _decodeContent(String content) {
    var cleaned = content.trim();

    final fenced = RegExp(
      r'^```(?:json)?\s*([\s\S]*?)\s*```$',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (fenced != null) {
      cleaned = fenced.group(1)!.trim();
    }

    // Be defensive if the model adds a sentence before/after the JSON object.
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start >= 0 && end > start) {
      cleaned = cleaned.substring(start, end + 1);
    }

    final decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }

    return decoded;
  }

  String _messageFor(
    DioException error, {
    required bool isRemote,
    required String baseUrl,
  }) {
    final serverName = isRemote ? 'Server Remote AI' : 'Server llama.cpp';
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return isRemote
            ? '$serverName tidak merespons. Coba lagi.'
            : '$serverName tidak merespons. Pastikan server berjalan lalu coba lagi.';
      case DioExceptionType.connectionError:
        return 'Tidak dapat terhubung ke $serverName ($baseUrl).';
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;
        final detail = _serverDetail(error.response);
        if (detail.isEmpty) {
          return '$serverName mengembalikan error'
              '${statusCode == null ? '' : ' $statusCode'}.';
        }
        return '$serverName error $statusCode: $detail';
      case DioExceptionType.cancel:
        return 'Permintaan dibatalkan.';
      case DioExceptionType.badCertificate:
        return 'Sertifikat server tidak valid.';
      case DioExceptionType.unknown:
        return 'Gagal memindai struk: ${error.message ?? 'kesalahan jaringan'}.';
    }
  }

  String _serverDetail(Response<dynamic>? response) {
    final data = response?.data;
    if (data is! Map) {
      return '';
    }

    final error = data['error'];
    if (error is Map && error['message'] is String) {
      return (error['message'] as String).trim();
    }
    if (error is String) {
      return error.trim();
    }
    if (data['message'] is String) {
      return (data['message'] as String).trim();
    }

    return '';
  }
}

class ReceiptException implements Exception {
  const ReceiptException(this.message);

  final String message;

  @override
  String toString() => message;
}
