import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import '../models/daily_task_model.dart';
import '../models/maintenance_submission.dart';
import '../repositories/auth_repository.dart';
import '../services/storage_service.dart';
import '../services/location_service.dart';
import '../services/branch_service.dart';
import '../services/notification_service.dart';
import 'error_ticket_service.dart';
import '../../core/utils/web_bytes/web_bytes.dart';

class ClaimTaskResult {
  final bool success;
  final bool isTaken;
  final String? claimedBy;
  final String? message;

  const ClaimTaskResult({
    required this.success,
    this.isTaken = false,
    this.claimedBy,
    this.message,
  });

  bool get ok => success;

  static const ClaimTaskResult successful = ClaimTaskResult(success: true);
  static const ClaimTaskResult failed = ClaimTaskResult(success: false);
  static ClaimTaskResult taken(String name) {
    final clean = name.trim().isEmpty ? 'teknisi lain' : name.trim();
    return ClaimTaskResult(
      success: false,
      isTaken: true,
      claimedBy: clean,
      message: 'Tiket sudah diambil $clean',
    );
  }
}

class DailyTaskService {
  static const String _defaultBaseUrl = 'https://sxsjixnnlzhjinzcyhjb.supabase.co';
  static const String _defaultAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InN4c2ppeG5ubHpoamluemN5aGpiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODYwMDUwNjYsImV4cCI6MjEwMTU4MTA2Nn0.8syTnWhD9yC6SxzTY8K_UEyXKQ8GTlyuHTWYa8eoLTs';

  /// Realtime notifier untuk badge angka tugas pending teknisi aktif di Sidebar Drawer
  static final ValueNotifier<int> pendingCountNotifier = ValueNotifier<int>(0);

  static void updatePendingCount(int count) {
    if (pendingCountNotifier.value != count) {
      pendingCountNotifier.value = count;
    }
  }

  static Timer? _pollingTimer;
  static http.Client? _sseClient;
  static bool _isListening = false;
  static String? _activeListeningTeknisi;
  static final Set<String> _knownPendingTaskIds = <String>{};

  @visibleForTesting
  static void resetKnownPendingTaskIdsForTesting() {
    _knownPendingTaskIds.clear();
  }

  @visibleForTesting
  static Future<void> checkNewTasksForTesting(String teknisiNama) =>
      _checkNewTasks(teknisiNama);

