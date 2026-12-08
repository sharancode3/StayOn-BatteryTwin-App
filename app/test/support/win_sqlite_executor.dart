import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:stay_on/data/db/schema_sql.dart';
import 'package:stay_on/data/db/stay_on_sql_executor.dart';

typedef _MallocNative = Pointer<Uint8> Function(IntPtr size);
typedef _MallocDart = Pointer<Uint8> Function(int size);
typedef _FreeNative = Void Function(Pointer<Uint8> ptr);
typedef _FreeDart = void Function(Pointer<Uint8> ptr);

typedef _OpenV2Native =
    Int32 Function(
      Pointer<Uint8> filename,
      Pointer<Pointer<Void>> ppDb,
      Int32 flags,
      Pointer<Void> zVfs,
    );
typedef _OpenV2Dart =
    int Function(
      Pointer<Uint8> filename,
      Pointer<Pointer<Void>> ppDb,
      int flags,
      Pointer<Void> zVfs,
    );

typedef _CloseNative = Int32 Function(Pointer<Void> db);
typedef _CloseDart = int Function(Pointer<Void> db);

typedef _PrepareV2Native =
    Int32 Function(
      Pointer<Void> db,
      Pointer<Uint8> zSql,
      Int32 nByte,
      Pointer<Pointer<Void>> ppStmt,
      Pointer<Pointer<Void>> pzTail,
    );
typedef _PrepareV2Dart =
    int Function(
      Pointer<Void> db,
      Pointer<Uint8> zSql,
      int nByte,
      Pointer<Pointer<Void>> ppStmt,
      Pointer<Pointer<Void>> pzTail,
    );

typedef _StepNative = Int32 Function(Pointer<Void> stmt);
typedef _StepDart = int Function(Pointer<Void> stmt);

typedef _FinalizeNative = Int32 Function(Pointer<Void> stmt);
typedef _FinalizeDart = int Function(Pointer<Void> stmt);

typedef _BindNullNative = Int32 Function(Pointer<Void> stmt, Int32 index);
typedef _BindNullDart = int Function(Pointer<Void> stmt, int index);

typedef _BindInt64Native =
    Int32 Function(Pointer<Void> stmt, Int32 index, Int64 value);
typedef _BindInt64Dart = int Function(Pointer<Void> stmt, int index, int value);

typedef _BindDoubleNative =
    Int32 Function(Pointer<Void> stmt, Int32 index, Double value);
typedef _BindDoubleDart =
    int Function(Pointer<Void> stmt, int index, double value);

typedef _BindTextNative =
    Int32 Function(
      Pointer<Void> stmt,
      Int32 index,
      Pointer<Uint8> value,
      Int32 nBytes,
      IntPtr destructor,
    );
typedef _BindTextDart =
    int Function(
      Pointer<Void> stmt,
      int index,
      Pointer<Uint8> value,
      int nBytes,
      int destructor,
    );

typedef _ColCountNative = Int32 Function(Pointer<Void> stmt);
typedef _ColCountDart = int Function(Pointer<Void> stmt);

typedef _ColTypeNative = Int32 Function(Pointer<Void> stmt, Int32 col);
typedef _ColTypeDart = int Function(Pointer<Void> stmt, int col);

typedef _ColNameNative = Pointer<Uint8> Function(Pointer<Void> stmt, Int32 col);
typedef _ColNameDart = Pointer<Uint8> Function(Pointer<Void> stmt, int col);

typedef _ColInt64Native = Int64 Function(Pointer<Void> stmt, Int32 col);
typedef _ColInt64Dart = int Function(Pointer<Void> stmt, int col);

typedef _ColDoubleNative = Double Function(Pointer<Void> stmt, Int32 col);
typedef _ColDoubleDart = double Function(Pointer<Void> stmt, int col);

typedef _ColTextNative = Pointer<Uint8> Function(Pointer<Void> stmt, Int32 col);
typedef _ColTextDart = Pointer<Uint8> Function(Pointer<Void> stmt, int col);

typedef _ErrmsgNative = Pointer<Uint8> Function(Pointer<Void> db);
typedef _ErrmsgDart = Pointer<Uint8> Function(Pointer<Void> db);

typedef _ChangesNative = Int32 Function(Pointer<Void> db);
typedef _ChangesDart = int Function(Pointer<Void> db);

typedef _LastRowIdNative = Int64 Function(Pointer<Void> db);
typedef _LastRowIdDart = int Function(Pointer<Void> db);

class SqliteException implements Exception {
  SqliteException(this.code, this.message);
  final int code;
  final String message;

  @override
  String toString() => 'SqliteException($code): $message';
}

/// Test-only real C SQLite 3 database adapter using Windows' built-in
/// `winsqlite3.dll` via pure `dart:ffi`.
class WinSqliteDatabase implements StayOnSqlDatabase {
  WinSqliteDatabase._(this._db);

