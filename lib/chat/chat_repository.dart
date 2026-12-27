import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'chat_models.dart';

abstract class ChatRepository {
  Future<void> init();
  Future<List<Conversation>> listConversations({String query = ''});
  Future<List<ChatMessage>> getMessages(String conversationId);
  Future<Conversation> createConversation({required String id, required String title});
  Future<void> renameConversation(String id, String title);
  Future<void> deleteConversation(String id);
  Future<void> upsertMessage(ChatMessage message);
  Future<void> deleteMessage(String id);
  Future<void> deleteAllData();
  Future<void> close();
}

/// Minimal Drift database using raw parameterized SQL so we avoid build_runner
/// code generation while still using SQLite via Drift.
class _ZephyrDriftDatabase extends GeneratedDatabase {
  _ZephyrDriftDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
}

class DriftChatRepository implements ChatRepository {
  _ZephyrDriftDatabase? _db;

  @override
  Future<void> init() async {
    if (_db != null) return;
    final dir = await getApplicationSupportDirectory();
    final dbDir = Directory(p.join(dir.path, 'Zephyr'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }
    final file = File(p.join(dbDir.path, 'zephyr_chat.sqlite'));
    final executor = NativeDatabase.createInBackground(file);
    final db = _ZephyrDriftDatabase(executor);
    await db.customStatement('PRAGMA foreign_keys = ON;');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    await db.customStatement('''
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
      );
    ''');
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversation_id, created_at);',
    );
    _db = db;
  }

  _ZephyrDriftDatabase get _database {
    final db = _db;
    if (db == null) {
      throw StateError('DriftChatRepository.init() must be called before use.');
    }
    return db;
  }

  @override
  Future<List<Conversation>> listConversations({String query = ''}) async {
    final trimmed = query.trim();
    final rows = trimmed.isEmpty
        ? await _database.customSelect(
            'SELECT id, title, created_at, updated_at FROM conversations ORDER BY updated_at DESC;',
          ).get()
        : await _database.customSelect(
            '''
            SELECT DISTINCT c.id, c.title, c.created_at, c.updated_at
            FROM conversations c
            LEFT JOIN messages m ON m.conversation_id = c.id
            WHERE LOWER(c.title) LIKE LOWER(?) OR LOWER(m.content) LIKE LOWER(?)
            ORDER BY c.updated_at DESC;
            ''',
            variables: [
              Variable.withString('%$trimmed%'),
              Variable.withString('%$trimmed%'),
            ],
          ).get();

    return rows
        .map(
          (row) => Conversation(
            id: row.read<String>('id'),
            title: row.read<String>('title'),
            createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('updated_at')),
          ),
        )
        .toList();
  }

  @override
  Future<List<ChatMessage>> getMessages(String conversationId) async {
    final rows = await _database.customSelect(
      '''
      SELECT id, conversation_id, role, content, created_at
      FROM messages
      WHERE conversation_id = ?
      ORDER BY created_at ASC;
      ''',
      variables: [Variable.withString(conversationId)],
    ).get();

    return rows
        .map(
          (row) => ChatMessage(
            id: row.read<String>('id'),
            conversationId: row.read<String>('conversation_id'),
            role: MessageRole.fromDbValue(row.read<String>('role')),
            content: row.read<String>('content'),
            createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
          ),
        )
        .toList();
  }

  @override
  Future<Conversation> createConversation({
    required String id,
    required String title,
  }) async {
    final now = DateTime.now();
    await _database.customStatement(
      '''
      INSERT INTO conversations (id, title, created_at, updated_at)
      VALUES (?, ?, ?, ?);
      ''',
      [id, title, now.millisecondsSinceEpoch, now.millisecondsSinceEpoch],
    );
    return Conversation(id: id, title: title, createdAt: now, updatedAt: now);
  }

  @override
  Future<void> renameConversation(String id, String title) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _database.customStatement(
      'UPDATE conversations SET title = ?, updated_at = ? WHERE id = ?;',
      [title, now, id],
    );
  }

  @override
  Future<void> deleteConversation(String id) async {
    await _database.customStatement(
      'DELETE FROM conversations WHERE id = ?;',
      [id],
    );
  }

  @override
  Future<void> upsertMessage(ChatMessage message) async {
    await _database.customStatement(
      '''
      INSERT OR REPLACE INTO messages (id, conversation_id, role, content, created_at)
      VALUES (?, ?, ?, ?, ?);
      ''',
      [
        message.id,
        message.conversationId,
        message.role.dbValue,
        message.content,
        message.createdAt.millisecondsSinceEpoch,
      ],
    );
    await _database.customStatement(
      'UPDATE conversations SET updated_at = ? WHERE id = ?;',
      [message.createdAt.millisecondsSinceEpoch, message.conversationId],
    );
  }

  @override
  Future<void> deleteMessage(String id) async {
    await _database.customStatement(
      'DELETE FROM messages WHERE id = ?;',
      [id],
    );
  }

  @override
  Future<void> deleteAllData() async {
    await _database.customStatement('DELETE FROM messages;');
    await _database.customStatement('DELETE FROM conversations;');
  }

  @override
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

class InMemoryChatRepository implements ChatRepository {
  final Map<String, Conversation> _conversations = {};
  final Map<String, List<ChatMessage>> _messages = {};

  @override
  Future<void> init() async {}

  @override
  Future<List<Conversation>> listConversations({String query = ''}) async {
    final trimmed = query.trim().toLowerCase();
    final list = _conversations.values.where((c) {
      if (trimmed.isEmpty) return true;
      if (c.title.toLowerCase().contains(trimmed)) return true;
      final msgs = _messages[c.id] ?? const [];
      return msgs.any((m) => m.content.toLowerCase().contains(trimmed));
    }).toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<List<ChatMessage>> getMessages(String conversationId) async {
    return List.of(_messages[conversationId] ?? const []);
  }

  @override
  Future<Conversation> createConversation({
    required String id,
    required String title,
  }) async {
    final now = DateTime.now();
    final conv = Conversation(id: id, title: title, createdAt: now, updatedAt: now);
    _conversations[id] = conv;
    _messages[id] = [];
    return conv;
  }

  @override
  Future<void> renameConversation(String id, String title) async {
    final existing = _conversations[id];
    if (existing != null) {
      _conversations[id] = existing.copyWith(title: title, updatedAt: DateTime.now());
    }
  }

  @override
  Future<void> deleteConversation(String id) async {
    _conversations.remove(id);
    _messages.remove(id);
  }

  @override
  Future<void> upsertMessage(ChatMessage message) async {
    final list = _messages.putIfAbsent(message.conversationId, () => []);
    final idx = list.indexWhere((m) => m.id == message.id);
    if (idx >= 0) {
      list[idx] = message;
    } else {
      list.add(message);
    }
    final conv = _conversations[message.conversationId];
    if (conv != null) {
      _conversations[message.conversationId] =
          conv.copyWith(updatedAt: message.createdAt);
    }
  }

  @override
  Future<void> deleteMessage(String id) async {
    for (final list in _messages.values) {
      list.removeWhere((m) => m.id == id);
    }
  }

  @override
  Future<void> deleteAllData() async {
    _conversations.clear();
    _messages.clear();
  }

  @override
  Future<void> close() async {}
}
