import '../config/cache_groups.dart';
import '../models/exercise_instance.dart';
import '../models/exercise_definition.dart';
import 'api_client.dart';
import 'base_api_service.dart';
import 'logger_service.dart';
import 'package:workout_app/config/api_config.dart';
import 'package:workout_app/models/muscle_info.dart';
import 'package:workout_app/models/progression_template.dart';
import 'package:http_parser/http_parser.dart';

class ExerciseService extends BaseApiService {
  final ApiClient _apiClient;
  final LoggerService _logger = LoggerService('ExerciseService');

  ExerciseService(this._apiClient) : super(_apiClient);




  Map<String, String> _buildExerciseDefinitionsQueryParams({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
  }) {
    final queryParams = <String, String>{};
    if (limit != null) queryParams['limit'] = limit.toString();
    if (offset != null) queryParams['offset'] = offset.toString();
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (muscleGroups != null && muscleGroups.isNotEmpty) {
      queryParams['muscle_group'] = muscleGroups.join(',');
    }
    if (equipment != null && equipment.isNotEmpty) {
      queryParams['equipment'] = equipment.join(',');
    }
    if (equipmentDetails != null && equipmentDetails.isNotEmpty) {
      queryParams['equipment_detail'] = equipmentDetails.join(',');
    }
    if (movementTypes != null && movementTypes.isNotEmpty) {
      queryParams['movement_type'] = movementTypes.join(',');
    }
    if (regions != null && regions.isNotEmpty) {
      queryParams['region'] = regions.join(',');
    }
    if (catalogTiers != null && catalogTiers.isNotEmpty) {
      queryParams['catalog_tier'] = catalogTiers.join(',');
    }
    if (includeInstructions) {
      queryParams['include_instructions'] = 'true';
    }
    return queryParams;
  }

  List<ExerciseDefinition> _parseExerciseDefinitions(dynamic response) {
    if (response is List) {
      return response
          .whereType<Map<String, dynamic>>()
          .map((json) => ExerciseDefinition.fromJson(json))
          .toList();
    }
    handleError(
      'Invalid response format for exercise definitions',
      Exception('Expected a list of exercise definitions'),
    );
  }

  Future<List<ExerciseDefinition>> getExerciseDefinitions({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
  }) async {
    try {
      // Build query parameters
      final queryParams = _buildExerciseDefinitionsQueryParams(
        limit: limit,
        offset: offset,
        search: search,
        muscleGroups: muscleGroups,
        equipment: equipment,
        equipmentDetails: equipmentDetails,
        movementTypes: movementTypes,
        regions: regions,
        catalogTiers: catalogTiers,
        includeInstructions: includeInstructions,
      );

      final uri = Uri.parse(ApiConfig.exerciseDefinitionsEndpoint).replace(
        queryParameters: queryParams.isEmpty ? null : queryParams,
      );

      final response = await _apiClient.get(
        uri.toString(),
        context: 'ExerciseService.getExerciseDefinitionsPaginated',
      );

      return _parseExerciseDefinitions(response);
    } catch (e, stackTrace) {
      handleError('Failed to get exercise definitions', e, stackTrace);
    }
  }

