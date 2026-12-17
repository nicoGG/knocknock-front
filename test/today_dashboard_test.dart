import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocknock/features/finance/financial_entry.dart';
import 'package:nocknock/features/finance/financial_reports.dart';
import 'package:nocknock/features/finance/list_configuration.dart';
import 'package:nocknock/features/notes/data/list_protection_controller.dart';
import 'package:nocknock/features/notes/data/local_notes_repository.dart';
import 'package:nocknock/features/notes/domain/note.dart';
import 'package:nocknock/features/notes/logic/notes_cubit.dart';
import 'package:nocknock/features/notes/presentation/today_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Presupuesto mensual, preferencias por cuenta y destinos de creación rápida',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final repo = LocalNotesRepository();
      final normal = await repo.createList('Trabajo');
      final list = await repo.createTypedList(
        'Hogar',
        const ListConfiguration(type: NoteListType.expenses),
      );
      final now = DateTime.now();
      for (final entry in [
        FinancialEntry(
          amountMinor: 10000,
          currency: 'CLP',
          counterparty: '',
          date: now,
          kind: 'budget',
          period: financialMonth(now),
        ),
        FinancialEntry(
          amountMinor: 3500,
          currency: 'CLP',
          counterparty: 'Luz',
          date: now,
        ),
        FinancialEntry(
          amountMinor: 2000,
          currency: 'CLP',
          counterparty: 'Gas',
          date: DateTime(now.year, now.month - 1, 1),
        ),
      ]) {
        await repo.createNote(
          list.id,
          NoteDraft(
            title: 'Registro',
            content: '',
            color: NoteColor.green,
            authorName: 'Ana',
            financialData: entry.encoded,
          ),
        );
      }
      final protection = ListProtectionController(
        preferences: await SharedPreferences.getInstance(),
      );
      final cubit = NotesCubit(repo);
      await tester.runAsync(cubit.load);
      final calls = <(String, TodayAction)>[];
      Future<void> open(String uid) async {
        await tester.pumpWidget(
          MaterialApp(
            home: TodayPage(
              key: ValueKey(uid),
              cubit: cubit,
              protection: protection,
              userId: uid,
              displayName: 'Nico Galdames',
              onCreateNote: (_, _) async {},
              onPreviewNote: (_, _) async => false,
              onQuickCreate: (_, id, action) async {
                calls.add((id, action));
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open('a');
      expect(find.textContaining(', Nico'), findsOneWidget);
      expect(find.text('35% utilizado'), findsOneWidget);
      expect(find.textContaining('Disponible ·'), findsNothing);
      await tester.tap(find.byTooltip('Mostrar montos'));
      await tester.pumpAndSettle();
      expect(
        find.text('Disponible · ${FinancialEntry.formatAmount(6500, "CLP")}'),
        findsOneWidget,
      );
      for (final action in TodayAction.values) {
        await tester.tap(find.text(action.label));
        await tester.pumpAndSettle();
        final target = action == TodayAction.reminder ? normal : list;
        await tester.tap(find.text(target.name));
        await tester.pumpAndSettle();
        expect(calls.last, (target.id, action));
      }
      await tester.tap(find.byTooltip('Personalizar Hoy'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SwitchListTile, 'Presupuesto mensual'),
      );
      await tester.tap(find.widgetWithText(SwitchListTile, 'Accesos rápidos'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('35% utilizado'), findsNothing);
      expect(find.text('Gasto'), findsNothing);
      await open('b');
      expect(find.text('35% utilizado'), findsOneWidget);
      await open('a');
      expect(find.text('35% utilizado'), findsNothing);
      expect(find.text('Gasto'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      protection.dispose();
      await tester.runAsync(cubit.close);
    },
  );
}
