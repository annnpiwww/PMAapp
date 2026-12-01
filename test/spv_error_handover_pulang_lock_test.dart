import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bssparking_timemark/core/constants/app_theme.dart';
import 'package:bssparking_timemark/data/models/daily_task_model.dart';
import 'package:bssparking_timemark/data/models/user_model.dart';
import 'package:bssparking_timemark/data/repositories/auth_repository.dart';
import 'package:bssparking_timemark/data/services/absensi_setup_service.dart';
import 'package:bssparking_timemark/data/services/branch_service.dart';
import 'package:bssparking_timemark/data/services/daily_task_service.dart';
import 'package:bssparking_timemark/data/services/location_service.dart';
import 'package:bssparking_timemark/data/services/maintenance_log_service.dart';
import 'package:bssparking_timemark/data/services/storage_service.dart';
import 'package:bssparking_timemark/features/camera/widgets/daily_pulang_bottom_sheet.dart';
import 'package:bssparking_timemark/features/daily_tasks/error_ticket_launcher.dart';
import 'package:bssparking_timemark/features/daily_tasks/screens/spv_task_dispatcher_screen.dart';
import 'package:bssparking_timemark/features/daily_tasks/widgets/spv_task_card.dart';
import 'package:bssparking_timemark/features/maintenance/screens/maintenance_location_detail_screen.dart';

UserModel _spvManado() => UserModel(
      id: 'spv-1',
      nama: 'Farhan Lakoro',
      npp: 'BSS-SPV-01',
      email: 'farhan@bss.id',
      role: UserRole.supervisor,
      posId: 'POS-01',
      posName: 'Pos Pasar Bersehati',
      cabangName: 'KC Manado',
    );

