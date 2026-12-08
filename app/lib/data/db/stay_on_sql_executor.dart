/// Minimal abstraction over a SQLite database/transaction executor so domain
/// repositories can run against `sqflite` in production and real SQLite FFI in
/// deterministic tests.
abstract interface class StayOnSqlExecutor {
  Future<void> execute(String sql, [List<Object?> arguments = const []]);
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]);
  Future<int> rawInsert(String sql, [List<Object?> arguments = const []]);
  Future<int> rawUpdate(String sql, [List<Object?> arguments = const []]);
  Future<int> rawDelete(String sql, [List<Object?> arguments = const []]);
}

abstract interface class StayOnSqlDatabase extends StayOnSqlExecutor {
  Future<T> runInTransaction<T>(
    Future<T> Function(StayOnSqlExecutor txn) action, {
    bool immediate = false,
  });

  Future<int> getUserVersion();
  Future<void> close();
}
