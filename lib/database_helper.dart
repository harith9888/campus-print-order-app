import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  Future<Database> openDB() async {
    final databasePath = join(
      await getDatabasesPath(),
      'registration.db',
    );

    return openDatabase(
      databasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            email TEXT NOT NULL,
            username TEXT NOT NULL UNIQUE,
            password TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<int> registerUser({
    required String name,
    required String email,
    required String username,
    required String password,
  }) async {
    final db = await openDB();

    return db.insert('users', {
      'name': name,
      'email': email,
      'username': username,
      'password': password,
    });
  }
}