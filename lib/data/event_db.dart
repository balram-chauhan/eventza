import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/invite_event.dart';

/// Local-only SQLite storage. No server, no sync.
class EventDb {
  Database? _db;

  Future<Database> get _database async => _db ??= await openDatabase(
    p.join(await getDatabasesPath(), 'eventza.db'),
    version: 1,
    onCreate: (db, _) => db.execute('''
          CREATE TABLE events (
            id TEXT PRIMARY KEY,
            event_name TEXT NOT NULL,
            date TEXT NOT NULL,
            time TEXT,
            venue TEXT NOT NULL,
            address TEXT,
            source_image TEXT,
            reminder_lead TEXT NOT NULL
          )'''),
  );

  Future<List<InviteEvent>> all() async {
    final rows = await (await _database).query(
      'events',
      orderBy: 'date ASC, time ASC',
    );
    return rows.map(InviteEvent.fromMap).toList();
  }

  Future<void> upsert(InviteEvent e) async => (await _database).insert(
    'events',
    e.toMap(),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> delete(String id) async =>
      (await _database).delete('events', where: 'id = ?', whereArgs: [id]);
}
