import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:pretty_dio_logger/pretty_dio_logger.dart';
import '../config/app_config.dart';
import '../di/injection_container.dart';
import '../services/network_status_service.dart';
import '../services/performance_service.dart';
import '../storage/secure_storage_service.dart';
import '../utils/sanitize_utf16.dart';
import 'auth_interceptor.dart';

class ApiClient {
  static final ApiClient _instance = ApiClient._internal();
  factory ApiClient() => _instance;

  late Dio _dio;
  final _expired = StreamController<void>.broadcast(sync: true);
  Stream<void> get sessionExpired => _expired.stream;
  final SecureStorageService _storage = SecureStorageService();

  ApiClient._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.defaultBaseUrl,
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: const Duration(seconds: 25),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.extra['request_start_time'] = DateTime.now().millisecondsSinceEpoch;
          handler.next(options);
        },
        onResponse: (response, handler) {
          response.data = sanitizeJsonStrings(response.data);
          final start = response.requestOptions.extra['request_start_time'] as int?;
          if (start != null) {
            final duration = DateTime.now().millisecondsSinceEpoch - start;
            debugPrint('⏱️ [PERF] ${response.requestOptions.method} ${response.requestOptions.path} | Status: ${response.statusCode} | Time: ${duration}ms');
          }
          handler.next(response);
        },
        onError: (error, handler) {
          final start = error.requestOptions.extra['request_start_time'] as int?;
          if (start != null) {
            final duration = DateTime.now().millisecondsSinceEpoch - start;
            debugPrint('⏱️ [PERF-ERROR] ${error.requestOptions.method} ${error.requestOptions.path} | Status: ${error.response?.statusCode} | Time: ${duration}ms');
          }
          if (error.type == DioExceptionType.connectionError ||
              error.type == DioExceptionType.connectionTimeout) {
            if (sl.isRegistered<NetworkStatusService>()) {
              sl<NetworkStatusService>().reportConnectionError();
            }
          }
          handler.next(error);
        },
      ),
    );
    _dio.interceptors.add(PerformanceService.createDioInterceptor());
    _dio.interceptors.add(AuthInterceptor(
      checkProfile: () async { await _dio.get('profile'); },
      onSessionExpired: () => _expired.add(null),
    ));
    if (kDebugMode) {
      _dio.interceptors.add(
        PrettyDioLogger(
          requestHeader: false,
          requestBody: false,
          responseBody: false,
          responseHeader: false,
          error: true,
          compact: true,
          maxWidth: 90,
          logPrint: (object) => debugPrint('$object'),
        ),
      );
    }
    _initBaseUrl();
  }

  Dio get dio => _dio;

  Future<void> _initBaseUrl() async {
    final base = await _storage.getBaseUrl();
    _dio.options.baseUrl = base.endsWith('/') ? base : '$base/';
  }

  void updateBaseUrl(String newUrl) {
    _dio.options.baseUrl = newUrl.endsWith('/') ? newUrl : '$newUrl/';
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.get<T>(path, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.post<T>(path, data: data, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.patch<T>(path, data: data, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.put<T>(path, data: data, queryParameters: queryParameters, options: options);
  }

  Future<Response<T>> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.delete<T>(path, data: data, queryParameters: queryParameters, options: options);
  }
}