  Stream<SwrSnapshot<List<ExerciseDefinition>>> getExerciseDefinitionsSWRWithMeta({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    final hasSearch = search != null && search.trim().isNotEmpty;
    if (hasSearch) {
      // Free-text search bypasses persistent cache to avoid polluting SharedPreferences.
      final results = await getExerciseDefinitions(
        limit: limit,
        offset: offset,
        search: search,
        muscleGroups: muscleGroups,
        equipment: equipment,
        equipmentDetails: equipmentDetails,
        movementTypes: movementTypes,
        regions: regions,
        catalogTiers: catalogTiers,
        includeInstructions: includeInstructions,
      );
      yield SwrSnapshot<List<ExerciseDefinition>>(
        data: results,
        fromCache: false,
        isExpired: false,
        isOfflineFallback: false,
        savedAt: DateTime.now().toUtc(),
      );
      return;
    }

    final queryParams = _buildExerciseDefinitionsQueryParams(
      limit: limit,
      offset: offset,
      muscleGroups: muscleGroups,
      equipment: equipment,
      equipmentDetails: equipmentDetails,
      movementTypes: movementTypes,
      regions: regions,
      catalogTiers: catalogTiers,
      includeInstructions: includeInstructions,
    );
    final hasFilters =
        (muscleGroups != null && muscleGroups.isNotEmpty) ||
        (equipment != null && equipment.isNotEmpty) ||
        (equipmentDetails != null && equipmentDetails.isNotEmpty) ||
        (movementTypes != null && movementTypes.isNotEmpty) ||
        (regions != null && regions.isNotEmpty) ||
        includeInstructions;
    final isCoreOrDefaultTier =
        catalogTiers == null ||
        catalogTiers.isEmpty ||
        (catalogTiers.length == 1 &&
            catalogTiers.first.trim().toLowerCase() == 'core');
    final isDefaultPageZero =
        !hasFilters && (offset == null || offset == 0) && isCoreOrDefaultTier;

    await for (final snapshot in _apiClient.getSWRWithMeta(
      ApiConfig.exerciseDefinitionsEndpoint,
      queryParams: queryParams.isEmpty ? null : queryParams,
      context: 'ExerciseService.getExerciseDefinitionsSWR',
      ttlSeconds: isDefaultPageZero ? 3600 : 600,
      groups: const [CacheGroups.exercisesCatalog],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: isDefaultPageZero,
    )) {
      yield SwrSnapshot<List<ExerciseDefinition>>(
        data: _parseExerciseDefinitions(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<List<ExerciseDefinition>> getExerciseDefinitionsSWR({
    int? limit,
    int? offset,
    String? search,
    List<String>? muscleGroups,
    List<String>? equipment,
    List<String>? equipmentDetails,
    List<String>? movementTypes,
    List<String>? regions,
    List<String>? catalogTiers,
    bool includeInstructions = false,
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getExerciseDefinitionsSWRWithMeta(
      limit: limit,
      offset: offset,
      search: search,
      muscleGroups: muscleGroups,
      equipment: equipment,
      equipmentDetails: equipmentDetails,
      movementTypes: movementTypes,
      regions: regions,
      catalogTiers: catalogTiers,
      includeInstructions: includeInstructions,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }

  // Legacy method for backward compatibility
  @Deprecated(
    'Use getExerciseDefinitions with explicit catalogTiers/limit or getExercisesByIds instead.',
  )
  Future<List<ExerciseDefinition>> getExerciseDefinitionsLegacy() {
    return getExerciseDefinitions(
      limit: 500,
      catalogTiers: const ['core'],
    );
  }

  Future<ExerciseDefinition> uploadExerciseGif({
    required int exerciseId,
    required List<int> bytes,
    required String filename,
    MediaType? contentType,
  }) async {
    try {
      final endpoint = ApiConfig.uploadExerciseGifEndpoint(exerciseId.toString());
      _logger.d('Uploading exercise gif | endpoint=$endpoint | filename=$filename | bytes=${bytes.length}');

      final response = await _apiClient.postMultipart(
        endpoint,
        bytes: bytes,
        fileField: 'file',
        filename: filename,
        contentType: contentType,
        context: 'ExerciseService.uploadExerciseGif',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseDefinition.fromJson(response);
      }

      handleError(
        'Invalid response format when uploading exercise gif',
        Exception('Expected an exercise definition object'),
      );
    } catch (e, stackTrace) {
      handleError('Failed to upload exercise gif', e, stackTrace);
    }
  }


  List<MuscleInfo> _parseMuscles(dynamic response) {
    if (response is List) {
      return response
          .whereType<Map<String, dynamic>>()
          .map((json) => MuscleInfo.fromJson(json))
          .toList();
    }
    handleError(
      'Invalid response format for muscles',
      Exception('Expected a list of muscles'),
    );
  }

  Future<List<MuscleInfo>> getMuscles() async {
    try {
      final response = await _apiClient.get(
        ApiConfig.musclesEndpoint,
        context: 'ExerciseService.getMuscles',
      );
      return _parseMuscles(response);
    } catch (e, stackTrace) {
      handleError('Failed to get muscles', e, stackTrace);
    }
  }

  Stream<SwrSnapshot<List<MuscleInfo>>> getMusclesSWRWithMeta({
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in _apiClient.getSWRWithMeta(
      ApiConfig.musclesEndpoint,
      context: 'ExerciseService.getMusclesSWR',
      ttlSeconds: 3600,
      groups: const [CacheGroups.muscles],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
      pinned: true,
    )) {
      yield SwrSnapshot<List<MuscleInfo>>(
        data: _parseMuscles(snapshot.data),
        fromCache: snapshot.fromCache,
        isExpired: snapshot.isExpired,
        isOfflineFallback: snapshot.isOfflineFallback,
        savedAt: snapshot.savedAt,
        lastError: snapshot.lastError,
      );
    }
  }

  Stream<List<MuscleInfo>> getMusclesSWR({
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getMusclesSWRWithMeta(
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }


  Future<List<ExerciseDefinition>> getExercisesByIds(List<int> ids) async {
    try {
      final uniqueIds = ids.toSet().toList();
      if (uniqueIds.isEmpty) return [];

      const chunkSize = 200;
      final results = <ExerciseDefinition>[];
      for (var i = 0; i < uniqueIds.length; i += chunkSize) {
        final end = (i + chunkSize < uniqueIds.length)
            ? i + chunkSize
            : uniqueIds.length;
        final chunk = uniqueIds.sublist(i, end);
        final endpoint =
            '${ApiConfig.exerciseDefinitionsEndpoint}?ids=${chunk.join(',')}';
        _logger.d('Fetching exercise definitions | endpoint=$endpoint');

        final response = await _apiClient.get(
          endpoint,
          context: 'ExerciseService.getExercisesByIds',
        );

        results.addAll(_parseExerciseDefinitions(response));
      }

      return results;
    } catch (e, stackTrace) {
      handleError('Failed to get exercise definitions by IDs', e, stackTrace);
    }
  }


  Future<ExerciseDefinition> getExerciseDefinition(int id) async {
    try {
      final endpoint = ApiConfig.exerciseDefinitionByIdEndpoint(id.toString());
      _logger.d('Fetching exercise definition | endpoint=$endpoint');
      final response = await _apiClient.get(
        endpoint,
        context: 'ExerciseService.getExerciseDefinition',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseDefinition.fromJson(response);
      } else {
        handleError('Invalid response format for exercise definition',
            Exception('Expected an exercise definition object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to get exercise definition', e, stackTrace);
    }
  }

  Stream<SwrSnapshot<ExerciseDefinition>> getExerciseDefinitionSWRWithMeta(
    int id, {
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    final endpoint = ApiConfig.exerciseDefinitionByIdEndpoint(id.toString());
    await for (final snapshot in _apiClient.getSWRWithMeta(
      endpoint,
      context: 'ExerciseService.getExerciseDefinitionSWR',
      ttlSeconds: 3600,
      groups: [CacheGroups.exercisesCatalog, CacheGroups.exerciseDetail(id)],
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.data is Map<String, dynamic>) {
        yield SwrSnapshot<ExerciseDefinition>(
          data: ExerciseDefinition.fromJson(
            snapshot.data as Map<String, dynamic>,
          ),
          fromCache: snapshot.fromCache,
          isExpired: snapshot.isExpired,
          isOfflineFallback: snapshot.isOfflineFallback,
          savedAt: snapshot.savedAt,
          lastError: snapshot.lastError,
        );
      } else {
        handleError(
          'Invalid response format for exercise definition',
          Exception('Expected an exercise definition object'),
        );
      }
    }
  }

  Stream<ExerciseDefinition> getExerciseDefinitionSWR(
    int id, {
    bool emitExpired = true,
    bool skipNetworkIfFresh = false,
  }) async* {
    await for (final snapshot in getExerciseDefinitionSWRWithMeta(
      id,
      emitExpired: emitExpired,
      skipNetworkIfFresh: skipNetworkIfFresh,
    )) {
      if (snapshot.isOfflineFallback) continue;
      yield snapshot.data;
    }
  }


  Future<ExerciseDefinition> createExerciseDefinition(ExerciseDefinition exercise) async {
    try {
      final endpoint = ApiConfig.exerciseDefinitionsEndpoint;
      final body = exercise.toJson();
      _logger.d('Creating exercise definition | endpoint=$endpoint | body=$body');
      final response = await _apiClient.post(
        endpoint,
        body,
        context: 'ExerciseService.createExerciseDefinition',
      );

      if (response is Map<String, dynamic>) {
        final created = ExerciseDefinition.fromJson(response);
        await _apiClient.invalidateCacheGroups(
          const [CacheGroups.exercisesCatalog],
        );
        return created;
      } else {
        handleError('Invalid response format when creating exercise definition',
            Exception('Expected an exercise definition object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to create exercise definition', e, stackTrace);
    }
  }


  Future<ExerciseDefinition> updateExerciseDefinition(ExerciseDefinition exercise) async {
    try {
      if (exercise.id == null) {
        throw Exception('Cannot update exercise definition without an ID');
      }

      final endpoint = ApiConfig.exerciseDefinitionByIdEndpoint(exercise.id.toString());
      final body = exercise.toJson();
      _logger.d('Updating exercise definition | endpoint=$endpoint | body=$body');
      final response = await _apiClient.put(
        endpoint,
        body,
        context: 'ExerciseService.updateExerciseDefinition',
      );

      if (response is Map<String, dynamic>) {
        final updated = ExerciseDefinition.fromJson(response);
        await _apiClient.invalidateCacheGroups([
          CacheGroups.exercisesCatalog,
          CacheGroups.exerciseDetail(exercise.id!),
        ]);
        return updated;
      } else {
        handleError('Invalid response format when updating exercise definition',
            Exception('Expected an exercise definition object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to update exercise definition', e, stackTrace);
    }
  }


  Future<bool> deleteExerciseDefinition(int id) async {
    try {
      final endpoint = ApiConfig.exerciseDefinitionByIdEndpoint(id.toString());
      _logger.d('Deleting exercise definition | endpoint=$endpoint');
      await _apiClient.delete(
        endpoint,
        context: 'ExerciseService.deleteExerciseDefinition',
      );
      await _apiClient.invalidateCacheGroups([
        CacheGroups.exercisesCatalog,
        CacheGroups.exerciseDetail(id),
      ]);
      return true;
    } catch (e, stackTrace) {
      handleError('Failed to delete exercise definition', e, stackTrace);
    }
  }


  Future<List<ProgressionTemplate>> getTemplates() async {

    return [];
  }

  Future<ExerciseDefinition> uploadExerciseImage({
    required int exerciseId,
    required List<int> bytes,
    required String filename,
    MediaType? contentType,
  }) async {
    try {
      final endpoint = ApiConfig.uploadExerciseImageEndpoint(exerciseId.toString());
      _logger.d('Uploading exercise image | endpoint=$endpoint | filename=$filename | bytes=${bytes.length}');

      final response = await _apiClient.postMultipart(
        endpoint,
        bytes: bytes,
        fileField: 'file',
        filename: filename,
        contentType: contentType,
        context: 'ExerciseService.uploadExerciseImage',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseDefinition.fromJson(response);
      }

      handleError(
        'Invalid response format when uploading exercise image',
        Exception('Expected an exercise definition object'),
      );
    } catch (e, stackTrace) {
      handleError('Failed to upload exercise image', e, stackTrace);
    }
  }




  Future<ExerciseInstance> getExerciseInstance(int id) async {
    try {
      final endpoint = ApiConfig.exerciseInstanceByIdEndpoint(id.toString());
      _logger.d('Fetching exercise instance | endpoint=$endpoint');
      final response = await _apiClient.get(
        endpoint,
        context: 'ExerciseService.getExerciseInstance',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseInstance.fromJson(response);
      } else {
        handleError('Invalid response format for exercise instance',
            Exception('Expected an exercise instance object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to get exercise instance', e, stackTrace);
    }
  }


  Future<ExerciseInstance> createExerciseInstance(ExerciseInstance instance) async {
    try {
      final endpoint = ApiConfig.getInstancesByWorkoutEndpoint(instance.workoutId.toString());
      final body = instance.toJson();
      _logger.d('POST ExerciseInstance | endpoint=$endpoint | body=$body');
      final response = await _apiClient.post(
        endpoint,
        body,
        context: 'ExerciseService.createExerciseInstance',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseInstance.fromJson(response);
      } else {
        handleError('Invalid response format when creating exercise instance',
            Exception('Expected an exercise instance object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to create exercise instance', e, stackTrace);
    }
  }


  Future<ExerciseInstance> updateExerciseInstance(ExerciseInstance instance) async {
    try {
      if (instance.id == null) {
        throw Exception('Cannot update exercise instance without an ID');
      }

      final endpoint = ApiConfig.exerciseInstanceByIdEndpoint(instance.id.toString());
      final payload = instance.toJson();
      _logger.d('PUT ExerciseInstance | endpoint=$endpoint | body=$payload');
      final response = await _apiClient.put(
        endpoint,
        payload,
        context: 'ExerciseService.updateExerciseInstance',
      );

      if (response is Map<String, dynamic>) {
        return ExerciseInstance.fromJson(response);
      } else {
        handleError('Invalid response format when updating exercise instance',
            Exception('Expected an exercise instance object'));
      }
    } catch (e, stackTrace) {
      handleError('Failed to update exercise instance', e, stackTrace);
    }
  }


  Future<bool> deleteExerciseInstance(int id) async {
    try {
      final endpoint = ApiConfig.exerciseInstanceByIdEndpoint(id.toString());
      _logger.d('DELETE ExerciseInstance | endpoint=$endpoint');
      await _apiClient.delete(
        endpoint,
        context: 'ExerciseService.deleteExerciseInstance',
      );
      return true;
    } catch (e, stackTrace) {
      handleError('Failed to delete exercise instance', e, stackTrace);
    }
  }
}
