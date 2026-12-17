import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../../domain/entities/benchmark_record.dart';
import '../../domain/entities/processing_job.dart';
import '../../domain/entities/project.dart';
import '../../domain/entities/server_config.dart';
import '../../domain/entities/subtitle_cue.dart';

class AppDatabase {
  static final AppDatabase _instance = AppDatabase._internal();
  factory AppDatabase() => _instance;
  AppDatabase._internal();

  Database? _db;
  String? _overrideDbPathForTest;

  @visibleForTesting
  Future<void> useCustomPathForTest(String? dbPath) async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
    _overrideDbPathForTest = dbPath;
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<void> _safeAlter(Database db, String sql) async {
    try {
      await db.execute(sql);
    } catch (_) {
      // Column or index may already exist on partial upgrade
    }
  }

  Future<Database> _initDb() async {
    final String dbPath;
    if (_overrideDbPathForTest != null) {
      dbPath = _overrideDbPathForTest!;
    } else {
      final docsDir = await getApplicationDocumentsDirectory();
      dbPath = p.join(docsDir.path, 'ai_subtitle_studio.db');
    }

    return await openDatabase(
      dbPath,
      version: 6,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.rawQuery('PRAGMA journal_mode = WAL');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _safeAlter(db, "ALTER TABLE projects ADD COLUMN selected_model TEXT DEFAULT 'base'");
          await _safeAlter(db, "ALTER TABLE processing_jobs ADD COLUMN selected_model TEXT DEFAULT 'base'");
        }
        if (oldVersion < 3) {
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN elapsed_seconds INTEGER');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN eta_seconds INTEGER');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN audio_duration_seconds INTEGER');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN current_chunk INTEGER');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN total_chunks INTEGER');
        }
        if (oldVersion < 4) {
          await _safeAlter(db, "ALTER TABLE projects ADD COLUMN execution_mode TEXT DEFAULT 'local'");
          await _safeAlter(db, "ALTER TABLE projects ADD COLUMN output_mode TEXT DEFAULT 'translatedOnly'");

          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN priority INTEGER DEFAULT 100');
          await _safeAlter(db, "ALTER TABLE processing_jobs ADD COLUMN execution_mode TEXT DEFAULT 'local'");
          await _safeAlter(db, "ALTER TABLE processing_jobs ADD COLUMN performance_profile TEXT DEFAULT 'balanced'");
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN rtf REAL');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN paused_at_chunk INTEGER');

          await _createV4Tables(db);
        }
        if (oldVersion < 5) {
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN remote_job_id TEXT');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN remote_server_id TEXT');
          await _safeAlter(db, 'ALTER TABLE processing_jobs ADD COLUMN upload_progress REAL');
          await _createV5Tables(db);
        }
        if (oldVersion < 6) {
          await _createV6TablesAndIndexes(db);
        }
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            media_path TEXT,
            audio_path TEXT,
            subtitle_file_path TEXT,
            source_language TEXT NOT NULL,
            target_language TEXT,
            cue_count INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER,
            selected_model TEXT DEFAULT 'base',
            status TEXT NOT NULL,
            execution_mode TEXT DEFAULT 'local',
            output_mode TEXT DEFAULT 'translatedOnly'
          )
        ''');

        await db.execute('''
          CREATE TABLE subtitle_cues (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id TEXT NOT NULL,
            cue_index INTEGER NOT NULL,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL,
            text TEXT NOT NULL,
            original_text TEXT,
            speaker TEXT,
            custom_style TEXT,
            FOREIGN KEY (project_id) REFERENCES projects(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_cues_project_order ON subtitle_cues(project_id, cue_index, start_ms)
        ''');

        await db.execute('''
          CREATE TABLE model_installations (
            id TEXT PRIMARY KEY,
            display_name TEXT NOT NULL,
            file_name TEXT NOT NULL,
            local_path TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            sha256 TEXT,
            installed_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE processing_jobs (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            title TEXT NOT NULL,
            stage TEXT NOT NULL,
            progress REAL NOT NULL DEFAULT 0.0,
            current_step TEXT,
            error_details TEXT,
            created_at TEXT NOT NULL,
            completed_at TEXT,
            retry_count INTEGER NOT NULL DEFAULT 0,
            input_path TEXT,
            output_path TEXT,
            settings TEXT,
            selected_model TEXT DEFAULT 'base',
            elapsed_seconds INTEGER,
            eta_seconds INTEGER,
            audio_duration_seconds INTEGER,
            current_chunk INTEGER,
            total_chunks INTEGER,
            priority INTEGER DEFAULT 100,
            execution_mode TEXT DEFAULT 'local',
            performance_profile TEXT DEFAULT 'balanced',
            rtf REAL,
            paused_at_chunk INTEGER,
            remote_job_id TEXT,
            remote_server_id TEXT,
            upload_progress REAL
          )
        ''');

        await db.execute('''
          CREATE TABLE language_pack_installations (
            id TEXT PRIMARY KEY,
            source_lang TEXT NOT NULL,
            target_lang TEXT NOT NULL,
            display_name TEXT NOT NULL,
            local_path TEXT NOT NULL,
            installed_at TEXT NOT NULL
          )
        ''');

        await _createV4Tables(db);
        await _createV5Tables(db);
        await _createV6TablesAndIndexes(db);
      },
    );
  }

  Future<void> _createV4Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS server_configs (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        mode TEXT NOT NULL,
        api_format TEXT NOT NULL,
        base_url TEXT NOT NULL,
        port INTEGER,
        transcription_model_id TEXT NOT NULL,
        translation_model_id TEXT NOT NULL,
        timeout_seconds INTEGER NOT NULL DEFAULT 120,
        retry_count INTEGER NOT NULL DEFAULT 2,
        auth_header_name TEXT NOT NULL DEFAULT 'Authorization',
        is_active INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS processing_benchmarks (
        id TEXT PRIMARY KEY,
        job_id TEXT NOT NULL,
        model_id TEXT NOT NULL,
        backend TEXT NOT NULL,
        device_abi TEXT NOT NULL,
        audio_duration_ms INTEGER NOT NULL,
        load_time_ms INTEGER NOT NULL,
        process_time_ms INTEGER NOT NULL,
        rtf REAL NOT NULL,
        available_ram_mb INTEGER NOT NULL,
        threads INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS error_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL,
        level TEXT NOT NULL,
        message TEXT NOT NULL,
        details TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV5Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS granted_folders (
        uri TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        added_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS recent_media_items (
        uri TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        media_type TEXT NOT NULL,
        mime_type TEXT,
        size_bytes INTEGER,
        duration_ms INTEGER,
        width INTEGER,
        height INTEGER,
        folder_name TEXT,
        last_accessed_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS language_catalogue_cache (
        id TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        version TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV6TablesAndIndexes(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS translation_memory (
        cache_key TEXT PRIMARY KEY,
        source_lang TEXT NOT NULL,
        target_lang TEXT NOT NULL,
        source_text TEXT NOT NULL,
        translated_text TEXT NOT NULL,
        model_id TEXT NOT NULL,
        hit_count INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS terminology_glossary (
        id TEXT PRIMARY KEY,
        source_term TEXT NOT NULL,
        target_term TEXT NOT NULL,
        source_lang TEXT NOT NULL,
        target_lang TEXT NOT NULL,
        case_sensitive INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await _safeAlter(
      db,
      'CREATE INDEX IF NOT EXISTS idx_jobs_stage_priority ON processing_jobs(stage, priority, created_at)',
    );
    await _safeAlter(
      db,
      'CREATE INDEX IF NOT EXISTS idx_benchmarks_created ON processing_benchmarks(created_at DESC)',
    );
    await _safeAlter(
      db,
      'CREATE INDEX IF NOT EXISTS idx_tm_lang_pair ON translation_memory(source_lang, target_lang, updated_at DESC)',
    );
    await _safeAlter(
      db,
      'CREATE INDEX IF NOT EXISTS idx_glossary_lang_pair ON terminology_glossary(source_lang, target_lang)',
    );
  }

  // --- TRANSLATION MEMORY & TERMINOLOGY GLOSSARY ---
  Future<String?> getTranslationMemory({
    required String cacheKey,
  }) async {
    final db = await database;
    final rows = await db.query(
      'translation_memory',
      columns: ['translated_text'],
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    await db.rawUpdate(
      'UPDATE translation_memory SET hit_count = hit_count + 1, updated_at = ? WHERE cache_key = ?',
      [DateTime.now().toIso8601String(), cacheKey],
    );
    return rows.first['translated_text'] as String?;
  }

  Future<void> putTranslationMemory({
    required String cacheKey,
    required String sourceLang,
    required String targetLang,
    required String sourceText,
    required String translatedText,
    required String modelId,
  }) async {
    final db = await database;
    await db.insert(
      'translation_memory',
      {
        'cache_key': cacheKey,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'source_text': sourceText,
        'translated_text': translatedText,
        'model_id': modelId,
        'hit_count': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getTranslationMemoryCount() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) as cnt FROM translation_memory');
    return (res.first['cnt'] as int?) ?? 0;
  }

  Future<void> clearTranslationMemory() async {
    final db = await database;
    await db.delete('translation_memory');
  }

  Future<List<Map<String, dynamic>>> getGlossaryTerms({
    String? sourceLang,
    String? targetLang,
  }) async {
    final db = await database;
    if (sourceLang != null && targetLang != null) {
      return await db.query(
        'terminology_glossary',
        where: '(source_lang = ? OR source_lang = ?) AND (target_lang = ? OR target_lang = ?)',
        whereArgs: [sourceLang, '*', targetLang, '*'],
        orderBy: 'LENGTH(source_term) DESC',
      );
    }
    return await db.query('terminology_glossary', orderBy: 'created_at DESC');
  }

  Future<void> upsertGlossaryTerm({
    required String id,
    required String sourceTerm,
    required String targetTerm,
    required String sourceLang,
    required String targetLang,
    bool caseSensitive = false,
  }) async {
    final db = await database;
    await db.insert(
      'terminology_glossary',
      {
        'id': id,
        'source_term': sourceTerm,
        'target_term': targetTerm,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'case_sensitive': caseSensitive ? 1 : 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteGlossaryTerm(String id) async {
    final db = await database;
    await db.delete('terminology_glossary', where: 'id = ?', whereArgs: [id]);
  }

  // --- GRANTED FOLDERS & MEDIA LIBRARY ---
  Future<void> saveGrantedFolder(String uri, String displayName) async {
    final db = await database;
    await db.insert(
      'granted_folders',
      {
        'uri': uri,
        'display_name': displayName,
        'added_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getGrantedFolders() async {
    final db = await database;
    return await db.query('granted_folders', orderBy: 'added_at DESC');
  }

  Future<void> removeGrantedFolder(String uri) async {
    final db = await database;
    await db.delete('granted_folders', where: 'uri = ?', whereArgs: [uri]);
  }

  Future<void> recordRecentMediaItem(Map<String, dynamic> item) async {
    final db = await database;
    await db.insert(
      'recent_media_items',
      {
        'uri': item['uri'],
        'name': item['name'],
        'media_type': item['mediaType'] ?? 'video',
        'mime_type': item['mimeType'],
        'size_bytes': item['sizeBytes'] ?? 0,
        'duration_ms': item['durationMs'],
        'width': item['width'],
        'height': item['height'],
        'folder_name': item['folderName'],
        'last_accessed_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getRecentMediaItems({int limit = 40}) async {
    final db = await database;
    return await db.query('recent_media_items', orderBy: 'last_accessed_at DESC', limit: limit);
  }

  Future<void> saveLanguageCatalogueCache(String id, String payloadJson, String version) async {
    final db = await database;
    await db.insert(
      'language_catalogue_cache',
      {
        'id': id,
        'payload_json': payloadJson,
        'version': version,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getLanguageCatalogueCache(String id) async {
    final db = await database;
    final rows = await db.query('language_catalogue_cache', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  // --- PROJECTS ---
  Future<List<Project>> getAllProjects() async {
    final db = await database;
    final maps = await db.query('projects', orderBy: 'updated_at DESC');
    return maps.map((m) => Project.fromMap(m)).toList();
  }

  Future<Project?> getProject(String id) async {
    final db = await database;
    final maps = await db.query('projects', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Project.fromMap(maps.first);
  }

  Future<void> saveProject(Project project) async {
    final db = await database;
    final updated = await db.update(
      'projects',
      project.toMap(),
      where: 'id = ?',
      whereArgs: [project.id],
    );
    if (updated == 0) {
      await db.insert('projects', project.toMap());
    }
  }

  Future<void> deleteProject(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('processing_jobs', where: 'project_id = ?', whereArgs: [id]);
      await txn.delete('projects', where: 'id = ?', whereArgs: [id]);
    });
  }

  // --- SUBTITLE CUES ---
  Future<List<SubtitleCue>> getCuesForProject(String projectId) async {
    final db = await database;
    final maps = await db.query(
      'subtitle_cues',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'cue_index ASC, start_ms ASC',
    );
    return maps.map((m) => SubtitleCue.fromMap(m)).toList();
  }

  Future<void> replaceCuesForProject(String projectId, List<SubtitleCue> cues) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('subtitle_cues', where: 'project_id = ?', whereArgs: [projectId]);
      final batch = txn.batch();
      for (int i = 0; i < cues.length; i++) {
        final cue = cues[i].copyWith(cueIndex: i + 1, projectId: projectId);
        final map = cue.toMap()..remove('id');
        batch.insert('subtitle_cues', map);
      }
      await batch.commit(noResult: true);
      await txn.update(
        'projects',
        {
          'cue_count': cues.length,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
    });
  }

  Future<void> appendCuesForProject(String projectId, List<SubtitleCue> newCues) async {
    if (newCues.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final existingCountMap = await txn.rawQuery(
        'SELECT COUNT(*) as cnt FROM subtitle_cues WHERE project_id = ?',
        [projectId],
      );
      int startingIndex = (existingCountMap.first['cnt'] as int? ?? 0) + 1;

      final batch = txn.batch();
      for (int i = 0; i < newCues.length; i++) {
        final cue = newCues[i].copyWith(
          cueIndex: startingIndex + i,
          projectId: projectId,
        );
        final map = cue.toMap()..remove('id');
        batch.insert('subtitle_cues', map);
      }
      await batch.commit(noResult: true);

      await txn.update(
        'projects',
        {
          'cue_count': startingIndex + newCues.length - 1,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [projectId],
      );
    });
  }

  Future<int> insertCue(SubtitleCue cue) async {
    final db = await database;
    return await db.insert('subtitle_cues', cue.toMap());
  }

  Future<void> updateCue(SubtitleCue cue) async {
    final db = await database;
    await db.update('subtitle_cues', cue.toMap(), where: 'id = ?', whereArgs: [cue.id]);
  }

  Future<void> deleteCue(int id) async {
    final db = await database;
    await db.delete('subtitle_cues', where: 'id = ?', whereArgs: [id]);
  }

  // --- PROCESSING JOBS ---
  Future<List<ProcessingJob>> getAllJobs() async {
    final db = await database;
    final maps = await db.query(
      'processing_jobs',
      orderBy: 'priority ASC, created_at DESC',
    );
    return maps.map((m) => ProcessingJob.fromMap(m)).toList();
  }

  Future<ProcessingJob?> getJob(String id) async {
    final db = await database;
    final maps = await db.query('processing_jobs', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return ProcessingJob.fromMap(maps.first);
  }

  Future<bool> hasActiveJobForInput(String inputPath) async {
    final db = await database;
    final maps = await db.query(
      'processing_jobs',
      where: 'input_path = ? AND stage IN (?, ?, ?, ?, ?, ?)',
      whereArgs: [
        inputPath,
        'queued',
        'preparing',
        'extractingAudio',
        'transcribing',
        'translating',
        'formatting',
      ],
      limit: 1,
    );
    return maps.isNotEmpty;
  }

  Future<void> saveJob(ProcessingJob job) async {
    final db = await database;
    final updated = await db.update(
      'processing_jobs',
      job.toMap(),
      where: 'id = ?',
      whereArgs: [job.id],
    );
    if (updated == 0) {
      await db.insert('processing_jobs', job.toMap());
    }
  }

  Future<void> updateJobPriority(String id, int priority) async {
    final db = await database;
    await db.update(
      'processing_jobs',
      {'priority': priority},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteJob(String id) async {
    final db = await database;
    await db.delete('processing_jobs', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteJobsBatch(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final id in ids) {
        batch.delete('processing_jobs', where: 'id = ?', whereArgs: [id]);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> clearCompletedJobs() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'processing_jobs',
        where: 'stage IN (?, ?, ?)',
        whereArgs: ['completed', 'failed', 'cancelled'],
      );
    });
  }

  Future<void> removeFailedJobs() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'processing_jobs',
        where: 'stage IN (?, ?)',
        whereArgs: ['failed', 'cancelled'],
      );
    });
  }

  // --- MODEL INSTALLATIONS ---
  Future<List<Map<String, dynamic>>> getInstalledModels() async {
    final db = await database;
    return await db.query('model_installations');
  }

  Future<void> recordModelInstallation({
    required String id,
    required String displayName,
    required String fileName,
    required String localPath,
    required int sizeBytes,
    String? sha256,
  }) async {
    final db = await database;
    await db.insert(
      'model_installations',
      {
        'id': id,
        'display_name': displayName,
        'file_name': fileName,
        'local_path': localPath,
        'size_bytes': sizeBytes,
        'sha256': sha256,
        'installed_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeModelInstallation(String id) async {
    final db = await database;
    await db.delete('model_installations', where: 'id = ?', whereArgs: [id]);
  }

  // --- LANGUAGE PACK INSTALLATIONS ---
  Future<List<Map<String, dynamic>>> getInstalledLanguagePacks() async {
    final db = await database;
    return await db.query('language_pack_installations');
  }

  Future<void> recordLanguagePackInstallation({
    required String id,
    required String sourceLang,
    required String targetLang,
    required String displayName,
    required String localPath,
  }) async {
    final db = await database;
    await db.insert(
      'language_pack_installations',
      {
        'id': id,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'display_name': displayName,
        'local_path': localPath,
        'installed_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeLanguagePackInstallation(String id) async {
    final db = await database;
    await db.delete('language_pack_installations', where: 'id = ?', whereArgs: [id]);
  }

  // --- SERVER CONFIGS ---
  Future<List<AiServerConfig>> getServerConfigs() async {
    final db = await database;
    final maps = await db.query('server_configs', orderBy: 'is_active DESC, updated_at DESC');
    return maps.map((m) => AiServerConfig.fromMap(m)).toList();
  }

  Future<AiServerConfig?> getActiveServerConfig() async {
    final db = await database;
    final maps = await db.query('server_configs', where: 'is_active = 1', limit: 1);
    if (maps.isEmpty) return null;
    return AiServerConfig.fromMap(maps.first);
  }

  Future<void> saveServerConfig(AiServerConfig config) async {
    final db = await database;
    await db.transaction((txn) async {
      if (config.isActive) {
        await txn.update('server_configs', {'is_active': 0});
      }
      final updated = await txn.update(
        'server_configs',
        config.toMap(),
        where: 'id = ?',
        whereArgs: [config.id],
      );
      if (updated == 0) {
        await txn.insert('server_configs', config.toMap());
      }
    });
  }

  Future<void> setActiveServerConfig(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('server_configs', {'is_active': 0});
      await txn.update('server_configs', {'is_active': 1}, where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> deleteServerConfig(String id) async {
    final db = await database;
    await db.delete('server_configs', where: 'id = ?', whereArgs: [id]);
  }

  // --- BENCHMARKS ---
  Future<void> recordBenchmark(ProcessingBenchmark record) async {
    final db = await database;
    await db.insert('processing_benchmarks', record.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<ProcessingBenchmark>> getRecentBenchmarks({int limit = 30}) async {
    final db = await database;
    final maps = await db.query('processing_benchmarks', orderBy: 'created_at DESC', limit: limit);
    return maps.map((m) => ProcessingBenchmark.fromMap(m)).toList();
  }

  // --- ERROR LOGS ---
  Future<void> logError({
    required String source,
    String level = 'ERROR',
    required String message,
    String? details,
  }) async {
    try {
      final db = await database;
      await db.insert('error_logs', {
        'source': source,
        'level': level,
        'message': message,
        'details': details,
        'created_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> getErrorLogs({int limit = 50}) async {
    final db = await database;
    return await db.query('error_logs', orderBy: 'id DESC', limit: limit);
  }

  Future<void> clearErrorLogs() async {
    final db = await database;
    await db.delete('error_logs');
  }
}