UserModel _teknisiManado() => UserModel(
      id: 'tek-1',
      nama: 'Ryan Lumasuge',
      npp: 'BSS-TEK-01',
      email: 'ryan@bss.id',
      role: UserRole.petugas,
      posId: 'POS-01',
      posName: 'Pos Pasar Bersehati',
      cabangName: 'KC Manado',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.init();
    BranchService.instance.resetForTesting();
    await BranchService.instance.setBranch(AppBranch.manado);
    DailyTaskService.clientOverride = null;
    await AuthRepository.instance.logout();
  });

  tearDown(() async {
    DailyTaskService.clientOverride = null;
    await AuthRepository.instance.logout();
  });

  group('Fix #1 - SPV dapat menyelesaikan laporan error', () {
    test('tasksForBranch mempertahankan tiket error admin pos & SPV, tetap saring cabang lain', () {
      final errAdmin = DailyTaskModel(
        id: 'err_admin',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'fatma',
        posName: 'Pos Pasar Bersehati',
        posTag: 'PBM',
        judul: 'Gate masuk mati',
        kategori: 'error',
        serahTerima: 'fatma||Daftar terbuka|01 Des 08:00',
      );
      final errSpv = DailyTaskModel(
        id: 'err_spv',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'Farhan Lakoro',
        posName: 'Pos Pasar Bersehati',
        posTag: 'PBM',
        judul: 'Printer kasir error',
        kategori: 'error',
      );
      final errBaliTech = DailyTaskModel(
        id: 'err_bali',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: BranchService.instance.getTechnicians(branch: AppBranch.bali).first,
        posName: 'PBKD',
        posTag: 'PBKD',
        judul: 'Error cabang lain',
        kategori: 'error',
      );

      final manadoTasks = DailyTaskService.tasksForBranch(
        [errAdmin, errSpv, errBaliTech],
        branch: AppBranch.manado,
      );
      expect(manadoTasks.map((t) => t.id), containsAll(['err_admin', 'err_spv']));
      expect(manadoTasks.map((t) => t.id), isNot(contains('err_bali')));
    });

    test('ensureClaimed dengan allowReclaimOwn: true mengklaim tiket terbuka buatan SPV sendiri', () async {
      final spvOpenTicket = DailyTaskModel(
        id: 'task_spv_open',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'Farhan Lakoro',
        posName: 'PBM',
        posTag: 'PBM',
        judul: 'Palang macet',
        kategori: 'error',
        serahTerima: 'Farhan Lakoro||Daftar terbuka|01 Des 08:00',
      );
      var claimCalled = false;
      DailyTaskService.clientOverride = MockClient((req) async {
        if (req.url.path.endsWith('/functions/v1/daily-tasks')) {
          claimCalled = true;
          final updated = spvOpenTicket.copyWith(
            serahTerima:
                '${spvOpenTicket.serahTerima}\nFarhan Lakoro|Farhan Lakoro|Ambil tugas terbuka|01 Des 08:05',
          );
          return http.Response(jsonEncode({'task': updated.toJson()}), 200);
        }
        return http.Response('{}', 404);
      });

      final res = await ErrorTicketLauncher.ensureClaimed(
        spvOpenTicket,
        'Farhan Lakoro',
        allowReclaimOwn: true,
      );
      expect(claimCalled, isTrue);
      expect(res, isNotNull);
      expect(res!.isOpenHandover, isFalse);
    });

    testWidgets('MaintenanceLocationDetailScreen menampilkan tombol Kerjakan ke SPV untuk tiket error terbuka',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthRepository.instance.login(_spvManado());

      const loc = PosLocation(
        posId: 'POS-01',
        posName: 'Pos Pasar Bersehati',
        cabangName: 'KC Manado',
        fullAddress: 'Jl. Nusantara Manado',
        locationTag: 'PBM',
        tagColor: Colors.blue,
        lat: 1.49,
        lng: 124.84,
      );
      const status = PosMaintenanceStatus(location: loc, wilayah: 'Manado', logs: []);
      final openTicket = DailyTaskModel(
        id: 'err_open_1',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'fatma',
        posName: 'Pos Pasar Bersehati',
        posTag: 'PBM',
        judul: 'Barrier gate tidak naik',
        deskripsi: 'Kendala : Barrier gate tidak naik\nPenyebab : Motor panas\nSolusi sementara : Manual',
        kategori: 'error',
        serahTerima: 'fatma||Daftar terbuka|01 Des 08:00',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MaintenanceLocationDetailScreen(
            status: status,
            month: DateTime.now(),
            errorTicketsLoader: () async => [openTicket],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LAPORAN ERROR'), findsOneWidget);
      expect(find.text('Belum diambil teknisi'), findsOneWidget);
      expect(find.text('Kerjakan'), findsOneWidget);
    });

    testWidgets('SpvTaskDispatcherScreen menampilkan tiket error admin pos dan tombol Kerjakan', (tester) async {
      tester.view.physicalSize = const Size(480, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthRepository.instance.login(_spvManado());
      final now = DateTime.now();
      final todayStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      final adminErrorTask = DailyTaskModel(
        id: 'local_err_admin_1',
        tanggal: todayStr,
        teknisiId: '',
        teknisiNama: 'fatma',
        posName: 'Pos Pasar Bersehati',
        posTag: 'PBM',
        judul: 'Gate keluar error sensor',
        kategori: 'error',
        serahTerima: 'fatma||Daftar terbuka|01 Des 08:00',
      );
      await DailyTaskService.cacheTasksLocallyForTesting([adminErrorTask]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SpvTaskDispatcherScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gate keluar error sensor'), findsOneWidget);
      expect(find.text('Kerjakan'), findsOneWidget);
    });
  });

  group('Fix #2 - Label peralihan task jadi pekerjaan belum selesai dari <teknisi sebelumnya>', () {
    test('formatPerTaskReport menambahkan baris pekerjaan belum selesai dari teknisi sebelumnya', () {
      final report = DailyTaskService.formatPerTaskReport(
        judul: 'Perbaikan sensor loop',
        notes: 'Sensor loop sudah normal kembali',
        handoverFrom: 'Raldy Sangkop',
      );
      expect(report, contains('Sensor loop sudah normal kembali'));
      expect(report, contains('Pekerjaan belum selesai dari Raldy Sangkop'));
      expect(report.toLowerCase(), isNot(contains('dialihkan')));
    });

    test('formatFinalDailyReport memakai label pekerjaan belum selesai dari teknisi sebelumnya', () {
      final handedOver = DailyTaskModel(
        id: 't_ho',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'Ryan Lumasuge',
        posName: 'PBM',
        posTag: 'PBM',
        judul: 'Perbaikan gate 2',
        status: TaskStatus.completed,
        jamSelesai: '10:15',
        serahTerima: 'Raldy Sangkop|Ryan Lumasuge|Waktu habis|01 Des 07:00',
      );
      final report = DailyTaskService.formatFinalDailyReport(
        teknisiNama: 'Ryan Lumasuge',
        tanggal: '2026-12-01',
        lokasi: 'PBM',
        posTag: 'PBM',
        completedTasks: [handedOver],
        pendingTasks: const [],
      );
      expect(report, contains('pekerjaan belum selesai dari Raldy Sangkop'));
    });

    testWidgets('SpvTaskCard menampilkan pekerjaan belum selesai dari (bukan dialihkan dari)', (tester) async {
      final task = DailyTaskModel(
        id: 't_card',
        tanggal: '2026-12-01',
        teknisiId: '',
        teknisiNama: 'Ryan Lumasuge',
        posName: 'PBM',
        posTag: 'PBM',
        judul: 'Cek kabel sensor',
        serahTerima: 'Raldy Sangkop|Ryan Lumasuge|Waktu habis|01 Des 07:00',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SpvTaskCard(
              task: task,
              isDark: false,
              isExpanded: false,
              onToggleExpand: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('pekerjaan belum selesai dari Raldy Sangkop'), findsOneWidget);
      expect(find.textContaining('dialihkan'), findsNothing);
    });
  });

  group('Fix #3 - List pekerjaan belum selesai di Handover & Laporan Pulang terkunci', () {
    testWidgets('switch dan judul tugas terkunci, alasan wajib diisi dan tersimpan dengan label asal',
        (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await AuthRepository.instance.login(_teknisiManado());
      final now = DateTime.now();
      final todayStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      final pendingHandover = DailyTaskModel(
        id: 'local_pending_1',
        tanggal: todayStr,
        teknisiId: '',
        teknisiNama: 'Ryan Lumasuge',
        posName: 'PBM',
        posTag: 'PBM',
        judul: 'Tarik kabel LAN pos 2',
        status: TaskStatus.pending,
        serahTerima: 'Raldy Sangkop|Ryan Lumasuge||01 Des 07:00',
      );
      final doneTask = DailyTaskModel(
        id: 'local_done_1',
        tanggal: todayStr,
        teknisiId: '',
        teknisiNama: 'Ryan Lumasuge',
        posName: 'PBM',
        posTag: 'PBM',
        judul: 'Cek printer pos 1',
        status: TaskStatus.completed,
        jamSelesai: '09:30',
      );
      await DailyTaskService.cacheTasksLocallyForTesting([pendingHandover, doneTask]);
      DailyTaskService.clientOverride = MockClient((_) async => http.Response('[]', 500));

      AbsensiSetupService.instance.updateNextShift('Raldy Sangkop');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: DailyPulangBottomSheet()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch terkunci aktif dan tidak bisa dimatikan
      final sw = tester.widget<Switch>(find.byType(Switch));
      expect(sw.value, isTrue);
      expect(sw.onChanged, isNull);

      // Judul tugas tampil read-only dengan label asal peralihan
      expect(
        find.text('1. Tarik kabel LAN pos 2 (PBM, pekerjaan belum selesai dari Raldy Sangkop)'),
        findsOneWidget,
      );

      // Pilih teknisi shift berikutnya lewat dropdown
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Raldy Sangkop').last);
      await tester.pumpAndSettle();

      // Coba simpan tanpa mengisi alasan -> gagal dengan error
      final saveBtn = find.text('Simpan & Lanjut Foto Pulang');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis alasan kenapa belum selesai untuk: Tarik kabel LAN pos 2'),
        findsOneWidget,
      );

      // Isi alasan di field khusus alasan tugas terkunci lalu simpan
      final reasonField = find.byKey(const Key('locked_pending_reason_local_pending_1'));
      await tester.ensureVisible(reasonField);
      await tester.enterText(reasonField, 'Menunggu stok kabel dari gudang');
      await tester.pumpAndSettle();

      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(
        AbsensiSetupService.instance.pekerjaanBelum,
        contains('1. Tarik kabel LAN pos 2 (PBM, pekerjaan belum selesai dari Raldy Sangkop)'),
      );
      expect(
        AbsensiSetupService.instance.pekerjaanBelum,
        contains('Alasan: Menunggu stok kabel dari gudang'),
      );
    });
  });
}
