import 'dart:convert';
import 'dart:typed_data';

import 'package:billin/service/receipt_service.dart';
import 'package:billin/service/remote_ai_config.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> recorded = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    recorded.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonReceiptResponse() {
  final payload = jsonEncode({
    'choices': [
      {
        'message': {
          'content': jsonEncode({
            'merchant_name': 'Toko Test',
            'date': '2026-12-07',
            'items': [
              {
                'id': 1,
                'name': 'Kopi',
                'qty': 1,
                'price': 15000,
                'total': 15000,
              },
            ],
            'subtotal': 15000,
            'tax': 0,
            'service_charge': 0,
            'discounts': 0,
            'grand_total': 15000,
          }),
        },
      },
    ],
  });
  return ResponseBody.fromString(
    payload,
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ReceiptService.resolveChatCompletionsUrl', () {
    test('handles root, /v1, trailing slash, and full endpoint URLs', () {
      expect(
        ReceiptService.resolveChatCompletionsUrl('http://10.0.2.2:9931'),
        'http://10.0.2.2:9931/v1/chat/completions',
      );
      expect(
        ReceiptService.resolveChatCompletionsUrl(
          'https://openrouter.ai/api/v1/',
        ),
        'https://openrouter.ai/api/v1/chat/completions',
      );
      expect(
        ReceiptService.resolveChatCompletionsUrl(
          'https://openrouter.ai/api/v1/chat/completions',
        ),
        'https://openrouter.ai/api/v1/chat/completions',
      );
    });
  });

  group('ReceiptService remote & fallback', () {
    final sampleBytes = Uint8List.fromList([1, 2, 3, 4]);

    test('uses local llama.cpp by default and preserves chat_template_kwargs',
        () async {
      final adapter = _RecordingAdapter((_) async => _jsonReceiptResponse());
      final dio = Dio(BaseOptions(baseUrl: 'http://10.0.2.2:9931'))
        ..httpClientAdapter = adapter;
      final remoteConfig = RemoteAiConfig(prefsPrefix: 'test_local');
      final service = ReceiptService(
        dio: dio,
        baseUrl: 'http://10.0.2.2:9931',
        remoteConfig: remoteConfig,
      );

      final result = await service.extractFromImage(sampleBytes);
      expect(result.merchantName, 'Toko Test');
      expect(adapter.recorded, hasLength(1));

      final req = adapter.recorded.single;
      expect(req.uri.toString(), 'http://10.0.2.2:9931/v1/chat/completions');
      expect(req.headers['Authorization'], isNull);

      final body = req.data as Map<String, dynamic>;
      expect(body.containsKey('model'), isFalse);
      expect(body.containsKey('chat_template_kwargs'), isTrue);
      expect(body['response_format'], isA<Map<String, dynamic>>());
    });

    test('direct remote mode sends model, auth header, and omits llama kwargs',
        () async {
      final adapter = _RecordingAdapter((_) async => _jsonReceiptResponse());
      final dio = Dio(BaseOptions(baseUrl: 'http://10.0.2.2:9931'))
        ..httpClientAdapter = adapter;
      final remoteConfig = RemoteAiConfig(prefsPrefix: 'test_direct');
      await remoteConfig.saveCredentials(
        baseUrl: 'https://openrouter.ai/api/v1',
        model: 'nvidia/nemotron-3.5-super-vl',
        apiKey: 'sk-or-test-key',
      );
      await remoteConfig.setModes(useRemoteDirectly: true);

      final service = ReceiptService(
        dio: dio,
        baseUrl: 'http://10.0.2.2:9931',
        remoteConfig: remoteConfig,
      );

      final result = await service.extractFromImage(sampleBytes);
      expect(result.grandTotal, 15000);
      expect(adapter.recorded, hasLength(1));

      final req = adapter.recorded.single;
      expect(
        req.uri.toString(),
        'https://openrouter.ai/api/v1/chat/completions',
      );
      expect(req.headers['Authorization'], 'Bearer sk-or-test-key');

      final body = req.data as Map<String, dynamic>;
      expect(body['model'], 'nvidia/nemotron-3.5-super-vl');
      expect(body.containsKey('chat_template_kwargs'), isFalse);
      expect(body['response_format'], isA<Map<String, dynamic>>());
    });

    test('fallback mode retries on remote when local llama.cpp fails',
        () async {
      final adapter = _RecordingAdapter((options) async {
        if (options.uri.toString().startsWith('http://10.0.2.2:9931')) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _jsonReceiptResponse();
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://10.0.2.2:9931'))
        ..httpClientAdapter = adapter;
      final remoteConfig = RemoteAiConfig(prefsPrefix: 'test_fallback');
      await remoteConfig.saveCredentials(
        baseUrl: 'https://openrouter.ai/api/v1',
        model: 'nvidia/nemotron-3.5-super-vl',
        apiKey: 'sk-or-fallback',
      );
      await remoteConfig.setModes(fallbackToRemote: true);

      final service = ReceiptService(
        dio: dio,
        baseUrl: 'http://10.0.2.2:9931',
        remoteConfig: remoteConfig,
      );

      final result = await service.extractFromImage(sampleBytes);
      expect(result.merchantName, 'Toko Test');
      expect(adapter.recorded, hasLength(2));
      expect(
        adapter.recorded[0].uri.toString(),
        'http://10.0.2.2:9931/v1/chat/completions',
      );
      expect(
        adapter.recorded[1].uri.toString(),
        'https://openrouter.ai/api/v1/chat/completions',
      );
    });
  });
}
