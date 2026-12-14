import 'dart:async';

import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/repositories/account_repository.dart';

/// An account repository that only knows how to write view choices (HP-39):
/// records every write, can fail or refuse, and can hold a write open until
/// [gate] completes. Holds what a server would, so answers merge like one.
class FakeViewPreferencesRepository implements AccountRepository {
  final Map<String, String> held = {};
  final List<Map<String, String?>> writes = [];

  /// A status for [ApiFailure], or 0 for a connection that never answered.
  int? failWith;
  Future<void>? gate;

  @override
  Future<Map<String, String>> updateViewPreferences(
    Map<String, String?> changes,
  ) async {
    writes.add(Map.of(changes));
    await gate;
    final status = failWith;
    if (status != null) {
      if (status == 0) throw StateError('offline');
      throw ApiFailure('refused', statusCode: status);
    }
    changes.forEach((key, value) {
      if (value == null) {
        held.remove(key);
      } else {
        held[key] = value;
      }
    });
    return Map.of(held);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