  static final DynamicLibrary _crt = DynamicLibrary.open('ucrtbase.dll');
  static final DynamicLibrary _sqlite = DynamicLibrary.open('winsqlite3.dll');

  static final _MallocDart _malloc = _crt
      .lookupFunction<_MallocNative, _MallocDart>('malloc');
  static final _FreeDart _free = _crt.lookupFunction<_FreeNative, _FreeDart>(
    'free',
  );

  static final _OpenV2Dart _openV2 = _sqlite
      .lookupFunction<_OpenV2Native, _OpenV2Dart>('sqlite3_open_v2');
  static final _CloseDart _close = _sqlite
      .lookupFunction<_CloseNative, _CloseDart>('sqlite3_close');
  static final _PrepareV2Dart _prepareV2 = _sqlite
      .lookupFunction<_PrepareV2Native, _PrepareV2Dart>('sqlite3_prepare_v2');
  static final _StepDart _step = _sqlite.lookupFunction<_StepNative, _StepDart>(
    'sqlite3_step',
  );
  static final _FinalizeDart _finalize = _sqlite
      .lookupFunction<_FinalizeNative, _FinalizeDart>('sqlite3_finalize');
  static final _BindNullDart _bindNull = _sqlite
      .lookupFunction<_BindNullNative, _BindNullDart>('sqlite3_bind_null');
  static final _BindInt64Dart _bindInt64 = _sqlite
      .lookupFunction<_BindInt64Native, _BindInt64Dart>('sqlite3_bind_int64');
  static final _BindDoubleDart _bindDouble = _sqlite
      .lookupFunction<_BindDoubleNative, _BindDoubleDart>(
        'sqlite3_bind_double',
      );
  static final _BindTextDart _bindText = _sqlite
      .lookupFunction<_BindTextNative, _BindTextDart>('sqlite3_bind_text');
  static final _ColCountDart _colCount = _sqlite
      .lookupFunction<_ColCountNative, _ColCountDart>('sqlite3_column_count');
  static final _ColTypeDart _colType = _sqlite
      .lookupFunction<_ColTypeNative, _ColTypeDart>('sqlite3_column_type');
  static final _ColNameDart _colName = _sqlite
      .lookupFunction<_ColNameNative, _ColNameDart>('sqlite3_column_name');
  static final _ColInt64Dart _colInt64 = _sqlite
      .lookupFunction<_ColInt64Native, _ColInt64Dart>('sqlite3_column_int64');
  static final _ColDoubleDart _colDouble = _sqlite
      .lookupFunction<_ColDoubleNative, _ColDoubleDart>(
        'sqlite3_column_double',
      );
  static final _ColTextDart _colText = _sqlite
      .lookupFunction<_ColTextNative, _ColTextDart>('sqlite3_column_text');
  static final _ErrmsgDart _errmsg = _sqlite
      .lookupFunction<_ErrmsgNative, _ErrmsgDart>('sqlite3_errmsg');
  static final _ChangesDart _changes = _sqlite
      .lookupFunction<_ChangesNative, _ChangesDart>('sqlite3_changes');
  static final _LastRowIdDart _lastRowId = _sqlite
      .lookupFunction<_LastRowIdNative, _LastRowIdDart>(
        'sqlite3_last_insert_rowid',
      );

  static const int _sqliteOk = 0;
  static const int _sqliteRow = 100;
  static const int _sqliteDone = 101;
  static const int _sqliteOpenReadWrite = 0x00000002;
  static const int _sqliteOpenCreate = 0x00000004;
  static const int _sqliteOpenMemory = 0x00000080;
  static const int _sqliteTransient = -1;

  static const int _sqliteInteger = 1;
  static const int _sqliteFloat = 2;
  static const int _sqliteText = 3;
  static const int _sqliteNull = 5;

  final Pointer<Void> _db;

  static Future<WinSqliteDatabase> openInMemory({
    bool createSchema = true,
  }) async {
    final dbPtrOut = _malloc(sizeOf<Pointer<Void>>()).cast<Pointer<Void>>();
    final namePtr = _allocUtf8(':memory:');
    try {
      final rc = _openV2(
        namePtr,
        dbPtrOut,
        _sqliteOpenReadWrite | _sqliteOpenCreate | _sqliteOpenMemory,
        nullptr,
      );
      final db = dbPtrOut.value;
      if (rc != _sqliteOk || db == nullptr) {
        throw SqliteException(rc, 'Failed to open in-memory SQLite database');
      }
      final instance = WinSqliteDatabase._(db);
      await instance.execute('PRAGMA foreign_keys = ON;');
      if (createSchema) {
        await StayOnSchemaSql.createSchema(instance);
        await instance.execute(
          'PRAGMA user_version = ${StayOnSchemaSql.currentVersion};',
        );
      }
      return instance;
    } finally {
      _free(namePtr);
      _free(dbPtrOut.cast<Uint8>());
    }
  }

