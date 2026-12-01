import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bssparking_timemark/core/constants/app_theme.dart';
import 'package:bssparking_timemark/data/models/daily_task_model.dart';
import 'package:bssparking_timemark/data/models/user_model.dart';
import 'package:bssparking_timemark/data/repositories/auth_repository.dart';
import 'package:bssparking_timemark/data/services/branch_service.dart';
import 'package:bssparking_timemark/data/services/daily_task_service.dart';
import 'package:bssparking_timemark/data/services/error_alarm_service.dart';
import 'package:bssparking_timemark/data/services/error_ticket_service.dart';
import 'package:bssparking_timemark/data/services/location_service.dart';
import 'package:bssparking_timemark/data/services/maintenance_log_service.dart';
import 'package:bssparking_timemark/data/services/notification_service.dart';
import 'package:bssparking_timemark/data/services/push_service.dart';
import 'package:bssparking_timemark/data/services/storage_service.dart';
import 'package:bssparking_timemark/data/services/whats_new_service.dart';
import 'package:bssparking_timemark/features/daily_tasks/screens/spv_task_dispatcher_screen.dart';
import 'package:bssparking_timemark/features/daily_tasks/widgets/ad_hoc_task_dialog.dart';
import 'package:bssparking_timemark/features/maintenance/screens/maintenance_location_detail_screen.dart';

Future<void> _loadAppFonts() async {
  final fontLoader = FontLoader('Figtree');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final file = File('assets/fonts/Figtree-$weight.ttf');
    if (file.existsSync()) {
      final bytes = file.readAsBytesSync();
      fontLoader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
  }
  await fontLoader.load();
}

UserModel _spvFor(AppBranch branch) {
  switch (branch) {
    case AppBranch.manado:
      return UserModel(
        id: 'spv-mdo',
        nama: 'Farhan Lakoro',
        npp: 'BSS-MDO',
        email: 'farhan@bss.id',
        role: UserRole.supervisor,
        posId: 'POS-01',
        posName: 'PBM',
        cabangName: 'KC Manado',
      );
    case AppBranch.bali:
      return UserModel(
        id: 'spv-dps',
        nama: 'Indra Yohana',
        npp: 'BSS-DPS',
        email: 'indra@bss.id',
        role: UserRole.supervisor,
        posId: 'POS-DPS-01',
        posName: 'PBKD',
        cabangName: 'KC Bali',
      );
    case AppBranch.ho:
      return UserModel(
        id: 'spv-ho',
        nama: 'ADI SUPRIADI',
        npp: 'BSS-HO',
        email: 'adi@bss.id',
        role: UserRole.supervisor,
        posId: 'POS-HO-01',
        posName: 'HO',
        cabangName: 'HO Makassar',
      );
  }
}

