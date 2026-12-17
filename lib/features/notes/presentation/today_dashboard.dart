part of 'today_page.dart';

class _TodayAgenda extends StatefulWidget {
  const _TodayAgenda({
    required this.dues,
    required this.budgets,
    required this.now,
    required this.onOpen,
  });
  final List<_Budget> budgets;
  final List<AgendaDue> dues;
  final DateTime now;
  final ValueChanged<AgendaPeriod> onOpen;

  @override
  State<_TodayAgenda> createState() => _TodayAgendaState();
}

class _TodayAgendaState extends State<_TodayAgenda> {
  bool _showAmounts = false;

  @override
  Widget build(BuildContext context) {
    final groups = {
      for (final period in [AgendaPeriod.overdue, AgendaPeriod.nextSevenDays])
        period: widget.dues
            .where((d) => period.includes(d.date, widget.now))
            .toList(),
    }..removeWhere((_, dues) => dues.isEmpty);
    if (groups.isEmpty && widget.budgets.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _TodayGlassSurface(
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    groups.isEmpty ? 'Presupuesto mensual' : 'Pagos y cobros',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: _showAmounts ? 'Ocultar montos' : 'Mostrar montos',
                  onPressed: () => setState(() => _showAmounts = !_showAmounts),
                  icon: Icon(
                    _showAmounts
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ],
            ),
            for (final group in groups.entries)
              Material(
                color: Colors.transparent,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${group.key.label} (${group.value.length})',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: group.key == AgendaPeriod.overdue
                          ? theme.colorScheme.error
                          : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: _showAmounts
                      ? Text(
                          [
                            for (final item in agendaTotals(
                              group.value,
                            ).entries) ...[
                              if (item.value.pay > 0)
                                'Por pagar · ${FinancialEntry.formatAmount(item.value.pay, item.key)}',
                              if (item.value.collect > 0)
                                'Por cobrar · ${FinancialEntry.formatAmount(item.value.collect, item.key)}',
                            ],
                          ].join('\n'),
                        )
                      : null,
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => widget.onOpen(group.key),
                ),
              ),
            if (widget.budgets.isNotEmpty && groups.isNotEmpty) ...[
              const Divider(),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Presupuesto mensual',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
            for (final budget in widget.budgets)
              _BudgetRow(budget: budget, reveal: _showAmounts),
          ],
        ),
      ),
    );
  }
}

enum TodayAction {
  reminder('Recordatorio', Icons.alarm_add_rounded),
  expense('Gasto', Icons.add_card_rounded),
  receipt('Boleta', Icons.document_scanner_outlined);

  const TodayAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _Section {
  greeting('Saludo de Nocky'),
  actions('Accesos rápidos'),
  agenda('Pagos y cobros'),
  budgets('Presupuesto mensual'),
  statements('Vencimientos CMR');

  const _Section(this.label);
  final String label;
}

String _greeting(DateTime now, String? name) {
  final greeting = switch (now.hour) {
    >= 5 && < 12 => 'Buenos días',
    >= 12 && < 20 => 'Buenas tardes',
    _ => 'Buenas noches',
  };
  final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
  return first.isEmpty || first.contains('@') ? greeting : '$greeting, $first';
}

typedef _Budget = ({String name, FinancialEntry limit, int spent});

List<_Budget> _monthlyBudgets(List<NoteSearchResult> records, DateTime now) {
  final month = financialMonth(now);
  final notes = <String, List<Note>>{};
  final latest = <(String, String), NoteSearchResult>{};
  for (final result in records) {
    if (result.list.configuration.type != NoteListType.expenses ||
        result.note.deletedAt != null) {
      continue;
    }
    final id = result.list.id;
    (notes[id] ??= []).add(result.note);
    final entry = result.note.financialEntry;
    if (entry == null ||
        !entry.isBudget ||
        entry.period != month ||
        entry.amountMinor <= 0) {
      continue;
    }
    final key = (id, entry.currency);
    final previous = latest[key];
    if (previous == null ||
        previous.note.updatedAt.isBefore(result.note.updatedAt)) {
      latest[key] = result;
    }
  }
  return latest.values.map((item) {
    final limit = item.note.financialEntry!;
    return (
      name: item.list.name,
      limit: limit,
      spent: budgetSpent(notes[item.list.id]!, limit),
    );
  }).toList();
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({required this.budget, required this.reveal});
  final _Budget budget;
  final bool reveal;

  @override
  Widget build(BuildContext context) {
    final limit = budget.limit;
    final ratio = budget.spent / limit.amountMinor;
    final remaining = limit.amountMinor - budget.spent;
    final theme = Theme.of(context);
    final color = remaining < 0
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    String money(int value) =>
        FinancialEntry.formatAmount(value, limit.currency);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${budget.name} · ${limit.currency}',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            color: color,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
          ),
          const SizedBox(height: 6),
          Text(
            '${(ratio * 100).round()}% utilizado${remaining < 0 ? " · Presupuesto excedido" : ""}',
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          ),
          if (reveal) ...[
            Text('${money(budget.spent)} de ${limit.formattedAmount}'),
            Text(
              '${remaining < 0 ? "Exceso" : "Disponible"} · ${money(remaining.abs())}',
            ),
          ],
        ],
      ),
    );
  }
}