  static Pointer<Uint8> _allocUtf8(String value) {
    final Uint8List bytes = utf8.encode(value);
    final ptr = _malloc(bytes.length + 1);
    final view = ptr.asTypedList(bytes.length + 1);
    view.setRange(0, bytes.length, bytes);
    view[bytes.length] = 0;
    return ptr;
  }

  static String _readCString(Pointer<Uint8> ptr) {
    if (ptr == nullptr) return '';
    int len = 0;
    while (ptr[len] != 0) {
      len++;
    }
    return utf8.decode(ptr.asTypedList(len));
  }

  String _lastError() => _readCString(_errmsg(_db));

  List<Map<String, Object?>> _runSqlSync(
    String sql, [
    List<Object?> arguments = const [],
  ]) {
    final sqlPtr = _allocUtf8(sql);
    final stmtPtrOut = _malloc(sizeOf<Pointer<Void>>()).cast<Pointer<Void>>();
    final List<Pointer<Uint8>> tempAllocs = [sqlPtr];
    try {
      final prepRc = _prepareV2(_db, sqlPtr, -1, stmtPtrOut, nullptr);
      final stmt = stmtPtrOut.value;
      if (prepRc != _sqliteOk || stmt == nullptr) {
        throw SqliteException(prepRc, _lastError());
      }
      try {
        for (int i = 0; i < arguments.length; i++) {
          final arg = arguments[i];
          final idx = i + 1;
          int bindRc;
          if (arg == null) {
            bindRc = _bindNull(stmt, idx);
          } else if (arg is int) {
            bindRc = _bindInt64(stmt, idx, arg);
          } else if (arg is num) {
            bindRc = _bindDouble(stmt, idx, arg.toDouble());
          } else if (arg is String) {
            final argPtr = _allocUtf8(arg);
            tempAllocs.add(argPtr);
            bindRc = _bindText(stmt, idx, argPtr, -1, _sqliteTransient);
          } else {
            throw ArgumentError(
              'Unsupported SQLite parameter type: ${arg.runtimeType}',
            );
          }
          if (bindRc != _sqliteOk) {
            throw SqliteException(bindRc, _lastError());
          }
        }

        final results = <Map<String, Object?>>[];
        final numCols = _colCount(stmt);
        while (true) {
          final stepRc = _step(stmt);
          if (stepRc == _sqliteRow) {
            final row = <String, Object?>{};
            for (int c = 0; c < numCols; c++) {
              final name = _readCString(_colName(stmt, c));
              final type = _colType(stmt, c);
              row[name] = switch (type) {
                _sqliteInteger => _colInt64(stmt, c),
                _sqliteFloat => _colDouble(stmt, c),
                _sqliteText => _readCString(_colText(stmt, c)),
                _sqliteNull => null,
                _ => _readCString(_colText(stmt, c)),
              };
            }
            results.add(row);
          } else if (stepRc == _sqliteDone) {
            break;
          } else {
            throw SqliteException(stepRc, _lastError());
          }
        }
        return results;
      } finally {
        _finalize(stmt);
      }
    } finally {
      for (final ptr in tempAllocs) {
        _free(ptr);
      }
      _free(stmtPtrOut.cast<Uint8>());
    }
  }

  @override
  Future<void> execute(String sql, [List<Object?> arguments = const []]) async {
    _runSqlSync(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?> arguments = const [],
  ]) async {
    return _runSqlSync(sql, arguments);
  }

  @override
  Future<int> rawInsert(
    String sql, [
    List<Object?> arguments = const [],
  ]) async {
    _runSqlSync(sql, arguments);
    return _lastRowId(_db);
  }

  @override
  Future<int> rawUpdate(
    String sql, [
    List<Object?> arguments = const [],
  ]) async {
    _runSqlSync(sql, arguments);
    return _changes(_db);
  }

  @override
  Future<int> rawDelete(
    String sql, [
    List<Object?> arguments = const [],
  ]) async {
    _runSqlSync(sql, arguments);
    return _changes(_db);
  }

  @override
  Future<T> runInTransaction<T>(
    Future<T> Function(StayOnSqlExecutor txn) action, {
    bool immediate = false,
  }) async {
    await execute(immediate ? 'BEGIN IMMEDIATE;' : 'BEGIN TRANSACTION;');
    try {
      final result = await action(this);
      await execute('COMMIT;');
      return result;
    } catch (_) {
      await execute('ROLLBACK;');
      rethrow;
    }
  }

  @override
  Future<int> getUserVersion() async {
    final rows = await rawQuery('PRAGMA user_version;');
    if (rows.isEmpty) return 0;
    return (rows.first.values.first as int?) ?? 0;
  }

  @override
  Future<void> close() async {
    _close(_db);
  }
}
