import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nocknock/features/finance/financial_agenda.dart';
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
  test('Los siete días incluyen hoy y cruzan el cambio de año', () {
    final now = DateTime(2026, 12, 31, 22);
    bool includes(DateTime d) => AgendaPeriod.nextSevenDays.includes(d, now);
    expect(includes(DateTime(2026, 12, 30, 23, 59)), isFalse);
    expect(includes(DateTime(2026, 12, 31)), isTrue);
    expect(includes(DateTime(2027, 1, 6, 23, 59)), isTrue);
    expect(includes(DateTime(2027, 1, 7)), isFalse);
  });

  testWidgets(
    'Hoy separa monedas y vencidos, omite listas bloqueadas y abre la agenda filtrada',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = LocalNotesRepository();
      final now = DateTime.now();
      Future<String> add(
        String title,
        NoteListType type,
        String currency,
        int amount,
        int offset,
      ) async {
        final list = await repo.createTypedList(
          title,
          ListConfiguration(type: type, currency: currency),
        );
        final entry = FinancialEntry(
          amountMinor: amount,
          currency: currency,
          counterparty: 'Local',
          date: now,
          dueDate: DateTime(now.year, now.month, now.day + offset),
        );
        await repo.createNote(
          list.id,
          NoteDraft(
            title: title,
            content: '',
            color: NoteColor.green,
            authorName: 'Ana',
            financialData: entry.encoded,
          ),
        );
        return list.id;
      }

      await add('Gas', NoteListType.expenses, 'CLP', 12000, 0);
      await add('Venta', NoteListType.receivables, 'USD', 1050, 6);
      await add('Agua', NoteListType.expenses, 'CLP', 3000, -1);
      await add('Futuro', NoteListType.expenses, 'CLP', 5000, 7);
      final hidden = await add(
        'Privado',
        NoteListType.expenses,
        'CLP',
        9000,
        1,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('protected_note_list_ids_v1', [hidden]);
      final protection = ListProtectionController(preferences: prefs);
      final cubit = NotesCubit(repo);
      await tester.runAsync(cubit.load);
      await tester.pumpWidget(
        MaterialApp(
          home: TodayPage(
            cubit: cubit,
            protection: protection,
            userId: null,
            onCreateNote: (_, _) async {},
            onPreviewNote: (_, _) async => false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Vencidos (1)'), findsOneWidget);
      expect(find.text('Próximos 7 días (2)'), findsOneWidget);
      expect(find.textContaining('Por pagar'), findsNothing);
      await tester.tap(find.byTooltip('Mostrar montos'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Por pagar · ${FinancialEntry.formatAmount(12000, "CLP")}',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Por cobrar · ${FinancialEntry.formatAmount(1050, "USD")}',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Ocultar montos'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Por pagar'), findsNothing);
      await tester.tap(find.text('Próximos 7 días (2)'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FinancialAgendaPage>(find.byType(FinancialAgendaPage))
            .initialPeriod,
        AgendaPeriod.nextSevenDays,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Próximos 7 días (2)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      protection.dispose();
      await tester.runAsync(cubit.close);
    },
  );
}