DailyTaskModel _errorTicket({String posName = 'PBKD'}) => DailyTaskModel(
      id: 'err-branch-1',
      tanggal: '2026-12-01',
      teknisiId: 'adm-1',
      teknisiNama: 'Admin Pos',
      posName: posName,
      posTag: posName,
      judul: 'Pos 1 palang tidak terbuka',
      deskripsi: 'Kendala : Pos 1 palang tidak terbuka\nPenyebab : Sensor\nSolusi sementara : Manual',
      kategori: 'error',
      status: TaskStatus.pending,
      serahTerima: 'Admin Pos||Daftar terbuka|2026-12-01 08:00',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadAppFonts();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.init();
    BranchService.instance.resetForTesting();
    DailyTaskService.clientOverride = null;
    ErrorTicketService.resetLastServerResultForTesting();
    ErrorAlarmService.instance.resetForTesting();
    PushService.instance.resetForTesting();
    NotificationService.instance.clearSentAlarmNotificationsForTesting();
  });

  tearDown(() async {
    DailyTaskService.clientOverride = null;
    ErrorTicketService.resetLastServerResultForTesting();
    ErrorAlarmService.instance.resetForTesting();
    PushService.instance.resetForTesting();
    BranchService.instance.resetForTesting();
    await AuthRepository.instance.logout();
  });

  group('Fitur Laporan Error hanya aktif di KC Manado (hidden di Bali & HO)', () {
    test('ErrorTicketService.isEnabledForBranch hanya true untuk KC Manado', () {
      expect(ErrorTicketService.isEnabledForBranch(AppBranch.manado), isTrue);
      expect(ErrorTicketService.isEnabledForBranch(AppBranch.bali), isFalse);
      expect(ErrorTicketService.isEnabledForBranch(AppBranch.ho), isFalse);
    });

    test('WhatsNewService.forBranch menyembunyikan poin laporan error untuk Bali dan HO', () {
      final manado = WhatsNewService.forBranch(AppBranch.manado);
      final bali = WhatsNewService.forBranch(AppBranch.bali);
      final ho = WhatsNewService.forBranch(AppBranch.ho);

      expect(manado.features.any((f) => f.toLowerCase().contains('laporan error')), isTrue);
      expect(bali.features.any((f) => f.toLowerCase().contains('laporan error')), isFalse);
      expect(ho.features.any((f) => f.toLowerCase().contains('laporan error')), isFalse);
      expect(bali.features, isNotEmpty);
      expect(ho.features, isNotEmpty);
      expect(bali.bugfix, equals(manado.bugfix));
      expect(ho.bugfix, equals(manado.bugfix));
    });

    test('ErrorTicketService.fetchOpen skip network dan return kosong untuk Bali dan HO', () async {
      for (final branch in [AppBranch.bali, AppBranch.ho]) {
        await BranchService.instance.setBranch(branch);
        bool networkCalled = false;
        DailyTaskService.clientOverride = MockClient((req) async {
          networkCalled = true;
          return http.Response(jsonEncode([_errorTicket().toJson()]), 200);
        });

        final result = await ErrorTicketService.fetchOpen();
        expect(networkCalled, isFalse, reason: 'Tidak boleh fetch error ticket di ${branch.name}');
        expect(result, isEmpty, reason: 'Harus kosong di ${branch.name}');
      }
    });

    test('ErrorAlarmService.tick tidak polling dan tidak membunyikan alarm di Bali dan HO', () async {
      for (final branch in [AppBranch.bali, AppBranch.ho]) {
        await BranchService.instance.setBranch(branch);
        await StorageService.saveUser(_spvFor(branch));
        bool fetchCalled = false;
        ErrorAlarmService.instance.fetchOpenOverride = () async {
          fetchCalled = true;
          return [_errorTicket()];
        };

        await ErrorAlarmService.instance.tick();

        expect(fetchCalled, isFalse, reason: 'Alarm error tidak boleh polling di ${branch.name}');
        expect(ErrorAlarmService.instance.openErrors.value, isEmpty);
        expect(ErrorAlarmService.instance.ringing.value, isFalse);
      }
    });

    for (final branch in [AppBranch.bali, AppBranch.ho]) {
      testWidgets('SpvTaskDispatcherScreen menyembunyikan tombol Laporan Error di ${branch.name}', (tester) async {
        tester.view.physicalSize = const Size(412, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await BranchService.instance.setBranch(branch);
        await AuthRepository.instance.login(_spvFor(branch));
        DailyTaskService.clientOverride = MockClient((req) async => http.Response('[]', 200));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const SpvTaskDispatcherScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Buat Tugas'), findsOneWidget);
        expect(find.text('Laporan Error'), findsNothing);
        expect(find.byIcon(Icons.report_problem_outlined), findsNothing);
      });

      testWidgets('AdHocTaskDialog menyembunyikan tab Laporan error di ${branch.name}', (tester) async {
        await BranchService.instance.setBranch(branch);
        final locs = LocationService.getLocationsByBranch(branch);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: AdHocTaskDialog(
                teknisiNama: 'Teknisi ${branch.code}',
                tanggal: '2026-12-01',
                lokasiOptions: locs,
                startInErrorMode: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Laporan error'), findsNothing);
        expect(find.text('Kirim Laporan Error'), findsNothing);
        expect(find.text('Kerjaan dadakan atau laporan error dari grup'), findsNothing);
        expect(find.text('Simpan'), findsOneWidget);
      });

      testWidgets('MaintenanceLocationDetailScreen menyembunyikan section LAPORAN ERROR di ${branch.name}', (tester) async {
        await BranchService.instance.setBranch(branch);
        final loc = LocationService.getLocationsByBranch(branch).first;
        final status = PosMaintenanceStatus(
          location: loc,
          wilayah: branch.name,
          logs: const [],
        );
        bool loaderCalled = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: MaintenanceLocationDetailScreen(
              status: status,
              month: DateTime(2026, 12, 1),
              errorTicketsLoader: () async {
                loaderCalled = true;
                return [_errorTicket(posName: loc.posName)];
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(loaderCalled, isFalse);
        expect(find.text('LAPORAN ERROR'), findsNothing);
      });
    }

    testWidgets('KC Manado tetap menampilkan tombol Laporan Error di SPV dan tab di AdHocTaskDialog', (tester) async {
      tester.view.physicalSize = const Size(412, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await BranchService.instance.setBranch(AppBranch.manado);
      await AuthRepository.instance.login(_spvFor(AppBranch.manado));
      DailyTaskService.clientOverride = MockClient((req) async => http.Response('[]', 200));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SpvTaskDispatcherScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Laporan Error'), findsOneWidget);
      expect(find.text('Buat Tugas'), findsOneWidget);

      final locs = LocationService.getLocationsByBranch(AppBranch.manado);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AdHocTaskDialog(
              teknisiNama: 'Ryan',
              tanggal: '2026-12-01',
              lokasiOptions: locs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Laporan error'), findsOneWidget);
    });
  });
}
