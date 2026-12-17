import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nocknock/features/finance/financial_agenda_page.dart';
import 'package:nocknock/features/finance/financial_entry.dart';
import 'package:nocknock/features/finance/list_configuration.dart';
import 'package:nocknock/features/notes/data/list_protection_controller.dart';
import 'package:nocknock/features/notes/data/local_notes_repository.dart';
import 'package:nocknock/features/notes/domain/note.dart';
import 'package:nocknock/features/notes/logic/notes_cubit.dart';
import 'package:nocknock/features/notes/presentation/today_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  test(
    'CMR conserva el día local y omite fechas inválidas y otros emisores',
    () {
      expect(
        upcomingCmrDates([
          {'issuer': 'CMR Banco Falabella', 'dueDate': '2027-02-29'},
          {'issuer': 'Otro', 'dueDate': '2027-02-01'},
          {'issuer': 'CMR Banco Falabella', 'dueDate': '2027-02-28T00:00:00Z'},
        ]),
        [DateTime(2027, 2, 28)],
      );
    },
  );
  testWidgets(
    'Hoy prioriza atrasadas y permite ordenar, activar CMR y abrir la agenda por fecha',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = LocalNotesRepository();
      final now = DateTime.now();
      final list = await repo.createList('Tareas');
      final expenses = await repo.createTypedList(
        'Casa',
        const ListConfiguration(type: NoteListType.expenses),
      );
      Future<void> add(
        String id,
        String title,
        DateTime date, {
        bool expense = false,
      }) async {
        await repo.createNote(
          id,
          NoteDraft(
            title: title,
            content: '',
            color: NoteColor.green,
            authorName: 'Ana',
            reminderAt: date,
            financialData: expense
                ? FinancialEntry(
                    amountMinor: 2000,
                    currency: 'CLP',
                    counterparty: 'Gas',
                    date: now,
                    dueDate: date,
                  ).encoded
                : null,
          ),
        );
      }

      await add(list.id, 'Antigua', DateTime(now.year, now.month, now.day - 1));
      await add(list.id, 'Dentista', now);
      await add(expenses.id, 'Gas', now, expense: true);
      final cubit = NotesCubit(repo);
      await tester.runAsync(cubit.load);
      final protection = ListProtectionController(
        preferences: await SharedPreferences.getInstance(),
      );
      int requests = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TodayPage(
            cubit: cubit,
            protection: protection,
            userId: 'a',
            onCreateNote: (_, _) async {},
            onPreviewNote: (_, _) async => false,
            loadStatements: () async {
              requests++;
              return [DateUtils.dateOnly(now)];
            },
            onQuickCreate: (_, _, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      await tester.tap(find.byKey(const ValueKey('nocky-priority')));
      await tester.pumpAndSettle();
      expect(find.text('Antigua'), findsOneWidget);
      expect(find.text('Dentista'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('today-filter-Atrasadas')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Personalizar Hoy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir Hoy al iniciar'));
      await tester.tap(find.byTooltip('Subir Pagos y cobros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vencimientos CMR'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(await startsInToday('a'), isTrue);
      expect(await startsInToday('b'), isFalse);
      expect(requests, 1);
      expect(
        tester.getTopLeft(find.text('Pagos y cobros')).dy,
        lessThan(tester.getTopLeft(find.text('Gasto')).dy),
      );
      await tester.tap(find.byTooltip('Calendario'));
      await tester.pumpAndSettle();
      expect(find.text('Dentista'), findsOneWidget);
      expect(find.text('Gas'), findsOneWidget);
      expect(find.text('Vencimiento CMR'), findsOneWidget);
      await tester.tap(find.byTooltip('Mes siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Dentista'), findsNothing);
      await tester.tap(find.text('Volver a hoy'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Gas'));
      await tester.tap(find.text('Gas'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FinancialAgendaPage>(find.byType(FinancialAgendaPage))
            .initialDay,
        DateUtils.dateOnly(now),
      );
      await tester.pumpWidget(const SizedBox());
      protection.dispose();
      await tester.runAsync(cubit.close);
    },
  );
}
