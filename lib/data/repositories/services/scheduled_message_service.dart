import 'dart:convert';
import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import '../../../core/di/injection_container.dart';
import '../../../core/error/failures.dart';
import '../../../core/network/api_client.dart';
import '../../models/scheduled_message.dart';

class ScheduledMessageService {
  final ApiClient _api;

  ScheduledMessageService({ApiClient? apiClient})
    : _api =
          apiClient ??
          (sl.isRegistered<ApiClient>() ? sl<ApiClient>() : ApiClient());

  /// Formats [dt] in local time as ISO8601 with explicit UTC offset
  /// (e.g. `2026-11-30T17:00:00+02:00`), as required by the backend API.
  static String formatIso8601WithOffset(DateTime dt) {
    final local = dt.toLocal();
    final offset = local.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMinutes = offset.inMinutes.abs();
    final offHours = (absMinutes ~/ 60).toString().padLeft(2, '0');
    final offMins = (absMinutes % 60).toString().padLeft(2, '0');

    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');

    return '$y-$m-${d}T$hh:$mm:$ss$sign$offHours:$offMins';
  }

  String _extractErrorMessage(
    DioException e, {
    String fallback = 'Request failed',
  }) {
    final data = e.response?.data;
    if (data is Map) {
      final err = data['error']?.toString().trim();
      if (err != null && err.isNotEmpty) return err;
      final msg = data['message']?.toString().trim();
      if (msg != null && msg.isNotEmpty) return msg;
    }
    if (e.response?.statusCode == 404) {
      return 'Scheduled messages endpoint not found';
    }
    return e.message ?? fallback;
  }

  /// GET `/conversations/:conversation_id/scheduled_messages`
  /// Returns pending (`scheduled` / `failed`) records ordered by `scheduled_at` then `id`.
  Future<Either<Failure, List<ScheduledMessage>>> getScheduledMessages(
    int conversationId,
  ) async {
    try {
      final response = await _api.get(
        'conversations/$conversationId/scheduled_messages',
      );
      final data = response.data;
      if (data is List) {
        final list = data
            .whereType<Map>()
            .map((e) => ScheduledMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        return Right(list);
      }
      return const Right([]);
    } on DioException catch (e) {
      return Left(ServerFailure(_extractErrorMessage(e)));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// GET `/conversations/:conversation_id/scheduled_messages/:id`
  /// Fetches a single record in any state (including `dispatched` and `cancelled`).
  Future<Either<Failure, ScheduledMessage>> getScheduledMessageById(
    int conversationId,
    int scheduledId,
  ) async {
    try {
      final response = await _api.get(
        'conversations/$conversationId/scheduled_messages/$scheduledId',
      );
      if (response.data is Map) {
        return Right(
          ScheduledMessage.fromJson(
            Map<String, dynamic>.from(response.data as Map),
          ),
        );
      }
      return const Left(ServerFailure('Invalid scheduled message response'));
    } on DioException catch (e) {
      return Left(ServerFailure(_extractErrorMessage(e)));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// POST `/conversations/:conversation_id/scheduled_messages`
  /// Uses JSON when [attachmentPaths] is empty, or multipart/form-data when attachments are included.
  Future<Either<Failure, ScheduledMessage>> createScheduledMessage({
    required int conversationId,
    required String requestId,
    required DateTime scheduledAt,
    required String content,
    List<String> attachmentPaths = const [],
    int? inReplyToId,
  }) async {
    try {
      final scheduledIso = formatIso8601WithOffset(scheduledAt);
      final limitedPaths = attachmentPaths.take(15).toList();
      final msgObj = <String, dynamic>{
        'content': content,
        'attachment_indexes': List<int>.generate(limitedPaths.length, (i) => i),
        if (inReplyToId != null)
          'content_attributes': {'in_reply_to': inReplyToId},
      };

      final Response<dynamic> response;
      if (limitedPaths.isEmpty) {
        response = await _api.post(
          'conversations/$conversationId/scheduled_messages',
          data: {
            'request_id': requestId,
            'scheduled_at': scheduledIso,
            'messages': [msgObj],
          },
        );
      } else {
        final multipartFiles = <MultipartFile>[];
        for (final path in limitedPaths) {
          final fileName = path.split('/').last;
          multipartFiles.add(
            await MultipartFile.fromFile(path, filename: fileName),
          );
        }
        final formData = FormData.fromMap({
          'request_id': requestId,
          'scheduled_at': scheduledIso,
          'messages': jsonEncode([msgObj]),
          'attachments[]': multipartFiles,
        });
        response = await _api.post(
          'conversations/$conversationId/scheduled_messages',
          data: formData,
          options: Options(contentType: 'multipart/form-data'),
        );
      }

      if (response.data is Map) {
        return Right(
          ScheduledMessage.fromJson(
            Map<String, dynamic>.from(response.data as Map),
          ),
        );
      }
      return const Left(ServerFailure('Invalid scheduled message response'));
    } on DioException catch (e) {
      return Left(ServerFailure(_extractErrorMessage(e)));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// PATCH `/conversations/:conversation_id/scheduled_messages/:id`
  /// Updates `scheduled_at` (clears error on failed records and retries at new time).
  Future<Either<Failure, ScheduledMessage>> rescheduleMessage({
    required int conversationId,
    required int scheduledId,
    required DateTime scheduledAt,
  }) async {
    try {
      final response = await _api.patch(
        'conversations/$conversationId/scheduled_messages/$scheduledId',
        data: {'scheduled_at': formatIso8601WithOffset(scheduledAt)},
      );
      if (response.data is Map) {
        return Right(
          ScheduledMessage.fromJson(
            Map<String, dynamic>.from(response.data as Map),
          ),
        );
      }
      return const Left(ServerFailure('Invalid scheduled message response'));
    } on DioException catch (e) {
      return Left(ServerFailure(_extractErrorMessage(e)));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  /// DELETE `/conversations/:conversation_id/scheduled_messages/:id`
  /// Soft-cancels a `scheduled` or `failed` record.
  Future<Either<Failure, ScheduledMessage>> cancelScheduledMessage({
    required int conversationId,
    required int scheduledId,
  }) async {
    try {
      final response = await _api.delete(
        'conversations/$conversationId/scheduled_messages/$scheduledId',
      );
      if (response.data is Map) {
        return Right(
          ScheduledMessage.fromJson(
            Map<String, dynamic>.from(response.data as Map),
          ),
        );
      }
      return const Left(ServerFailure('Invalid scheduled message response'));
    } on DioException catch (e) {
      return Left(ServerFailure(_extractErrorMessage(e)));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }
}