  /// Memulai background listener & polling tugas teknisi (aktif saat teknisi login / standby)
  static void startRealtimeListener({required String teknisiNama}) {
    final cleanName = teknisiNama.trim();
    if (cleanName.isEmpty) return;

    if (_isListening && _activeListeningTeknisi == cleanName) {
      return;
    }

    stopRealtimeListener();
    _isListening = true;
    _activeListeningTeknisi = cleanName;

    debugPrint('[DailyTaskService] Memulai Realtime Poller & Sync untuk teknisi: $cleanName');

    // 1. Pengecekan awal instan
    _checkNewTasks(cleanName);

    // 2. Periodic Poller (setiap 25 detik) sebagai fallback yang andal
    _pollingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      _checkNewTasks(cleanName);
    });
  }

  static void stopRealtimeListener() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
    try {
      _sseClient?.close();
    } catch (_) {}
    _sseClient = null;
    _isListening = false;
    _activeListeningTeknisi = null;
    debugPrint('[DailyTaskService] Realtime Listener dihentikan.');
  }

  static Future<void> _checkNewTasks(String teknisiNama) async {
    try {
      final now = DateTime.now();
      final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final tasks = await getTasksForTeknisi(tanggal: todayStr, teknisiNama: teknisiNama);
      final pendingTasks = tasks.where((t) => !t.isCompleted).toList();

      updatePendingCount(pendingTasks.length);

      // Cek apakah ada task baru yang masuk
      final currentPendingIds = pendingTasks.map((t) => t.id).toSet();

      // Pastikan _knownPendingTaskIds tersinkronisasi dari SharedPreferences
      if (_knownPendingTaskIds.isEmpty) {
        _knownPendingTaskIds.addAll(StorageService.getKnownPendingTaskIds());
      }

      if (_knownPendingTaskIds.isEmpty) {
        // Init awal: catat task yang sudah ada agar tidak spam notif saat baru buka app
        _knownPendingTaskIds.addAll(currentPendingIds);
        await StorageService.saveKnownPendingTaskIds(_knownPendingTaskIds);
        if (pendingTasks.isNotEmpty) {
          NotificationService.instance.showDailyTasksNotification(tasks: tasks);
        }
      } else {
        // Cari task baru yang belum ada di memory maupun storage
        final newTasks = pendingTasks.where((t) => !_knownPendingTaskIds.contains(t.id)).toList();
        if (newTasks.isNotEmpty) {
          debugPrint('[DailyTaskService] Terdeteksi ${newTasks.length} tugas baru dari SPV!');
          for (final nt in newTasks) {
            _knownPendingTaskIds.add(nt.id);
            // Tembak alert instan dengan getar dan suara via channel prioritas
            NotificationService.instance.showNewTaskAlertNotification(
              judul: nt.judul,
              posName: nt.posName,
              deskripsi: nt.deskripsi,
            );
          }
          // Perbarui notifikasi grup daily tasks
          NotificationService.instance.showDailyTasksNotification(tasks: tasks, force: true);
        }
        _knownPendingTaskIds.addAll(currentPendingIds);
        await StorageService.saveKnownPendingTaskIds(_knownPendingTaskIds);
      }
    } catch (e) {
      debugPrint('[DailyTaskService] _checkNewTasks error: $e');
    }
  }

  static String get baseUrl {
    // Bersihkan key legacy pocketbase jika masih ada di local storage / shared preferences
    try {
      if (StorageService.getString('custom_pocketbase_url') != null) {
        StorageService.remove('custom_pocketbase_url');
      }
    } catch (_) {}

    final custom = StorageService.getString('custom_supabase_url');
    if (custom != null &&
        custom.isNotEmpty &&
        custom.startsWith('https://') &&
        !custom.contains('8090') &&
        !custom.contains('trakingduit')) {
      return custom;
    }
    return const String.fromEnvironment('SUPABASE_URL', defaultValue: _defaultBaseUrl);
  }

  static String get anonKey {
    final custom = StorageService.getString('custom_supabase_anon_key');
    if (custom != null && custom.isNotEmpty) return custom;
    return const String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: _defaultAnonKey);
  }

  static String? _authToken;
  static String? get authToken =>
      _authToken ?? StorageService.getString('sb_auth_token') ?? StorageService.getString('pb_auth_token');

  static void setAuthToken(String? token) {
    _authToken = token;
    if (token != null) {
      StorageService.setString('sb_auth_token', token);
    } else {
      StorageService.remove('sb_auth_token');
      StorageService.remove('pb_auth_token');
    }
  }

  static Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'apikey': anonKey,
    'Authorization': 'Bearer $anonKey',
  };

  static String? get sessionToken => AuthRepository.instance.sessionToken;

  static Future<void> handleUnauthorizedSession() =>
      AuthRepository.instance.handleUnauthorizedSession();

  static Map<String, String> get _functionHeaders {
    final token = sessionToken;
    return {
      ..._headers,
      if (token != null && token.isNotEmpty) 'x-app-session': token,
    };
  }

  static final RegExp _validTaskIdRegex = RegExp(r'^[A-Za-z0-9_-]{1,80}$');

  static Map<String, String> get _getHeaders => {
    'Accept': 'application/json',
    'apikey': anonKey,
    'Authorization': 'Bearer $anonKey',
  };

  static Map<String, String> get getHeaders => _getHeaders;

  static Future<http.Response> httpGet(Uri uri, {Map<String, String>? headers}) =>
      _get(uri, headers: headers);

  /// Klien HTTP palsu untuk unit test (pola sama dengan LocationService).
  @visibleForTesting
  static http.Client? clientOverride;

  static Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) =>
      clientOverride?.get(uri, headers: headers) ?? http.get(uri, headers: headers);

  static Future<http.Response> _post(Uri uri, {Map<String, String>? headers, Object? body}) =>
      clientOverride?.post(uri, headers: headers, body: body) ?? http.post(uri, headers: headers, body: body);

  static Future<http.Response> _patch(Uri uri, {Map<String, String>? headers, Object? body}) =>
      clientOverride?.patch(uri, headers: headers, body: body) ?? http.patch(uri, headers: headers, body: body);

  /// Tabel tugas harian dipisah per cabang supaya tugas KC Manado dan KC Bali
  /// tidak pernah duduk di satu tabel (`daily_tasks_manado` / `daily_tasks_bali`).
  static String get tasksTable => 'daily_tasks_$_branchSlug';

  /// Nama pendek cabang untuk nama tabel & kunci cache.
  static String get _branchSlug {
    switch (BranchService.instance.currentBranch) {
      case AppBranch.bali:
        return 'bali';
      case AppBranch.ho:
        return 'ho';
      case AppBranch.manado:
        return 'manado';
    }
  }

  /// Helper untuk mencocokkan nama teknisi secara presisi (case & whitespace-insensitive)
  static bool _matchesTechnician(String taskTech, String targetTech) {
    final cleanTarget = targetTech.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanTarget.isEmpty) return false;
    final tName = taskTech.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (tName.isEmpty) return false;
    return tName == cleanTarget;
  }

  /// Tugas ini milik/ikut dikerjakan [nama]? Pemilik ATAU teknisi tambahan.
  static bool isAssignedTo(DailyTaskModel task, String nama) {
    if (_matchesTechnician(task.teknisiNama, nama)) return true;
    for (final p in task.pesertaList) {
      if (_matchesTechnician(p, nama)) return true;
    }
    return false;
  }

  /// PostgREST OR-group yang memuat semua baris yang mungkin lolos [isAssignedTo].
  /// `peserta` berupa teks dipisah koma, jadi pola pada kolomnya cukup.
  static String _assignedOrGroup(String nama) {
    final cleaned = nama.replaceAll(RegExp(r'[,()*.:%\\]'), ' ').trim();
    final tokens = cleaned.split(RegExp(r'\s+')).where((p) => p.length >= 2).toSet();
    final needles = tokens.isEmpty ? <String>{cleaned} : tokens;
    final parts = <String>[];
    for (final n in needles) {
      if (n.isEmpty) continue;
      parts.add('teknisi_nama.ilike.*$n*');
      parts.add('peserta.ilike.*$n*');
    }
    return parts.join(',');
  }

  @visibleForTesting
  static String assignedOrGroupForTesting(String nama) => _assignedOrGroup(nama);

  /// Ambil daftar tugas harian untuk teknisi tertentu (semua tugas pending + tugas hari ini)
  static Future<List<DailyTaskModel>> getTasksForTeknisi({required String tanggal, required String teknisiNama}) async {
    List<DailyTaskModel> allTasks = [];
    bool serverSuccess = false;

    // Nama kosong: lewati server, langsung pakai cache offline.
    if (teknisiNama.trim().isNotEmpty) {
      try {
        // Tugas terbuka/serah terima punya jalur sendiri (getOpenHandoverTasks),
        // jadi query ini sengaja hanya mengambil tugas milik/ikuti teknisi ini.
        final uri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(
          queryParameters: {
            'and': '(or(status.eq.pending,tanggal.eq.$tanggal),or(and(kategori.eq.error,status.eq.pending),${_assignedOrGroup(teknisiNama)}))',
            'order': 'created_at.desc',
            'limit': '100',
          },
        );
        final res = await _get(uri, headers: _getHeaders).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final List items = decoded is List ? decoded : ((decoded as Map<String, dynamic>)['items'] as List? ?? []);
          allTasks = items.map((e) => DailyTaskModel.fromJson(e as Map<String, dynamic>)).toList();
          serverSuccess = true;
        } else {
          debugPrint('[DailyTaskService] getTasksForTeknisi failed: ${res.statusCode} ${res.body}');
        }
      } catch (e) {
        debugPrint('[DailyTaskService] getTasks error, fallback local: $e');
      }
    }

    final localCached = getCachedTasksLocally();

    if (!serverSuccess) {
      // Offline fallback: filter dari cache lokal berdasarkan penugasan atau daftar terbuka
      final offlineFiltered = localCached.where((t) {
        final isRelevantError = t.kategori == 'error' && !t.isCompleted && t.isOpenHandover;
        if (isRelevantError) return true;
        if (!isAssignedTo(t, teknisiNama)) return false;
        return !t.isCompleted || t.tanggal == tanggal;
      }).toList();
      offlineFiltered.sort((a, b) => b.id.compareTo(a.id));
      debugPrint(
        '[DailyTaskService] getTasksForTeknisi offline fallback: ${offlineFiltered.length} tugas untuk $teknisiNama',
      );
      return offlineFiltered;
    }

    final serverFiltered = allTasks.where((t) {
      if (t.kategori == 'error' && !t.isCompleted && t.isOpenHandover) return true;
      return isAssignedTo(t, teknisiNama);
    }).toList();
    final serverIds = serverFiltered.map((t) => t.id).toSet();
    final pendingLocal = localCached.where((t) {
      if (!t.id.startsWith('local_')) return false;
      if (serverIds.contains(t.id)) return false;
      final isRelevantError = t.kategori == 'error' && !t.isCompleted && t.isOpenHandover;
      if (!isAssignedTo(t, teknisiNama) && !isRelevantError) return false;
      return !t.isCompleted || t.tanggal == tanggal;
    }).toList();

    // Cross-check dengan local cache & maintenance submissions agar status 'completed' tidak ter-reset
    final localCompletedMap = {for (final t in localCached.where((e) => e.isCompleted)) t.id: t};
    final completedSubs = (StorageService.getMaintenanceSubmissions() ?? []).where((s) => s.isComplete).toList();
    final completionSyncs = <({String taskId, String jamSelesai, String catatan, List<String> photos})>[];

    final syncedList = [...serverFiltered, ...pendingLocal].map((task) {
      if (task.isCompleted) return task;
      if (localCompletedMap.containsKey(task.id)) {
        final loc = localCompletedMap[task.id]!;
        final jamLokal = task.jamSelesai ?? loc.jamSelesai;
        completionSyncs.add((
          taskId: task.id,
          jamSelesai: (jamLokal == null || jamLokal.isEmpty) ? _jamSekarang() : jamLokal,
          catatan: (loc.catatanTeknisi ?? '').trim(),
          photos: loc.fotoBuktiUrls.where((p) => !p.startsWith('http')).toList(),
        ));
        return task.copyWith(
          status: TaskStatus.completed,
          jamSelesai: jamLokal,
          catatanTeknisi: task.catatanTeknisi ?? loc.catatanTeknisi,
        );
      }
      final matchSub = completedSubs.where((s) => submissionMatchesTask(task, s)).firstOrNull;
      if (matchSub != null) {
        final timeStr = _jamDariSubmission(matchSub);
        final sopPhotos = _fotoDariSubmission(matchSub);
        completionSyncs.add((
          taskId: task.id,
          jamSelesai: timeStr,
          catatan: _catatanDariSubmission(matchSub),
          photos: sopPhotos,
        ));
        return task.copyWith(
          status: TaskStatus.completed,
          jamSelesai: task.jamSelesai ?? timeStr,
          catatanTeknisi: task.catatanTeknisi ?? _catatanDariSubmission(matchSub),
          fotoBuktiUrls: task.fotoBuktiUrls.isNotEmpty ? task.fotoBuktiUrls : sopPhotos,
        );
      }
      return task;
    }).toList();

    syncedList.sort((a, b) => b.id.compareTo(a.id));

    // Cache ke local storage untuk offline access di basement
    final otherTasks = localCached
        .where((t) => !isAssignedTo(t, teknisiNama) && !(t.kategori == 'error' && !t.isCompleted && t.isOpenHandover))
        .toList();
    await _cacheTasksLocally([...syncedList, ...otherTasks]);
    debugPrint(
      '[DailyTaskService] getTasksForTeknisi: loaded ${syncedList.length}/${allTasks.length} tasks for "$teknisiNama"',
    );

    await _pushTaskCompletionSyncs(completionSyncs);
    unawaited(flushPendingTaskCreationQueue());
    unawaited(flushPendingCompletions());
    return syncedList;
  }

  /// SPV: Ambil semua tugas hari ini dari seluruh teknisi (Online dengan Offline Cache Fallback).
  /// Termasuk tugas pending beberapa hari terakhir supaya pekerjaan yang diserahkan
  /// shift sebelumnya (serah terima) tetap terlihat di layar SPV.
  static Future<List<DailyTaskModel>> getAllTasksToday(String tanggal) async {
    List<DailyTaskModel> serverTasks = [];
    bool serverSuccess = false;

    final batasLanjutan = _tanggalBatasLanjutan(tanggal);

    try {
      final uri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(
        queryParameters: {
          'or': '(tanggal.eq.$tanggal,and(status.eq.pending,tanggal.gte.$batasLanjutan))',
          'order': 'created_at.desc',
          'limit': '200',
        },
      );
      final res = await http.get(uri, headers: _getHeaders).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final List items = decoded is List ? decoded : ((decoded as Map<String, dynamic>)['items'] as List? ?? []);
        serverTasks = items.map((e) => DailyTaskModel.fromJson(e as Map<String, dynamic>)).toList();
        serverSuccess = true;
      } else {
        debugPrint('[DailyTaskService] getAllTasksToday failed: ${res.statusCode} ${res.body}');
      }
    } catch (e) {
      debugPrint('[DailyTaskService] getAllTasksToday error: $e');
    }

    final localCached = getCachedTasksLocally();
    final localForDate = localCached.where((t) => t.tanggal == tanggal || !t.isCompleted).toList();

    if (!serverSuccess) {
      debugPrint('[DailyTaskService] getAllTasksToday fallback offline: ${localForDate.length} tugas di cache lokal');
      localForDate.sort((a, b) => b.id.compareTo(a.id));
      return localForDate;
    }

    // Jika server sukses: gabungkan dengan task lokal pending sync untuk tanggal ini
    final serverIds = serverTasks.map((t) => t.id).toSet();
    final pendingLocal = localForDate.where((t) => t.id.startsWith('local_') && !serverIds.contains(t.id)).toList();

    final localCompletedMap = {for (final t in localCached.where((e) => e.isCompleted)) t.id: t};
    final completedSubs = (StorageService.getMaintenanceSubmissions() ?? []).where((s) => s.isComplete).toList();
    final completionSyncs = <({String taskId, String jamSelesai, String catatan, List<String> photos})>[];

    final syncedList = [...serverTasks, ...pendingLocal].map((task) {
      if (task.isCompleted) return task;
      if (localCompletedMap.containsKey(task.id)) {
        final loc = localCompletedMap[task.id]!;
        final jamLokal = task.jamSelesai ?? loc.jamSelesai;
        completionSyncs.add((
          taskId: task.id,
          jamSelesai: (jamLokal == null || jamLokal.isEmpty) ? _jamSekarang() : jamLokal,
          catatan: (loc.catatanTeknisi ?? '').trim(),
          photos: loc.fotoBuktiUrls.where((p) => !p.startsWith('http')).toList(),
        ));
        return task.copyWith(
          status: TaskStatus.completed,
          jamSelesai: jamLokal,
          catatanTeknisi: task.catatanTeknisi ?? loc.catatanTeknisi,
        );
      }
      final matchSub = completedSubs.where((s) => submissionMatchesTask(task, s)).firstOrNull;
      if (matchSub != null) {
        final timeStr = _jamDariSubmission(matchSub);
        final sopPhotos = _fotoDariSubmission(matchSub);
        completionSyncs.add((
          taskId: task.id,
          jamSelesai: timeStr,
          catatan: _catatanDariSubmission(matchSub),
          photos: sopPhotos,
        ));
        return task.copyWith(
          status: TaskStatus.completed,
          jamSelesai: task.jamSelesai ?? timeStr,
          catatanTeknisi: task.catatanTeknisi ?? _catatanDariSubmission(matchSub),
          fotoBuktiUrls: task.fotoBuktiUrls.isNotEmpty ? task.fotoBuktiUrls : sopPhotos,
        );
      }
      return task;
    }).toList();

    syncedList.sort((a, b) => b.id.compareTo(a.id));

    // Simpan ke local cache (gabungkan dengan tanggal lainnya, tanpa id kembar)
    final keptIds = syncedList.map((t) => t.id).toSet();
    final otherDateTasks = localCached.where((t) => t.tanggal != tanggal && !keptIds.contains(t.id)).toList();
    await _cacheTasksLocally([...syncedList, ...otherDateTasks]);

    await _pushTaskCompletionSyncs(completionSyncs);
    unawaited(flushPendingTaskCreationQueue());
    unawaited(flushPendingCompletions());
    return syncedList;
  }

  /// Batas tanggal untuk menarik tugas pending lama (serah terima antar shift).
  static String _tanggalBatasLanjutan(String tanggal) {
    try {
      final d = DateTime.parse(tanggal).subtract(const Duration(days: 7));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    } catch (_) {
      return tanggal;
    }
  }

  /// Cari submission maintenance yang sedang berjalan (draft / in-progress) untuk sebuah DailyTask
  static MaintenanceSubmission? getOngoingMaintenance(
    DailyTaskModel task, {
    List<MaintenanceSubmission>? submissions,
    String? currentUserId,
    String? currentUserName,
  }) {
    if (task.isCompleted) return null;

    final all = submissions ?? StorageService.getMaintenanceSubmissions() ?? [];
    final drafts = all.where((s) => !s.isComplete).toList();
    if (drafts.isEmpty) return null;

    // Kriteria 1: Direct match taskId
    for (final s in drafts) {
      if (s.taskId != null && s.taskId == task.id) {
        return s;
      }
    }

    // Hanya cari match jika task memiliki templateId atau merupakan kategori maintenance
    final effectiveTplId = task.templateId;
    if (effectiveTplId == null || effectiveTplId.isEmpty) {
      if (task.kategori.toLowerCase() != 'maintenance') {
        return null;
      }
    }

    // Filter draft berdasarkan templateId jika task memilikinya
    final matchingTplDrafts = effectiveTplId != null && effectiveTplId.isNotEmpty
        ? drafts.where((s) => s.templateId == effectiveTplId).toList()
        : drafts;

    if (matchingTplDrafts.isEmpty) return null;

    // Kriteria 2: Cocok berdasarkan Lokasi (posId, posName, cabangName, atau posTag)
    final taskPos = task.posTag.trim().toLowerCase();
    final taskName = task.posName.trim().toLowerCase();
    final taskJudul = task.judul.trim().toLowerCase();

    // Coba resolve PosLocation dari kata kunci task (SPV keyword)
    final taskLoc =
        LocationService.findPosByTagOrName(taskPos) ??
        LocationService.findPosByTagOrName(taskName) ??
        LocationService.findPosByTagOrName(taskJudul);

    for (final s in matchingTplDrafts) {
      final sPos = s.posName.trim().toLowerCase();
      final sId = s.posId.trim().toLowerCase();
      final sCabang = s.cabangName.trim().toLowerCase();

      bool match = false;
      if (taskLoc != null) {
        final locId = taskLoc.posId.toLowerCase();
        final locTag = taskLoc.locationTag.toLowerCase();
        final locName = taskLoc.posName.toLowerCase();
        if (sId == locId ||
            sId.contains(locTag) ||
            sPos == locName ||
            sPos.contains(locName) ||
            locName.contains(sPos)) {
          match = true;
        }
      }
      if (taskPos.isNotEmpty &&
          (sId == taskPos || sId.contains(taskPos) || sPos.contains(taskPos) || taskPos.contains(sPos))) {
        match = true;
      }
      if (taskName.isNotEmpty &&
          (sPos.contains(taskName) ||
              taskName.contains(sPos) ||
              sCabang.contains(taskName) ||
              sId.contains(taskName))) {
        match = true;
      }
      if (taskJudul.isNotEmpty && (taskJudul.contains(sPos) || (sId.isNotEmpty && taskJudul.contains(sId)))) {
        match = true;
      }

      if (match) {
        return s;
      }
    }

    // Kriteria 3: Jika teknisi yang sama memiliki draft untuk template ini
    final uId = currentUserId ?? StorageService.getString('user_id');
    final uName = (currentUserName ?? StorageService.getLastTechnicianName()).trim().toLowerCase();

    final userDrafts = matchingTplDrafts.where((s) {
      if (uId != null && uId.isNotEmpty && s.userId == uId) return true;
      if (uName.isNotEmpty && s.userName.trim().toLowerCase() == uName) return true;
      return false;
    }).toList();

    if (userDrafts.length == 1) {
      return userDrafts.first;
    } else if (userDrafts.length > 1) {
      userDrafts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return userDrafts.first;
    }

    // Kriteria 4: Jika hanya ada 1 draft aktif untuk template tersebut
    if (matchingTplDrafts.length == 1) {
      return matchingTplDrafts.first;
    }

    return null;
  }

  /// Kunci unik tugas: satu tugas identik (tanggal + teknisi + judul + pos) cukup satu baris.
  static DailyTaskModel? _findCachedDuplicate({
    required String tanggal,
    required String teknisiNama,
    required String judul,
    required String posTag,
  }) {
    for (final t in getCachedTasksLocally()) {
      if (t.tanggal == tanggal && t.teknisiNama == teknisiNama && t.judul == judul && t.posTag == posTag) {
        return t;
      }
    }
    return null;
  }

  /// Cek duplikat di server (jaring kedua saat cache lokal belum sinkron / beda device).
  static Future<DailyTaskModel?> _findServerDuplicate({
    required String tanggal,
    required String teknisiNama,
    required String judul,
    required String posTag,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(
        queryParameters: {
          'tanggal': 'eq.$tanggal',
          'teknisi_nama': 'eq.$teknisiNama',
          'judul': 'eq.$judul',
          'pos_tag': 'eq.$posTag',
          'order': 'created_at.desc',
          'limit': '1',
        },
      );
      final res = await _get(uri, headers: _getHeaders).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.isNotEmpty) {
        return DailyTaskModel.fromJson(decoded.first as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('[DailyTaskService] _findServerDuplicate error: $e');
    }
    return null;
  }

  /// SPV: Buat tugas baru untuk teknisi (Online dengan Offline & Local Cache Fallback)
  /// [peserta] diisi kalau tugas dikerjakan bareng (nama tambahan, dipisah koma).
  static Future<DailyTaskModel?> createTask({
    required String tanggal,
    required String teknisiNama,
    required String posName,
    required String posTag,
    required String judul,
    String deskripsi = '',
    String kategori = 'khusus',
    String? templateId,
    String peserta = '',
  }) async {
    final pesertaClean = peserta.trim();
    // shortcut: dedupe per (tanggal, teknisi, judul, pos) supaya klik dobel /
    // request timeout tidak melahirkan tugas kembar. Perlu penugasan ulang di
    // hari yang sama? Upgrade ke kunci yang menyertakan jam/urutan dispatch.
    final cachedDuplicate = _findCachedDuplicate(
      tanggal: tanggal,
      teknisiNama: teknisiNama,
      judul: judul,
      posTag: posTag,
    );
    if (cachedDuplicate != null) {
      debugPrint('[DailyTaskService] Tugas identik sudah ada (${cachedDuplicate.id}), tidak membuat dobel.');
      return cachedDuplicate;
    }

    final localId = 'local_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9000) + 1000}';
    final serverId = 'task_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9000) + 1000}';
    final payload = {
      'id': serverId,
      'tanggal': tanggal,
      'teknisi_nama': teknisiNama,
      'pos_name': posName,
      'pos_tag': posTag,
      'judul': judul,
      'deskripsi': deskripsi,
      'kategori': kategori,
      'template_id': templateId,
      'status': 'pending',
      // Hanya dikirim kalau ada, supaya instalasi lama (kolom belum ada) tetap jalan.
      if (pesertaClean.isNotEmpty) 'peserta': pesertaClean,
    };

    DailyTaskModel? resultTask;
    bool rejectedAsDuplicate = false;
    bool rejectedAuth = false;

    try {
      final uri = Uri.parse('$baseUrl/functions/v1/daily-tasks');
      final body = jsonEncode({
        'action': 'create',
        'task': payload,
      });
      final res = await _post(uri, headers: _functionHeaders, body: body)
          .timeout(const Duration(seconds: 7));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final decoded = jsonDecode(res.body);
        final Map<String, dynamic> map = (decoded is List && decoded.isNotEmpty)
            ? (decoded.first as Map<String, dynamic>)
            : (decoded as Map<String, dynamic>);
        resultTask = DailyTaskModel.fromJson(map);
        debugPrint('[DailyTaskService] Task sukses dibuat via daily-tasks: ${resultTask.id}');
      } else if (res.statusCode == 401) {
        rejectedAuth = true;
        final token = sessionToken;
        if (token != null && token.isNotEmpty) {
          unawaited(handleUnauthorizedSession());
        }
      } else if (res.statusCode == 403) {
        rejectedAuth = true;
      } else if (res.statusCode == 409) {
        // Unique index server menolak duplikat: pakai task yang sudah ada.
        rejectedAsDuplicate = true;
        resultTask = await _findServerDuplicate(
          tanggal: tanggal,
          teknisiNama: teknisiNama,
          judul: judul,
          posTag: posTag,
        );
        debugPrint('[DailyTaskService] Duplikat ditolak server (409). Pakai task lama: ${resultTask?.id}');
      } else {
        debugPrint('[DailyTaskService] daily-tasks HTTP status ${res.statusCode}. Menjalankan fallback offline.');
      }
    } catch (e) {
      debugPrint('[DailyTaskService] createTask error / timeout: $e. Menjalankan fallback offline.');
    }

    if (rejectedAuth) {
      return null;
    }

    if (resultTask == null && rejectedAsDuplicate) {
      // Server sudah punya tugas ini, hanya gagal dibaca ulang. Jangan bikin
      // salinan lokal, karena justru melahirkan tampilan kembar.
      debugPrint('[DailyTaskService] Duplikat terdeteksi tapi gagal dibaca ulang. Tidak membuat salinan lokal.');
      return null;
    }

    if (resultTask == null) {
      // Buat instance lokal jika server offline / unreachable
      resultTask = DailyTaskModel(
        id: localId,
        tanggal: tanggal,
        teknisiId: '',
        teknisiNama: teknisiNama,
        posName: posName,
        posTag: posTag,
        judul: judul,
        deskripsi: deskripsi,
        kategori: kategori,
        templateId: templateId,
        status: TaskStatus.pending,
        jamSelesai: null,
        fotoBuktiUrls: const [],
        catatanTeknisi: null,
        peserta: pesertaClean,
      );
      // Simpan ke antrean sinkronisasi offline (menggunakan localId)
      final offlinePayload = Map<String, dynamic>.from(payload)..['id'] = localId;
      await _enqueuePendingTaskCreation(offlinePayload, localId: localId);
    }

    // Selalu simpan ke local cache seketika
    try {
      await _upsertTaskToLocalCache(resultTask);
    } catch (e) {
      debugPrint('[DailyTaskService] _upsertTaskToLocalCache warning: $e');
    }

    // Kirim notifikasi Telegram (non-blocking)
    try {
      unawaited(
        sendTelegramTaskNotification(
          teknisiNama: teknisiNama,
          judul: judul,
          posName: posName,
          deskripsi: deskripsi,
          tanggal: tanggal,
        ),
      );
    } catch (_) {}

    if (resultTask.kategori == 'error') {
      try {
        unawaited(ErrorTicketService.syncSheetOpen(resultTask));
      } catch (e) {
        debugPrint('[DailyTaskService] syncSheetOpen error: $e');
      }
    }

    return resultTask;
  }

  static String _stampSekarang() {
    final n = DateTime.now();
    const bulan = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${n.day.toString().padLeft(2, '0')} ${bulan[n.month - 1]} '
        '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  /// Serah terima tugas yang belum selesai ke shift berikutnya.
  /// [keTeknisi] kosong = dilepas ke daftar terbuka (siapa pun boleh ambil).
  static Future<bool> transferTask({
    required DailyTaskModel task,
    required String keTeknisi,
    required String alasan,
    required String olehSiapa,
    bool requirePendingAndOwnerMatch = false,
  }) async {
    final tujuan = keTeknisi.trim();
    final entry = TaskHandover(
      dari: olehSiapa.trim().isEmpty ? task.teknisiNama : olehSiapa.trim(),
      ke: tujuan,
      alasan: alasan.trim().replaceAll('|', '/').replaceAll('\n', ' '),
      waktu: _stampSekarang(),
    );
    final logBaru = task.handoverList.map((e) => e.toLine()).toList()..add(entry.toLine());

    final updated = task.copyWith(
      teknisiNama: tujuan.isNotEmpty ? tujuan : task.teknisiNama,
      // Penerus mulai dari nol; kalau dilepas terbuka, pelaksana lama tetap tercatat.
      peserta: tujuan.isNotEmpty ? '' : task.peserta,
      serahTerima: logBaru.join('\n'),
      status: TaskStatus.pending,
    );

    if (task.id.startsWith('local_')) {
      await _upsertTaskToLocalCache(updated);
      return true;
    }

    try {
      if (requirePendingAndOwnerMatch) {
        final expectedOwner = task.teknisiNama.trim();
        final queryParams = <String, String>{
          'id': 'eq.${task.id}',
          'status': 'eq.pending',
          'teknisi_nama': 'eq.$expectedOwner',
        };
        final uri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(queryParameters: queryParams);
        final res = await _patch(
              uri,
              headers: {..._headers, 'Prefer': 'return=representation'},
              body: jsonEncode({
                'teknisi_nama': updated.teknisiNama,
                'peserta': updated.peserta,
                'serah_terima': updated.serahTerima,
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (res.statusCode == 200 || res.statusCode == 204) {
          if (res.body.trim().isNotEmpty) {
            final decoded = jsonDecode(res.body);
            if (decoded is List && decoded.isEmpty) {
              debugPrint('[DailyTaskService] Tugas sudah diambil teknisi lain (0 rows updated)');
              return false;
            }
          }
          await _upsertTaskToLocalCache(updated);
          return true;
        }
        debugPrint('[DailyTaskService] claimTask gagal: ${res.statusCode} ${res.body}');
        return false;
      }

      final uri = Uri.parse('$baseUrl/functions/v1/daily-tasks');
      final res = await _post(
            uri,
            headers: _functionHeaders,
            body: jsonEncode({
              'action': 'transfer',
              'id': task.id,
              'teknisi_nama': updated.teknisiNama,
              'peserta': updated.peserta,
              'serah_terima': updated.serahTerima,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 204) {
        await _upsertTaskToLocalCache(updated);
        return true;
      }
      if (res.statusCode == 401) {
        final token = sessionToken;
        if (token != null && token.isNotEmpty) {
          unawaited(handleUnauthorizedSession());
        }
      }
      debugPrint('[DailyTaskService] transferTask gagal: ${res.statusCode} ${res.body}');
      return false;
    } catch (e) {
      debugPrint('[DailyTaskService] transferTask error: $e');
      return false;
    }
  }

  /// Teknisi shift berikutnya mengambil tugas yang dilepas ke daftar terbuka.
  static Future<ClaimTaskResult> claimTask({
    required DailyTaskModel task,
    required String olehSiapa,
  }) async {
    final claimant = olehSiapa.trim();
    if (claimant.isEmpty) return ClaimTaskResult.failed;

    // Cek cache lokal: jika sudah diambil orang lain
    final localMatch = getCachedTasksLocally().where((t) => t.id == task.id).firstOrNull;
    if (localMatch != null &&
        localMatch.teknisiNama.trim().isNotEmpty &&
        localMatch.teknisiNama.trim() != task.teknisiNama.trim() &&
        localMatch.teknisiNama.trim() != claimant &&
        !localMatch.isOpenHandover) {
      return ClaimTaskResult.taken(localMatch.teknisiNama);
    }

    if (task.id.startsWith('local_')) {
      final ok = await transferTask(
        task: task,
        keTeknisi: claimant,
        alasan: 'Ambil tugas terbuka',
        olehSiapa: task.handoverDari ?? task.teknisiNama,
        requirePendingAndOwnerMatch: true,
      );
      return ok ? ClaimTaskResult.successful : ClaimTaskResult.failed;
    }

    // 1. Coba lewat daily-tasks edge function jika online
    try {
      final uri = Uri.parse('$baseUrl/functions/v1/daily-tasks');
      final res = await _post(
        uri,
        headers: _functionHeaders,
        body: jsonEncode({
          'action': 'claim',
          'id': task.id,
        }),
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final decoded = jsonDecode(res.body);
        final map = (decoded is Map<String, dynamic> && decoded['task'] is Map<String, dynamic>)
            ? (decoded['task'] as Map<String, dynamic>)
            : (decoded is Map<String, dynamic> ? decoded : null);
        if (map != null) {
          final updated = DailyTaskModel.fromJson(map);
          await _upsertTaskToLocalCache(updated);
        }
        return ClaimTaskResult.successful;
      }

      if (res.statusCode == 409) {
        final decoded = jsonDecode(res.body);
        final claimedBy = (decoded is Map<String, dynamic>)
            ? (decoded['claimed_by'] as String? ?? 'teknisi lain')
            : 'teknisi lain';
        return ClaimTaskResult.taken(claimedBy);
      }
    } catch (e) {
      debugPrint('[DailyTaskService] claimTask via edge function failed: $e. Fallback to direct patch.');
    }

    // 2. Direct PostgREST patch fallback dengan conditional filter
    final expectedOwner = task.teknisiNama.trim();
    final entry = TaskHandover(
      dari: task.handoverDari ?? expectedOwner,
      ke: claimant,
      alasan: 'Ambil tugas terbuka',
      waktu: _stampSekarang(),
    );
    final logBaru = task.handoverList.map((e) => e.toLine()).toList()..add(entry.toLine());
    final updated = task.copyWith(
      teknisiNama: claimant,
      peserta: '',
      serahTerima: logBaru.join('\n'),
      status: TaskStatus.pending,
    );

    try {
      final queryParams = <String, String>{
        'id': 'eq.${task.id}',
        'status': 'eq.pending',
        'teknisi_nama': 'eq.$expectedOwner',
      };
      final uri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(queryParameters: queryParams);
      final res = await _patch(
        uri,
        headers: {..._headers, 'Prefer': 'return=representation'},
        body: jsonEncode({
          'teknisi_nama': updated.teknisiNama,
          'peserta': updated.peserta,
          'serah_terima': updated.serahTerima,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }),
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 204) {
        if (res.body.trim().isNotEmpty) {
          final decoded = jsonDecode(res.body);
          if (decoded is List && decoded.isEmpty) {
            String currentOwner = 'teknisi lain';
            try {
              final checkUri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(
                queryParameters: {'id': 'eq.${task.id}', 'select': 'teknisi_nama'},
              );
              final checkRes = await _get(checkUri, headers: _getHeaders).timeout(const Duration(seconds: 5));
              if (checkRes.statusCode == 200) {
                final checkDecoded = jsonDecode(checkRes.body);
                if (checkDecoded is List && checkDecoded.isNotEmpty) {
                  currentOwner = checkDecoded.first['teknisi_nama'] as String? ?? 'teknisi lain';
                }
              }
            } catch (_) {}
            return ClaimTaskResult.taken(currentOwner);
          }
        }
        await _upsertTaskToLocalCache(updated);
        return ClaimTaskResult.successful;
      }
    } catch (e) {
      debugPrint('[DailyTaskService] claimTask patch error: $e');
    }

    return ClaimTaskResult.failed;
  }

  /// Hapus tugas harian dari Supabase + cache lokal (khusus SPV).
  /// Tugas yang sudah selesai ditolak supaya bukti foto & laporan tetap utuh.
  static Future<bool> deleteTask(DailyTaskModel task) async {
    if (task.isCompleted) return false;

    if (!task.id.startsWith('local_')) {
      try {
        final uri = Uri.parse('$baseUrl/functions/v1/daily-tasks');
        final res = await _post(
          uri,
          headers: _functionHeaders,
          body: jsonEncode({'action': 'delete', 'id': task.id}),
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode == 401) {
          final token = sessionToken;
          if (token != null && token.isNotEmpty) {
            unawaited(handleUnauthorizedSession());
          }
          return false;
        }
        if (res.statusCode != 200 && res.statusCode != 204) {
          debugPrint('[DailyTaskService] deleteTask gagal: ${res.statusCode} ${res.body}');
          return false;
        }
      } catch (e) {
        debugPrint('[DailyTaskService] deleteTask error: $e');
        return false;
      }
    }

    await _removePendingTaskCreation(task.id);
    await _removePendingCompletion(task.id);
    await _removeTaskFromLocalCache(task.id);
    return true;
  }

  static Future<void> _removeTaskFromLocalCache(String taskId) async {
    final current = getCachedTasksLocally()..removeWhere((t) => t.id == taskId);
    await _cacheTasksLocally(current);
    updatePendingCount(current.where((t) => !t.isCompleted).length);
    final known = StorageService.getKnownPendingTaskIds()..remove(taskId);
    await StorageService.saveKnownPendingTaskIds(known);
    _knownPendingTaskIds.remove(taskId);
  }

  static Future<void> _removePendingTaskCreation(String localId) async {
    try {
      await StorageService.init();
      final list = StorageService.getStringList(_kPendingTaskCreations) ?? [];
      final filtered = list.where((raw) {
        try {
          final item = jsonDecode(raw) as Map<String, dynamic>;
          return item['localId'] != localId;
        } catch (_) {
          return true;
        }
      }).toList();
      if (filtered.length != list.length) {
        await StorageService.setStringList(_kPendingTaskCreations, filtered);
      }
    } catch (_) {}
  }

  static Future<void> _removePendingCompletion(String taskId) async {
    final list = _pendingCompletions();
    final filtered = list.where((e) => e['taskId'] != taskId).toList();
    if (filtered.length != list.length) {
      await _savePendingCompletions(filtered);
    }
  }

  /// Tugas yang diserahkan tanpa penerus (daftar terbuka) di cabang aktif.
  /// [excludeTeknisi] dipakai supaya tugas yang sudah jadi milik teknisi ini tidak muncul lagi.
  /// Tugas pending dianggap terbuka untuk teknisi lain kalau:
  /// - teknisi sudah melepasnya lewat `Belum Selesai` (penerus kosong), atau
  /// - masih pending dan tanggalnya kemarin (ditinggal pulang tanpa diserahkan).
  /// Tugas pending hari ini yang masih dipegang teknisinya TIDAK dibuka, supaya
  /// tugas yang sudah dikhususkan ke orang lain tidak muncul di layar semua orang.
  static bool isTerbukaUntukShiftLain(DailyTaskModel task, {DateTime? sekarang}) {
    if (task.isCompleted) return false;
    if (task.isOpenHandover) return true;

    final now = sekarang ?? DateTime.now();
    final kemarin = now.subtract(const Duration(days: 1));
    final kemarinStr =
        '${kemarin.year}-${kemarin.month.toString().padLeft(2, '0')}-${kemarin.day.toString().padLeft(2, '0')}';
    return task.tanggal == kemarinStr;
  }

  static Future<List<DailyTaskModel>> getOpenHandoverTasks({String? excludeTeknisi}) async {
    List<DailyTaskModel> kandidat = [];

    try {
      final uri = Uri.parse(
        '$baseUrl/rest/v1/$tasksTable',
      ).replace(queryParameters: {'status': 'eq.pending', 'order': 'created_at.desc', 'limit': '100'});
      final res = await http.get(uri, headers: _getHeaders).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final List items = decoded is List ? decoded : ((decoded as Map<String, dynamic>)['items'] as List? ?? []);
        kandidat = items.map((e) => DailyTaskModel.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      debugPrint('[DailyTaskService] getOpenHandoverTasks error: $e');
    }

    if (kandidat.isEmpty) {
      kandidat = getCachedTasksLocally();
    }

    final posCabang = LocationService.getLocationsByBranch(BranchService.instance.currentBranch);
    return kandidat.where((t) {
      if (!isTerbukaUntukShiftLain(t)) return false;
      if (excludeTeknisi != null && excludeTeknisi.isNotEmpty && isAssignedTo(t, excludeTeknisi)) {
        return false;
      }
      return posCabang.any(
        (p) =>
            p.locationTag.toUpperCase() == t.posTag.toUpperCase() || p.posName.toLowerCase() == t.posName.toLowerCase(),
      );
    }).toList();
  }

  /// Format pesan Telegram notifikasi penugasan baru dari SPV
  static String formatTelegramTaskMessage({
    required String teknisiNama,
    required String judul,
    required String posName,
    String deskripsi = '',
    String? timeStr,
    String? tanggal,
  }) {
    final now = DateTime.now();
    final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final isTomorrowOrOther = tanggal != null && tanggal != todayKey;
    final dateBadge = isTomorrowOrOther ? ' [JADWAL: $tanggal]' : '';
    final time = timeStr ?? '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} WITA';
    final descLine = deskripsi.trim().isNotEmpty ? '\n📝 <b>Catatan:</b> ${deskripsi.trim()}' : '';
    final targetDateLine = isTomorrowOrOther ? '\n📅 <b>Target Tanggal:</b> $tanggal' : '';

    return '''🔔 <b>TUGAS BARU DARI SUPERVISOR$dateBadge</b>
━━━━━━━━━━━━━━━━━━
👤 <b>Teknisi:</b> $teknisiNama
📍 <b>Lokasi:</b> $posName
📋 <b>Tugas:</b> $judul$targetDateLine$descLine
⏰ <b>Waktu Dibuat:</b> $time

<i>Buka aplikasi PMAapp buat konfirmasi dan mulai kerjakan ya.</i>''';
  }

  /// Kirim notifikasi instan via Telegram bot (menggunakan tools/telegram_notify.sh atau Telegram Bot API)
  static Future<bool> sendTelegramTaskNotification({
    required String teknisiNama,
    required String judul,
    required String posName,
    String deskripsi = '',
    String? timeStr,
    String? tanggal,
  }) async {
    try {
      final message = formatTelegramTaskMessage(
        teknisiNama: teknisiNama,
        judul: judul,
        posName: posName,
        deskripsi: deskripsi,
        timeStr: timeStr,
        tanggal: tanggal,
      );

      // 1. Coba eksekusi lewat tools/telegram_notify.sh jika script tersedia (Native only)
      if (!kIsWeb) {
        try {
          final script = File('tools/telegram_notify.sh');
          if (await script.exists()) {
            final res = await Process.run('bash', ['tools/telegram_notify.sh', '-m', message]);
            if (res.exitCode == 0) {
              debugPrint('[DailyTaskService] Notifikasi tugas baru terkirim via telegram_notify.sh');
              return true;
            }
          }
        } catch (_) {}
      }

      // 2. Fallback direct Telegram Bot API
      String token = const String.fromEnvironment('BSS_TG_BOT_TOKEN', defaultValue: '');
      String chatId = const String.fromEnvironment('BSS_TG_CHAT_ID', defaultValue: '');

      if (!kIsWeb && (token.isEmpty || chatId.isEmpty)) {
        try {
          final home = Platform.environment['HOME'] ?? '';
          final envPath =
              Platform.environment['BSS_TG_ENV'] ?? (home.isNotEmpty ? '$home/.config/bss_telegram.env' : '');
          if (envPath.isNotEmpty) {
            final envFile = File(envPath);
            if (await envFile.exists()) {
              final lines = await envFile.readAsLines();
              for (final line in lines) {
                final parts = line.trim().split('=');
                if (parts.length >= 2) {
                  final k = parts[0].trim();
                  final v = parts.sublist(1).join('=').replaceAll('"', '').replaceAll("'", '').trim();
                  if (k == 'BSS_TG_BOT_TOKEN') token = v;
                  if (k == 'BSS_TG_CHAT_ID') chatId = v;
                }
              }
            }
          }
        } catch (_) {}
      }

      if (token.isNotEmpty && chatId.isNotEmpty) {
        final tgUri = Uri.parse('https://api.telegram.org/bot$token/sendMessage');
        final res = await http
            .post(
              tgUri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'chat_id': chatId, 'text': message, 'parse_mode': 'HTML'}),
            )
            .timeout(const Duration(seconds: 8));
        final ok = res.statusCode == 200;
        if (ok) {
          debugPrint('[DailyTaskService] Notifikasi tugas baru terkirim via Telegram Bot API');
        }
        return ok;
      }
    } catch (e) {
      debugPrint('[DailyTaskService] Error kirim notifikasi Telegram tugas baru: $e');
    }
    return false;
  }

  /// Teknisi: Tandai tugas selesai dan upload foto bukti (mendukung multiple foto)
  static Future<bool> completeTask({
    required String taskId,
    required String jamSelesai,
    String? catatan,
    String? localPhotoPath,
    List<String>? localPhotoPaths,
    List<String>? localVideoPaths,
    bool fromQueue = false,
  }) async {
    // Disiapkan di luar try supaya path foto tetap bisa diantrekan kalau sync gagal.
    // Di web `File` tidak ada (melempar UnsupportedError), jadi cek file hanya di native.
    // Tanpa guard ini submit tugas menggantung selamanya di iPhone/Vercel.
    bool adaFile(String p) =>
        p.startsWith('http://') || p.startsWith('https://') || kIsWeb || File(p).existsSync();

    final photosToUpload = <String>[];
    if (localPhotoPaths != null && localPhotoPaths.isNotEmpty) {
      for (final p in localPhotoPaths) {
        if (p.trim().isNotEmpty && adaFile(p.trim())) {
          photosToUpload.add(p.trim());
        }
      }
    } else if (localPhotoPath != null && adaFile(localPhotoPath.trim())) {
      photosToUpload.add(localPhotoPath.trim());
    }

    var currentPhotosForQueue = List<String>.from(photosToUpload);

    try {
      // 2. Catatan murni teknisi tanpa teks annotasi tambahan
      final effectiveCatatan = (catatan ?? '').trim();

      // 3. Update status tugas di local cache seketika (agar langsung tercoret di UI dan foto bukti tersimpan)
      await markTaskCompletedLocally(
        taskId: taskId,
        jamSelesai: jamSelesai,
        catatan: effectiveCatatan.isNotEmpty ? effectiveCatatan : null,
        fotoBuktiUrls: photosToUpload,
      );

      // Jika task berstatus local (belum pernah tersinkron ke Supabase)
      if (taskId.startsWith('local_')) {
        await _updatePendingQueueTaskStatus(
          localId: taskId,
          status: 'completed',
          jamSelesai: jamSelesai,
          catatan: effectiveCatatan,
        );
        _triggerErrorTicketDoneHook(taskId, jamSelesai: jamSelesai, catatan: effectiveCatatan);
        return true;
      }

      // photosToUpload can contain either local file paths or already-uploaded https URLs.
      // resolvedUrls holds the final URL for each index (or null if upload failed).
      final resolvedUrls = List<String?>.filled(photosToUpload.length, null);
      final pendingIndices = <int>[];

      for (int i = 0; i < photosToUpload.length; i++) {
        final p = photosToUpload[i];
        if (p.startsWith('http://') || p.startsWith('https://')) {
          resolvedUrls[i] = p;
        } else {
          pendingIndices.add(i);
        }
      }

      // Upload remaining local photos in batches of 3
      if (pendingIndices.isNotEmpty) {
        for (int start = 0; start < pendingIndices.length; start += 3) {
          final end = min(start + 3, pendingIndices.length);
          final currentBatchIndices = pendingIndices.sublist(start, end);
          final results = await Future.wait(
            currentBatchIndices.map(
              (idx) => _uploadBuktiFoto(photosToUpload[idx], taskId: taskId, index: idx),
            ),
          );
          for (int b = 0; b < currentBatchIndices.length; b++) {
            final resUrl = results[b];
            if (resUrl != null) {
              resolvedUrls[currentBatchIndices[b]] = resUrl;
            }
          }
        }
      }

      // Build updated photos list for outbox:
      // For each item, if resolvedUrls[i] != null, use the remote URL; otherwise keep the local path.
      final updatedPhotosForQueue = <String>[];
      for (int i = 0; i < photosToUpload.length; i++) {
        updatedPhotosForQueue.add(resolvedUrls[i] ?? photosToUpload[i]);
      }
      currentPhotosForQueue = updatedPhotosForQueue;

      final uploadedUrls = resolvedUrls.whereType<String>().toList();

      final patchUri = Uri.parse('$baseUrl/rest/v1/$tasksTable').replace(queryParameters: {'id': 'eq.$taskId'});
      final patchBody = jsonEncode({
        'status': 'completed',
        'jam_selesai': jamSelesai,
        if (effectiveCatatan.isNotEmpty) 'catatan_teknisi': effectiveCatatan,
        if (uploadedUrls.isNotEmpty) 'foto_bukti': uploadedUrls,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

      final res = await _patch(patchUri, headers: {..._headers, 'Prefer': 'return=representation'}, body: patchBody)
          .timeout(const Duration(seconds: 15));

      final success = patchResponseAccepted(res.statusCode, res.body);
      if (success && uploadedUrls.isNotEmpty) {
        await markTaskCompletedLocally(
          taskId: taskId,
          jamSelesai: jamSelesai,
          catatan: effectiveCatatan.isNotEmpty ? effectiveCatatan : null,
          fotoBuktiUrls: uploadedUrls,
        );
      }
      if (!success) {
        debugPrint('[DailyTaskService] completeTask patch failed: ${res.statusCode} ${res.body}');
        await _enqueueCompletion(
          taskId: taskId,
          jamSelesai: jamSelesai,
          catatan: effectiveCatatan,
          photos: currentPhotosForQueue,
        );
      } else {
        _triggerErrorTicketDoneHook(taskId, jamSelesai: jamSelesai, catatan: effectiveCatatan);
      }
      return success;
    } catch (e) {
      debugPrint('[DailyTaskService] completeTask error: $e');
      await _enqueueCompletion(
        taskId: taskId,
        jamSelesai: jamSelesai,
        catatan: (catatan ?? '').trim(),
        photos: currentPhotosForQueue,
      );
      return false;
    }
  }

  static void _triggerErrorTicketDoneHook(String taskId, {required String jamSelesai, required String catatan}) {
    try {
      final cached = getCachedTasksLocally().cast<DailyTaskModel?>().firstWhere(
        (t) => t?.id == taskId,
        orElse: () => null,
      );
      if (cached != null && cached.kategori == 'error') {
        final taskToSync = cached.copyWith(
          status: TaskStatus.completed,
          jamSelesai: jamSelesai,
          catatanTeknisi: catatan.isNotEmpty ? catatan : cached.catatanTeknisi,
        );
        unawaited(ErrorTicketService.syncSheetDone(taskToSync, selesai: DateTime.now()));
      }
    } catch (e) {
      debugPrint('[DailyTaskService] syncSheetDone hook error: $e');
    }
  }

  /// Downscale proof photo bytes so longest side <= 1280px (preserve aspect ratio, never upscale),
  /// and encode as JPEG with quality 70.
  /// Returns null if image cannot be decoded.
  static Uint8List? _compressProofBytesSync(Uint8List rawBytes) {
    try {
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) return null;

      img.Image processed = decoded;
      const maxSide = 1280;
      final longestSide = max(decoded.width, decoded.height);
      if (longestSide > maxSide) {
        int targetW;
        int targetH;
        if (decoded.width >= decoded.height) {
          targetW = maxSide;
          targetH = (decoded.height * maxSide / decoded.width).round();
        } else {
          targetH = maxSide;
          targetW = (decoded.width * maxSide / decoded.height).round();
        }
        processed = img.copyResize(decoded, width: targetW, height: targetH);
      }

      final encoded = img.encodeJpg(processed, quality: 70);
      return Uint8List.fromList(encoded);
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static Uint8List? compressProofBytesForTesting(Uint8List rawBytes) =>
      _compressProofBytesSync(rawBytes);

  /// Upload satu foto bukti ke bucket task-proofs Supabase Storage.
  /// Reusable untuk Daily Task completion maupun Maintenance Temuan Fix.
  static Future<String?> uploadProofPhoto(
    String filePath, {
    required String keyPrefix,
    required int index,
  }) async {
    if (!_validTaskIdRegex.hasMatch(keyPrefix)) {
      debugPrint('[DailyTaskService] Invalid keyPrefix rejected for upload: $keyPrefix');
      return null;
    }
    try {
      final fileName = 'proof_${keyPrefix}_${index + 1}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final uploadUri = Uri.parse('$baseUrl/storage/v1/object/task-proofs/$fileName');
      final bytes = await _readBuktiBytes(filePath);
      if (bytes == null || bytes.isEmpty) {
        debugPrint('[DailyTaskService] Bukti foto tidak terbaca: $filePath');
        return null;
      }

      Uint8List uploadBytes = bytes;
      try {
        final compressed = kIsWeb
            ? _compressProofBytesSync(bytes)
            : await compute(_compressProofBytesSync, bytes);
        if (compressed != null && compressed.isNotEmpty) {
          if (compressed.length < bytes.length) {
            debugPrint(
              '[DailyTaskService] Proof compressed: $fileName '
              '(${bytes.length} -> ${compressed.length} bytes, -${((bytes.length - compressed.length) * 100 / bytes.length).toStringAsFixed(1)}%)',
            );
            uploadBytes = compressed;
          } else {
            debugPrint(
              '[DailyTaskService] Proof compression skipped (compressed ${compressed.length} >= original ${bytes.length} bytes): $fileName',
            );
          }
        } else {
          debugPrint('[DailyTaskService] Proof decode failed, uploading original: $fileName');
        }
      } catch (e) {
        debugPrint('[DailyTaskService] Proof compression error ($e), uploading original: $fileName');
      }

      final uploadRes = await _post(
        uploadUri,
        headers: {'apikey': anonKey, 'Authorization': 'Bearer $anonKey', 'Content-Type': 'image/jpeg'},
        body: uploadBytes,
      ).timeout(const Duration(seconds: 15));

      if (uploadRes.statusCode == 200 || uploadRes.statusCode == 201) {
        return '$baseUrl/storage/v1/object/public/task-proofs/$fileName';
      }
      debugPrint('[DailyTaskService] Upload bukti foto gagal: ${uploadRes.statusCode} ${uploadRes.body}');
      return null;
    } catch (uploadError) {
      debugPrint('[DailyTaskService] Upload bukti foto error: $uploadError');
      return null;
    }
  }

  /// Upload satu foto bukti. `null` = gagal/tidak terbaca (foto dilewati, sama
  /// seperti perilaku loop sekuensial sebelumnya).
  static Future<String?> _uploadBuktiFoto(String filePath, {required String taskId, required int index}) =>
      uploadProofPhoto(filePath, keyPrefix: taskId, index: index);

  @visibleForTesting
  static Future<String?> uploadBuktiFotoForTesting(
    String filePath, {
    required String taskId,
    int index = 0,
  }) =>
      _uploadBuktiFoto(filePath, taskId: taskId, index: index);

  /// Baca byte bukti foto. Di web path-nya `blob:` URL dan `File` tidak ada,
  /// jadi harus lewat fetch browser.
  static Future<Uint8List?> _readBuktiBytes(String path) async {
    if (kIsWeb) return fetchWebBytes(path);
    final f = File(path);
    if (!f.existsSync()) return null;
    return f.readAsBytes();
  }

  /// PATCH dengan `Prefer: return=representation` normalnya membalas 200 +
  /// array baris yang ter-update. Array kosong berarti nol baris ter-update
  /// (tabel cabang salah / ditolak RLS) walau HTTP 2xx, jadi jangan dianggap sukses.
  @visibleForTesting
  static bool patchResponseAccepted(int statusCode, String body) {
    if (statusCode != 200 && statusCode != 204) return false;
    if (body.trim().isEmpty) return true;
    try {
      final decoded = jsonDecode(body);
      if (decoded is List && decoded.isEmpty) return false;
    } catch (_) {}
    return true;
  }

  /// Submission maintenance dianggap bukti penyelesaian tugas bila `taskId` sama,
  /// atau template + pos + tanggal pengerjaan sama (submission hari lain tidak
  /// boleh menandai tugas hari ini selesai).
  static bool submissionMatchesTask(DailyTaskModel task, MaintenanceSubmission s) {
    if (s.taskId != null && s.taskId == task.id) return true;
    final tpl = task.templateId;
    if (tpl == null || tpl.isEmpty || s.templateId != tpl) return false;
    final pos = task.posName.trim().toLowerCase();
    if (pos.isEmpty) return false;
    if (!s.posName.trim().toLowerCase().contains(pos)) return false;
    final parts = task.tanggal.split('-');
    if (parts.length != 3) return false;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return false;
    final c = s.createdAt;
    return c.year == y && c.month == m && c.day == d;
  }

  static String _jamDariSubmission(MaintenanceSubmission s) =>
      '${s.createdAt.hour.toString().padLeft(2, '0')}:${s.createdAt.minute.toString().padLeft(2, '0')}';

  static String _jamSekarang() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  static List<String> _fotoDariSubmission(MaintenanceSubmission s) =>
      s.points.map((r) => r.imagePath).where((p) => p != null && p.isNotEmpty).cast<String>().toList();

  static String _catatanDariSubmission(MaintenanceSubmission s) =>
      'SOP Maintenance ${s.templateName} selesai (${s.sesuaiCount}/${s.totalPoints} poin sesuai'
      '${s.tidakTerpasangCount > 0 ? ", ${s.tidakTerpasangCount} tidak terpasang" : ""})';

  /// Tugas yang di HP sudah selesai (dari cache lokal/submission) tapi di server
  /// masih pending: antrekan penyelesaiannya supaya ikut ter-sinkron ke SPV.
  static Future<void> _pushTaskCompletionSyncs(
    List<({String taskId, String jamSelesai, String catatan, List<String> photos})> syncs,
  ) async {
    for (final s in syncs) {
      if (s.taskId.startsWith('local_')) continue;
      await _enqueueCompletion(
        taskId: s.taskId,
        jamSelesai: s.jamSelesai,
        catatan: s.catatan.isEmpty ? null : s.catatan,
        photos: s.photos,
      );
    }
  }

  static String _formatTanggalIndo(String rawDate) {
    try {
      final parts = rawDate.split('-');
      if (parts.length == 3) {
        final year = parts[0];
        final monthInt = int.tryParse(parts[1]) ?? 1;
        final day = parts[2].padLeft(2, '0');
        const months = [
          'januari',
          'februari',
          'maret',
          'april',
          'mei',
          'juni',
          'juli',
          'agustus',
          'september',
          'oktober',
          'november',
          'desember',
        ];
        final monthName = (monthInt >= 1 && monthInt <= 12) ? months[monthInt - 1] : parts[1];
        return '$day $monthName $year';
      }
    } catch (_) {}
    return rawDate;
  }

  static String _resolveTag(String lokasi, String? posTag) {
    if (posTag != null && posTag.trim().isNotEmpty) {
      return posTag.trim();
    }
    final match = RegExp(r'\(([^)]+)\)').firstMatch(lokasi);
    if (match != null && match.group(1) != null) {
      return match.group(1)!.trim();
    }
    final found = LocationService.findPosByTagOrName(lokasi);
    if (found != null && found.locationTag.isNotEmpty) {
      return found.locationTag;
    }
    return lokasi.trim();
  }

  /// Label asal peralihan tugas untuk laporan WA & tampilan kartu.
  static String handoverOriginLabel(DailyTaskModel task, {bool capitalize = false}) {
    final dari = task.handoverDari?.trim() ?? '';
    final prefix = capitalize ? 'Pekerjaan belum selesai' : 'pekerjaan belum selesai';
    return dari.isNotEmpty ? '$prefix dari $dari' : prefix;
  }

  /// Format mikro pelaporan per-task: Pure caption catatan teknisi (tanpa judul & tanpa prefiks)
  /// [partners] diisi kalau tugas dikerjakan bareng, mis. `['Budi']`.
  /// [handoverFrom] diisi kalau tugas hasil peralihan shift sebelumnya.
  static String formatPerTaskReport({
    String? judul,
    required String notes,
    List<String> partners = const [],
    String? handoverFrom,
  }) {
    final cleanNotes = notes.trim();
    final dasar = cleanNotes.isNotEmpty && cleanNotes != '-'
        ? cleanNotes
        : ((judul != null && judul.trim().isNotEmpty) ? judul.trim() : '');
    if (dasar.isEmpty) return '';

    final lines = <String>[dasar];
    final bersih = partners.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (bersih.isNotEmpty) {
      lines.add('Dikerjakan bersama ${bersih.join(', ')}');
    }
    final dari = (handoverFrom ?? '').trim();
    if (dari.isNotEmpty) {
      lines.add('Pekerjaan belum selesai dari $dari');
    }
    return lines.join('\n');
  }

  /// Alasan kenapa tugas belum selesai: catatan teknisi, atau alasan serah
  /// terima terakhir. Dipakai laporan supaya manager tahu kendalanya.
  static String? unfinishedReason(DailyTaskModel task) {
    final catatan = (task.catatanTeknisi ?? '').trim();
    if (catatan.isNotEmpty && catatan != '-') return catatan;
    if (task.handoverList.isNotEmpty) {
      final alasan = task.handoverList.last.alasan.trim();
      if (alasan.isNotEmpty) return alasan;
    }
    return null;
  }

  /// Format makro pelaporan rekapitulasi harian (hanya teks ringkasan)
  static String formatFinalDailyReport({
    required String teknisiNama,
    required String tanggal,
    required String lokasi,
    String? posTag,
    required List<DailyTaskModel> completedTasks,
    required List<DailyTaskModel> pendingTasks,
    String? notes,
  }) {
    final tglIndo = _formatTanggalIndo(tanggal);
    final tagLokasi = _resolveTag(lokasi, posTag);

    final sb = StringBuffer();
    sb.writeln('Laporan Daily Hari ini');
    sb.writeln('Teknisi : ${teknisiNama.trim()}');
    sb.writeln('Tanggal : $tglIndo');
    sb.writeln('Lokasi : $tagLokasi');
    sb.writeln('');
    sb.writeln('Daftar list pekerjaan :');

    if (completedTasks.isEmpty) {
      sb.writeln('(Belum ada pekerjaan yang diselesaikan)');
    } else {
      for (int i = 0; i < completedTasks.length; i++) {
        final t = completedTasks[i];
        final jam = (t.jamSelesai != null && t.jamSelesai!.isNotEmpty) ? t.jamSelesai! : 'Selesai';
        final handoverTag = t.isHandover ? ' (${handoverOriginLabel(t)})' : '';
        sb.writeln('${i + 1}. ${t.judul}$handoverTag (Selesai $jam)');
      }
    }

    if (pendingTasks.isNotEmpty) {
      sb.writeln('');
      sb.writeln('Pekerjaan Belum Selesai :');
      for (final p in pendingTasks) {
        final handoverTag = p.isHandover ? ' (${handoverOriginLabel(p)})' : '';
        sb.writeln('- ${p.judul}$handoverTag (Pending)');
        // Alasan kenapa belum selesai ditulis di baris bawah, dalam kurung.
        final alasan = unfinishedReason(p);
        if (alasan != null) sb.writeln('  ($alasan)');
      }
    }

    sb.writeln('');
    sb.writeln('Status : ${completedTasks.length} Selesai, ${pendingTasks.length} Pending');
    sb.writeln('-----');
    sb.writeln('Notes:');
    sb.write((notes != null && notes.trim().isNotEmpty) ? notes.trim() : '-');

    return sb.toString();
  }

  /// Format broadcast penugasan pagi tim untuk WhatsApp / Telegram
  static String formatMorningDispatchReport({
    required List<DailyTaskModel> tasks,
    required Map<String, String> techShiftMap,
    AppBranch? branch,
  }) {
    if (tasks.isEmpty) {
      return 'Selamat pagi\nList pekerjaan hari ini belum ada.\n\nTetap semangat team🔥';
    }

    final activeBranch = branch ?? BranchService.instance.currentBranch;
    final officialShifts = BranchService.instance.getShifts(branch: activeBranch);

    // Filter tasks & group by technician
    final techTaskMap = <String, List<DailyTaskModel>>{};
    for (final t in tasks) {
      final name = t.teknisiNama.trim();
      if (name.isNotEmpty) {
        techTaskMap.putIfAbsent(name, () => []).add(t);
      }
    }

    final defaultShift = officialShifts.isNotEmpty ? officialShifts.first : 'Shift 1';
    final shiftToTechs = <String, List<String>>{};

    for (final tech in techTaskMap.keys) {
      final shift = techShiftMap[tech] ?? defaultShift;
      shiftToTechs.putIfAbsent(shift, () => []).add(tech);
    }

    // Sort shifts according to officialShifts order
    final sortedShifts = shiftToTechs.keys.toList()
      ..sort((a, b) {
        final indexA = officialShifts.indexOf(a);
        final indexB = officialShifts.indexOf(b);
        if (indexA != -1 && indexB != -1) return indexA.compareTo(indexB);
        if (indexA != -1) return -1;
        if (indexB != -1) return 1;
        return a.compareTo(b);
      });

    final sb = StringBuffer();
    sb.writeln('Selamat pagi');
    sb.writeln('List pekerjaan hari ini \n');

    for (int sIdx = 0; sIdx < sortedShifts.length; sIdx++) {
      final shift = sortedShifts[sIdx];
      final techs = shiftToTechs[shift]!;

      for (int tIdx = 0; tIdx < techs.length; tIdx++) {
        final tech = techs[tIdx];
        final techTasks = techTaskMap[tech] ?? [];

        sb.writeln('$shift : $tech');
        for (int i = 0; i < techTasks.length; i++) {
          final t = techTasks[i];
          final tags = <String>[
            if (t.isShared) 'bersama ${t.pesertaList.join(', ')}',
            if (t.isHandover) handoverOriginLabel(t),
          ];
          final suffix = tags.isEmpty ? '' : ' (${tags.join(', ')})';
          // Lokasi setelah judul, supaya teknisi tahu posnya dari share SPV.
          final lokasi = t.posTag.trim().isNotEmpty ? t.posTag.trim() : t.posName.trim();
          final judul = t.judul.trim();
          final judulLower = judul.toLowerCase();
          final lokasiLower = lokasi.toLowerCase();
          final sudahAda =
              lokasiLower.isNotEmpty && (judulLower.endsWith(' $lokasiLower') || judulLower.endsWith('-$lokasiLower'));
          final lokasiSuffix = lokasi.isEmpty || sudahAda ? '' : ' - $lokasi';
          sb.writeln('${i + 1}. $judul$lokasiSuffix$suffix');
        }
        sb.writeln();
      }
    }

    sb.write('Tetap semangat team🔥');
    return sb.toString();
  }

  /// Tugas yang pelaksananya teknisi cabang aktif, plus tiket error cabang ini
  /// (termasuk yang dilaporkan admin pos atau ditangani langsung SPV).
  /// Dipakai SPV supaya rekap dan hitungan satu cabang tidak kebawa tugas cabang lain.
  static List<DailyTaskModel> tasksForBranch(List<DailyTaskModel> tasks, {AppBranch? branch}) {
    final targetBranch = branch ?? BranchService.instance.currentBranch;
    final techs = BranchService.instance.getTechnicians(branch: targetBranch);
    final otherBranchTechs = <String>{
      for (final b in AppBranch.values)
        if (b != targetBranch) ...BranchService.instance.getTechnicians(branch: b).map((e) => e.trim().toLowerCase()),
    };
    final otherBranchSpvs = <String>{
      for (final b in AppBranch.values)
        if (b != targetBranch) b.defaultSpv.trim().toLowerCase(),
    };

    return tasks.where((t) {
      final nama = t.teknisiNama.trim();
      if (techs.contains(nama)) return true;
      if (t.kategori == ErrorTicketService.kategori) {
        final lower = nama.toLowerCase();
        if (otherBranchTechs.contains(lower) || otherBranchSpvs.contains(lower)) {
          return false;
        }
        return true;
      }
      return false;
    }).toList();
  }

  /// Format rekapitulasi tim untuk SPV membagikan laporan harian seluruh teknisi
  static String formatSpvTeamRecap({
    required String tanggal,
    required List<DailyTaskModel> tasks,
    String? spvName,
    String? cabangName,
    AppBranch? branch,
  }) {
    final tglIndo = _formatTanggalIndo(tanggal);
    final completed = tasks.where((t) => t.isCompleted).toList();
    final pending = tasks.where((t) => !t.isCompleted).toList();
    // Progres dihitung dari tugas bertanggal hari itu saja. Tugas yang diserahkan
    // ke shift berikutnya tetap terhitung "belum selesai" di rekap hari asalnya.
    final tugasHariIni = tasks.where((t) => t.tanggal == tanggal).toList();
    final completedHariIni = tugasHariIni.where((t) => t.isCompleted).length;
    final total = tugasHariIni.length;
    final percent = total > 0 ? ((completedHariIni / total) * 100).toInt() : 0;

    final activeBranch =
        branch ??
        (cabangName != null && cabangName.isNotEmpty
            ? BranchService.parseBranchFromName(cabangName)
            : BranchService.instance.currentBranch);

    final sb = StringBuffer();
    sb.writeln(activeBranch.recapHeader);
    final spvStr = (spvName != null && spvName.trim().isNotEmpty) ? spvName.trim() : activeBranch.defaultSpv;
    final spvFormatted = activeBranch == AppBranch.bali ? spvStr : spvStr.toUpperCase();
    sb.writeln('SPV : $spvFormatted');
    sb.writeln('Tanggal : $tglIndo');
    sb.writeln('Progress : $completedHariIni/$total ($percent%)');

    // Status Daily Teknisi (tugas bareng ikut terhitung untuk semua pelaksananya)
    final techMap = <String, List<DailyTaskModel>>{};
    for (final t in tasks) {
      for (final nama in {t.teknisiNama, ...t.pesertaList}) {
        if (nama.trim().isEmpty) continue;
        techMap.putIfAbsent(nama, () => []).add(t);
      }
    }
    if (techMap.isNotEmpty) {
      sb.writeln('\nStatus Daily Teknisi :');
      for (final entry in techMap.entries) {
        final tech = entry.key;
        final techTasks = entry.value;
        final done = techTasks.where((t) => t.isCompleted).length;
        sb.writeln('$tech : $done/${techTasks.length} selesai');
      }
    }

    String lanjutanMark(DailyTaskModel t) => t.isHandover ? ' [${handoverOriginLabel(t)}]' : '';

    if (completed.isNotEmpty) {
      sb.writeln('\nSelesai (${completed.length}):');
      for (int i = 0; i < completed.length; i++) {
        final t = completed[i];
        final timeStr = (t.jamSelesai != null && t.jamSelesai!.isNotEmpty) ? ' [${t.jamSelesai}]' : '';
        sb.writeln('${i + 1}. ${t.labelPelaksana} - ${t.judul} (${t.posName})$timeStr${lanjutanMark(t)}');
      }
    }

    if (pending.isNotEmpty) {
      sb.writeln('\nBelum Selesai (${pending.length}):');
      for (int i = 0; i < pending.length; i++) {
        final t = pending[i];
        sb.writeln('${i + 1}. ${t.labelPelaksana} - ${t.judul} (${t.posName})${lanjutanMark(t)}');
        // Alasan kenapa belum selesai (catatan teknisi / alasan serah terima).
        final alasan = unfinishedReason(t);
        if (alasan != null) sb.writeln('   ($alasan)');
      }
    }

    final serahTerima = pending.where((t) => t.isHandover).toList();
    if (serahTerima.isNotEmpty) {
      sb.writeln('\nSerah Terima (belum selesai):');
      for (final t in serahTerima) {
        final e = t.handoverList.last;
        final tujuan = e.isOpen ? 'terbuka, siapa pun boleh ambil' : e.ke;
        final alasan = e.alasan.isEmpty ? '' : ', ${e.alasan}';
        sb.writeln('- ${t.judul} (${t.posName}), ${e.dari} → $tujuan$alasan');
      }
    }

    sb.writeln('\nTerima kasih');
    return sb.toString();
  }

  // --- Local Cache Management (Untuk Sinyal Basement) ---
  /// Cache lokal ikut dipisah per cabang, supaya fallback offline tidak
  /// menampilkan tugas cabang lain.
  static String get localCacheKey => 'cached_daily_tasks_$_branchSlug';

  static Future<void> _cacheTasksLocally(List<DailyTaskModel> list) async {
    final raw = jsonEncode(list.map((e) => e.toJson()).toList());
    await StorageService.setString(localCacheKey, raw);
  }

  @visibleForTesting
  static Future<void> cacheTasksLocallyForTesting(List<DailyTaskModel> list) =>
      _cacheTasksLocally(list);

  static List<DailyTaskModel> getCachedTasksLocally() {
    final raw = StorageService.getString(localCacheKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded.map((e) => DailyTaskModel.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Update status tugas secara lokal ke cache storage seketika
  static Future<void> markTaskCompletedLocally({
    required String taskId,
    required String jamSelesai,
    String? catatan,
    List<String>? fotoBuktiUrls,
  }) async {
    final current = getCachedTasksLocally();
    bool updated = false;
    for (int i = 0; i < current.length; i++) {
      if (current[i].id == taskId) {
        current[i] = current[i].copyWith(
          status: TaskStatus.completed,
          jamSelesai: jamSelesai,
          catatanTeknisi: (catatan != null && catatan.isNotEmpty) ? catatan : current[i].catatanTeknisi,
          fotoBuktiUrls: (fotoBuktiUrls != null && fotoBuktiUrls.isNotEmpty) ? fotoBuktiUrls : current[i].fotoBuktiUrls,
        );
        updated = true;
      }
    }
    if (updated) {
      await _cacheTasksLocally(current);
      final pendingCount = current.where((t) => !t.isCompleted).length;
      updatePendingCount(pendingCount);
    }
  }

  // --- Offline Sync Queue Management ---
  static const String _kPendingTaskCreations = 'pending_daily_task_creations_v1';

  static Future<void> _upsertTaskToLocalCache(DailyTaskModel task) async {
    final current = getCachedTasksLocally();
    final idx = current.indexWhere((t) => t.id == task.id);
    if (idx >= 0) {
      current[idx] = task;
    } else {
      current.insert(0, task);
    }
    await _cacheTasksLocally(current);
  }

  static Future<void> _enqueuePendingTaskCreation(Map<String, dynamic> payload, {required String localId}) async {
    try {
      await StorageService.init();
      final list = StorageService.getStringList(_kPendingTaskCreations) ?? [];
      final item = jsonEncode({'localId': localId, 'payload': payload, 'timestamp': DateTime.now().toIso8601String()});
      list.add(item);
      final capped = list.length > 100 ? list.sublist(list.length - 100) : list;
      await StorageService.setStringList(_kPendingTaskCreations, capped);
      debugPrint('[DailyTaskService] Task di antrean offline: $localId (total: ${capped.length})');
    } catch (e) {
      debugPrint('[DailyTaskService] Gagal enqueue pending task: $e');
    }
  }

  static Future<void> _replaceLocalTaskId({required String localId, required DailyTaskModel newServerTask}) async {
    final current = getCachedTasksLocally();
    final idx = current.indexWhere((t) => t.id == localId);
    if (idx >= 0) {
      final existing = current[idx];
      current[idx] = newServerTask.copyWith(
        status: existing.status,
        jamSelesai: existing.jamSelesai ?? newServerTask.jamSelesai,
        catatanTeknisi: existing.catatanTeknisi ?? newServerTask.catatanTeknisi,
      );
      await _cacheTasksLocally(current);
    }
  }

  static Future<void> _updatePendingQueueTaskStatus({
    required String localId,
    required String status,
    required String jamSelesai,
    String? catatan,
  }) async {
    try {
      await StorageService.init();
      final list = StorageService.getStringList(_kPendingTaskCreations) ?? [];
      final updatedList = <String>[];
      for (final itemStr in list) {
        try {
          final item = jsonDecode(itemStr) as Map<String, dynamic>;
          if (item['localId'] == localId) {
            final payload = item['payload'] as Map<String, dynamic>;
            payload['status'] = status;
            payload['jam_selesai'] = jamSelesai;
            if (catatan != null && catatan.isNotEmpty) {
              payload['catatan_teknisi'] = catatan;
            }
            item['payload'] = payload;
            updatedList.add(jsonEncode(item));
          } else {
            updatedList.add(itemStr);
          }
        } catch (_) {
          updatedList.add(itemStr);
        }
      }
      await StorageService.setStringList(_kPendingTaskCreations, updatedList);
    } catch (_) {}
  }

  /// Antrean penyelesaian tugas yang gagal dikirim ke Supabase (mis. sinyal putus
  /// saat upload bukti). Disimpan di HP dan dikirim ulang saat daftar tugas dimuat.
  static const String _kPendingCompletions = 'pending_task_completions';

  static List<Map<String, dynamic>> _pendingCompletions() {
    final raw = StorageService.getString(_kPendingCompletions);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _savePendingCompletions(List<Map<String, dynamic>> list) async {
    await StorageService.setString(_kPendingCompletions, jsonEncode(list));
  }

  static Future<void> _enqueueCompletion({
    required String taskId,
    required String jamSelesai,
    String? catatan,
    List<String> photos = const [],
  }) async {
    final list = _pendingCompletions();
    final existingIndex = list.indexWhere((e) => e['taskId'] == taskId);
    final mergedPhotos = List<String>.from(photos);

    if (existingIndex != -1) {
      final existingPhotos = (list[existingIndex]['photos'] as List?)?.cast<String>() ?? [];
      // If incoming photo at index i is a local path but existing already has remote URL,
      // preserve the remote URL so we never re-upload it.
      for (int i = 0; i < mergedPhotos.length && i < existingPhotos.length; i++) {
        if (!mergedPhotos[i].startsWith('http://') &&
            !mergedPhotos[i].startsWith('https://') &&
            (existingPhotos[i].startsWith('http://') || existingPhotos[i].startsWith('https://'))) {
          mergedPhotos[i] = existingPhotos[i];
        }
      }
      list.removeAt(existingIndex);
    }

    list.add({'taskId': taskId, 'jamSelesai': jamSelesai, 'catatan': catatan ?? '', 'photos': mergedPhotos});
    await _savePendingCompletions(list);
    debugPrint('[DailyTaskService] Penyelesaian $taskId diantrekan, akan dikirim ulang');
  }

  static Future<int>? _activeFlushFuture;

  /// Kirim ulang penyelesaian tugas yang tertunda. Aman dipanggil berkali-kali.
  /// Dilindungi single-flight guard agar pemanggilan paralel mengembalikan Future yang sama.
  static Future<int> flushPendingCompletions() {
    if (_activeFlushFuture != null) {
      return _activeFlushFuture!;
    }
    final future = _flushPendingCompletionsInternal();
    _activeFlushFuture = future;
    return future.whenComplete(() {
      _activeFlushFuture = null;
    });
  }

  static Future<int> _flushPendingCompletionsInternal() async {
    final queue = _pendingCompletions();
    if (queue.isEmpty) return 0;

    var flushed = 0;
    for (final entry in queue) {
      final taskId = entry['taskId'] as String;
      final note = ((entry['catatan'] as String?) ?? '').trim();
      final ok = await completeTask(
        taskId: taskId,
        jamSelesai: (entry['jamSelesai'] as String?) ?? '',
        catatan: note.isEmpty ? null : note,
        localPhotoPaths: (entry['photos'] as List?)?.cast<String>(),
        fromQueue: true,
      );
      if (ok) {
        flushed++;
        final currentQueue = _pendingCompletions()..removeWhere((e) => e['taskId'] == taskId);
        await _savePendingCompletions(currentQueue);
      }
    }
    if (flushed > 0) {
      debugPrint('[DailyTaskService] Flush penyelesaian tertunda: $flushed tersinkron');
    }
    return flushed;
  }

  /// Sinkronisasi otomatis semua tugas harian yang dibuat saat offline ke server Supabase
  static Future<int> flushPendingTaskCreationQueue() async {
    try {
      await StorageService.init();
      final list = StorageService.getStringList(_kPendingTaskCreations) ?? [];
      if (list.isEmpty) return 0;

      final uri = Uri.parse('$baseUrl/functions/v1/daily-tasks');
      final remaining = <String>[];
      int flushed = 0;

      for (final itemStr in list) {
        try {
          final item = jsonDecode(itemStr) as Map<String, dynamic>;
          final localId = item['localId'] as String;
          final payload = Map<String, dynamic>.from(item['payload'] as Map);

          // Kasus paling rawan: insert pertama sudah masuk server tapi responsnya
          // putus (timeout), lalu item ini diantre ulang. Cek dulu sebelum kirim.
          final dupeKeys = (
            tanggal: payload['tanggal'] as String? ?? '',
            teknisiNama: payload['teknisi_nama'] as String? ?? '',
            judul: payload['judul'] as String? ?? '',
            posTag: payload['pos_tag'] as String? ?? '',
          );
          final serverDuplicate = await _findServerDuplicate(
            tanggal: dupeKeys.tanggal,
            teknisiNama: dupeKeys.teknisiNama,
            judul: dupeKeys.judul,
            posTag: dupeKeys.posTag,
          );
          if (serverDuplicate != null) {
            flushed++;
            await _replaceLocalTaskId(localId: localId, newServerTask: serverDuplicate);
            continue;
          }

          if (localId.startsWith('local_')) {
            payload['id'] = 'task_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9000) + 1000}';
          }

          final res = await _post(
            uri,
            headers: _functionHeaders,
            body: jsonEncode({'action': 'create', 'task': payload}),
          ).timeout(const Duration(seconds: 7));

          if (res.statusCode == 200 || res.statusCode == 201) {
            flushed++;
            final decoded = jsonDecode(res.body);
            final Map<String, dynamic> map = (decoded is List && decoded.isNotEmpty)
                ? (decoded.first as Map<String, dynamic>)
                : (decoded as Map<String, dynamic>);
            final serverTask = DailyTaskModel.fromJson(map);
            await _replaceLocalTaskId(localId: localId, newServerTask: serverTask);
          } else if (res.statusCode == 409) {
            final existing = await _findServerDuplicate(
              tanggal: dupeKeys.tanggal,
              teknisiNama: dupeKeys.teknisiNama,
              judul: dupeKeys.judul,
              posTag: dupeKeys.posTag,
            );
            if (existing != null) {
              flushed++;
              await _replaceLocalTaskId(localId: localId, newServerTask: existing);
            } else {
              remaining.add(itemStr);
            }
          } else if (res.statusCode == 401 || res.statusCode == 403) {
            if (res.statusCode == 401) {
              final token = sessionToken;
              if (token != null && token.isNotEmpty) {
                unawaited(handleUnauthorizedSession());
              }
            }
            remaining.add(itemStr);
            break;
          } else if (res.statusCode >= 400 && res.statusCode < 500) {
            debugPrint('[DailyTaskService] Drop invalid pending task: ${res.statusCode}');
          } else {
            remaining.add(itemStr);
          }
        } catch (_) {
          remaining.add(itemStr);
          break;
        }
      }

      await StorageService.setStringList(_kPendingTaskCreations, remaining);
      if (flushed > 0) {
        debugPrint('[DailyTaskService] Flush offline queue: berhasil sync $flushed task, tersisa ${remaining.length}');
      }
      return flushed;
    } catch (e) {
      debugPrint('[DailyTaskService] flushPendingTaskCreationQueue error: $e');
      return 0;
    }
  }
}
