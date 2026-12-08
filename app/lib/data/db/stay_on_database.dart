import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'schema_sql.dart';
import 'stay_on_sql_executor.dart';

class _SqfliteExecutor implements StayOnSqlExecutor {
  const _SqfliteExecutor(this._executor);

  final DatabaseExecutor _executor;

  @override
  Future<void> execute(String sql, [List<Object?> arguments = const []]) {
    return _executor.execute(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]) {
    return _executor.rawQuery(sql, arguments);
  }

  @override
  Future<int> rawInsert(String sql, [List<Object?> arguments = const []]) {
    return _executor.rawInsert(sql, arguments);
  }

  @override
  Future<int> rawUpdate(String sql, [List<Object?> arguments = const []]) {
    return _executor.rawUpdate(sql, arguments);
  }

  @override
  Future<int> rawDelete(String sql, [List<Object?> arguments = const []]) {
    return _executor.rawDelete(sql, arguments);
  }
}

/// Production `sqflite`-backed database managing `batterytwin.db` in private
/// internal app storage (`allowBackup=false`).
class StayOnDatabase implements StayOnSqlDatabase {
  StayOnDatabase._(this._db);

  final Database _db;

  static Future<StayOnDatabase> open({
    String? overridePath,
    DatabaseFactory? factory,
  }) async {
    final dbPath = overridePath ?? await _resolveDefaultPath();
    final dbFactory = factory ?? databaseFactory;

    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: StayOnSchemaSql.currentVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON;');
        },
        onCreate: (db, version) async {
          await StayOnSchemaSql.createSchema(_SqfliteExecutor(db));
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await StayOnSchemaSql.upgradeSchema(
            _SqfliteExecutor(db),
            oldVersion: oldVersion,
            newVersion: newVersion,
          );
        },
      ),
    );
    return StayOnDatabase._(db);
  }

  static Future<String> _resolveDefaultPath() async {
    final dir = await getApplicationSupportDirectory();
    final sep = dir.path.endsWith('/') || dir.path.endsWith('\\') ? '' : '/';
    return '${dir.path}$sep${StayOnSchemaSql.databaseFileName}';
  }

  @override
  Future<void> execute(String sql, [List<Object?> arguments = const []]) {
    return _db.execute(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]) {
    return _db.rawQuery(sql, arguments);
  }

  @override
  Future<int> rawInsert(String sql, [List<Object?> arguments = const []]) {
    return _db.rawInsert(sql, arguments);
  }

  @override
  Future<int> rawUpdate(String sql, [List<Object?> arguments = const []]) {
    return _db.rawUpdate(sql, arguments);
  }

  @override
  Future<int> rawDelete(String sql, [List<Object?> arguments = const []]) {
    return _db.rawDelete(sql, arguments);
  }

  @override
  Future<T> runInTransaction<T>(
    Future<T> Function(StayOnSqlExecutor txn) action, {
    bool immediate = false,
  }) async {
    if (immediate) {
      await _db.execute('BEGIN IMMEDIATE;');
      try {
        final result = await action(this);
        await _db.execute('COMMIT;');
        return result;
      } catch (_) {
        await _db.execute('ROLLBACK;');
        rethrow;
      }
    }
    return _db.transaction((txn) => action(_SqfliteExecutor(txn)));
  }

  @override
  Future<int> getUserVersion() async {
    final rows = await _db.rawQuery('PRAGMA user_version;');
    if (rows.isEmpty) return 0;
    return (rows.first.values.first as int?) ?? 0;
  }

  @override
  Future<void> close() => _db.close();
}
