import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:message_pro/core/config/app_config.dart';
import 'package:message_pro/core/storage/secure_storage_service.dart';

class ComposerSnippetService {
  final SecureStorageService _storage;
  final Dio _dio;

  ComposerSnippetService({SecureStorageService? storage, Dio? dio})
    : _storage = storage ?? SecureStorageService(),
      _dio = dio ?? Dio();

  Future<List<String>> downloadSnippetFiles({
    required List<String> fileUrls,
    required int currentAttachedCount,
    required int maxLimit,
  }) async {
    final downloadedPaths = <String>[];
    if (fileUrls.isEmpty) return downloadedPaths;

    try {
      final tempDir = await getTemporaryDirectory();
      final base = await _storage.getBaseUrl();
      final uri = Uri.tryParse(
        base.isNotEmpty ? base : AppConfig.defaultBaseUrl,
      );
      final domainRoot = uri != null
          ? '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}'
          : AppConfig.defaultBaseUrl;
      final domainHost = uri?.host;

      final authHeaders = await _storage.getAuthHeaders();
      final headers = <String, String>{};
      if (authHeaders != null) {
        if (authHeaders['access-token'] != null) {
          headers['access-token'] = authHeaders['access-token']!;
        }
        if (authHeaders['client'] != null) {
          headers['client'] = authHeaders['client']!;
        }
        if (authHeaders['uid'] != null) headers['uid'] = authHeaders['uid']!;
      }

      _dio.options = BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        receiveTimeout: const Duration(seconds: 35),
        followRedirects: true,
        validateStatus: (status) => status != null && status < 400,
      );

      final availableSlots = maxLimit - currentAttachedCount;
      if (availableSlots <= 0) return downloadedPaths;

      final urlsToDownload = fileUrls.take(availableSlots).toList();
      final results = await Future.wait(
        urlsToDownload.asMap().entries.map((entry) async {
          final i = entry.key;
          var url = entry.value.trim();
          if (url.isEmpty) return null;
          if (url.startsWith('/')) {
            url = '$domainRoot$url';
          }

          try {
            final targetUri = Uri.tryParse(url);
            final isSameHost =
                targetUri != null &&
                domainHost != null &&
                targetUri.host == domainHost;

            final response = await _dio.get<List<int>>(
              url,
              options: Options(
                responseType: ResponseType.bytes,
                headers: isSameHost ? headers : null,
              ),
            );

            final cleanUrl = url.split('?').first;
            final lastSegment = cleanUrl.split('/').last;
            String ext = lastSegment.contains('.')
                ? lastSegment.split('.').last.toLowerCase()
                : '';
            if (ext.length > 5 || ext.isEmpty) {
              final contentType =
                  response.headers.value('content-type')?.toLowerCase() ?? '';
              if (contentType.contains('jpeg') || contentType.contains('jpg')) {
                ext = 'jpg';
              } else if (contentType.contains('webp')) {
                ext = 'webp';
              } else if (contentType.contains('gif')) {
                ext = 'gif';
              } else if (contentType.contains('mp4')) {
                ext = 'mp4';
              } else if (contentType.contains('pdf')) {
                ext = 'pdf';
              } else {
                ext = 'png';
              }
            }

            final fileName =
                'snippet_${DateTime.now().millisecondsSinceEpoch}_$i.$ext';
            final file = File('${tempDir.path}/$fileName');
            final data = response.data;
            if (data != null && data.isNotEmpty) {
              final preparedData = await _optimizeImage(data, ext: ext);
              await file.writeAsBytes(preparedData);
              return file.path;
            }
          } catch (e) {
            debugPrint('Error downloading snippet file ($url): $e');
          }
          return null;
        }),
      );
      downloadedPaths.addAll(results.whereType<String>());
    } catch (e) {
      debugPrint('Error in downloadSnippetFiles: $e');
    }
    return downloadedPaths;
  }

  Future<List<int>> _optimizeImage(
    List<int> bytes, {
    required String ext,
  }) async {
    if (bytes.length < 1024 * 1024 ||
        !const {'jpg', 'jpeg', 'png'}.contains(ext)) {
      return bytes;
    }

    try {
      final compressed = await FlutterImageCompress.compressWithList(
        Uint8List.fromList(bytes),
        minWidth: 1920,
        minHeight: 1920,
        quality: 82,
        format: ext == 'png' ? CompressFormat.png : CompressFormat.jpeg,
      );
      return compressed.length < bytes.length ? compressed : bytes;
    } catch (e) {
      debugPrint('Could not optimize snippet image: $e');
      return bytes;
    }
  }
}
