import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import '../../../core/error/failures.dart';
import '../../../core/network/api_client.dart';
import '../../models/contact.dart';
import '../interfaces/i_collaborator_operations.dart';

class CollaboratorOperationsService implements ICollaboratorOperations {
  final ApiClient _api;

  CollaboratorOperationsService({ApiClient? api}) : _api = api ?? ApiClient();

  Contact? _parseCollaboratorsResponse(dynamic data) {
    if (data is List) {
      return Contact.fromJson({
        'id': 0,
        'name': '',
        'collaborators': data,
        'can_manage_collaborators': true,
      });
    }
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      final unwrapped = map['contact'] is Map
          ? Map<String, dynamic>.from(map['contact'] as Map)
          : map['payload'] is Map
              ? Map<String, dynamic>.from(map['payload'] as Map)
              : map['data'] is Map
                  ? Map<String, dynamic>.from(map['data'] as Map)
                  : map;
      if (!unwrapped.containsKey('can_manage_collaborators') &&
          !map.containsKey('can_manage_collaborators')) {
        unwrapped['can_manage_collaborators'] = true;
      }
      return Contact.fromJson(unwrapped);
    }
    return null;
  }

  @override
  Future<Either<Failure, Contact>> getCollaborators(int conversationId) async {
    try {
      final response = await _api.get('conversations/$conversationId/collaborators');
      final parsed = _parseCollaboratorsResponse(response.data);
      if (parsed != null) return Right(parsed);
      return Left(ServerFailure('Invalid response for collaborators'));
    } on DioException catch (e) {
      return Left(ServerFailure(e.message ?? 'فشل تحميل المتعاونين'));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, Contact>> addCollaborator(int conversationId, int userId) async {
    try {
      final response = await _api.post(
        'conversations/$conversationId/collaborators',
        data: {'user_id': userId},
      );
      final parsed = _parseCollaboratorsResponse(response.data);
      if (parsed != null) return Right(parsed);
      return Left(ServerFailure('Invalid response'));
    } on DioException catch (e) {
      return Left(ServerFailure(e.message ?? 'فشل إضافة المتعاون'));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, Contact>> removeCollaborator(int conversationId, int userId) async {
    try {
      final response = await _api.delete('conversations/$conversationId/collaborators/$userId');
      final parsed = _parseCollaboratorsResponse(response.data);
      if (parsed != null) return Right(parsed);
      return Left(ServerFailure('Invalid response'));
    } on DioException catch (e) {
      return Left(ServerFailure(e.message ?? 'فشل حذف المتعاون'));
    } catch (e) {
      return Left(ServerFailure(e.toString()));
    }
  }
}
