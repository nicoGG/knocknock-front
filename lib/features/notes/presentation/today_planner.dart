part of 'today_page.dart';

String _startupKey(String? uid) => 'today.start.v1.${uid ?? "guest"}';

Future<bool> startsInToday(String? uid) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_startupKey(uid)) ?? false;
  } catch (_) {
    return false;
  }
}

// Billing dates are local calendar days. No amounts or movements leave the loader.
List<DateTime> upcomingCmrDates(Iterable<Map<String, dynamic>> statements) {
  final dates = <DateTime>[];
  for (final row in statements) {
    if (row['issuer'] != 'CMR Banco Falabella') continue;
    final value = row['dueDate'];
    if (value is! String || value.length < 10) continue;
    final day = DateTime.tryParse(value.substring(0, 10));
    if (day != null &&
        day.toIso8601String().startsWith(value.substring(0, 10))) {
      dates.add(day);
    }
  }
  return dates..sort();
}

class _CmrSummary extends StatelessWidget {
  const _CmrSummary({
    required this.dates,
    required this.failed,
    required this.onTap,
    required this.now,
  });
  final List<DateTime> dates;
  final bool failed;
  final VoidCallback onTap;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final next = dates
        .where((d) => !d.isBefore(DateUtils.dateOnly(now)))
        .firstOrNull;
    final label = failed
        ? 'No se pudieron consultar los estados CMR'
        : next == null
        ? 'Sin próximos vencimientos CMR'
        : 'CMR · ${MaterialLocalizations.of(context).formatMediumDate(next)}';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _TodayGlassSurface(
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.credit_card_rounded),
            title: Text(label),
            subtitle: Text(
              next == null ? 'Ver gastos personales' : 'Fecha del estado de cuenta. Confirma el pago con tu banco.',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({required this.groups, required this.onSelect});
  final Map<String, List<NoteSearchResult>> groups;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) {
    final key = [
      'Atrasadas',
      'Para hoy',
      'Asignadas a mí',
    ].firstWhere((k) => groups[k]!.isNotEmpty);
    final count = groups[key]!.length;
    final hint = switch (key) {
      'Atrasadas' =>
        count == 1
            ? 'Revisa la tarea atrasada'
            : 'Revisa primero las $count tareas atrasadas',
      'Para hoy' =>
        count == 1
            ? 'Revisa el recordatorio de hoy'
            : 'Organiza tus $count recordatorios de hoy',
      _ =>
        count == 1
            ? 'Revisa tu tarea asignada'
            : 'Revisa tus $count tareas asignadas',
    };
    return TextButton(
      key: const ValueKey('nocky-priority'),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        alignment: Alignment.centerLeft,
      ),
      onPressed: () => onSelect(key),
      child: Text(hint),
    );
  }
}

class _Planner extends StatefulWidget {
  const _Planner({
    required this.notes,
    required this.dates,
    required this.onPreview,
    required this.onOpen,
    required this.onStatements,
    required this.horizontal,
  });
  final List<NoteSearchResult> notes;
  final List<DateTime> dates;
  final ValueChanged<NoteSearchResult> onPreview;
  final ValueChanged<DateTime> onOpen;
  final VoidCallback onStatements;
  final double horizontal;
  @override
  State<_Planner> createState() => _PlannerState();
}

class _PlannerState extends State<_Planner> {
  DateTime day = DateUtils.dateOnly(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final dates =
        <
          DateTime,
          List<
            ({String title, String detail, IconData icon, VoidCallback open})
          >
        >{};
    void add(
      DateTime date,
      String title,
      String detail,
      IconData icon,
      VoidCallback open,
    ) {
      (dates[DateUtils.dateOnly(date)] ??= []).add((
        title: title,
        detail: detail,
        icon: icon,
        open: open,
      ));
    }

    final dues = agendaDues(widget.notes);
    final paymentDays = {
      for (final d in dues)
        (d.source.list.id, d.source.note.id, DateUtils.dateOnly(d.date)),
    };
    for (final item in widget.notes) {
      final note = item.note;
      final reminder = note.reminderAt?.toLocal();
      if (reminder == null ||
          note.isCompleted ||
          note.deletedAt != null ||
          paymentDays.contains((
            item.list.id,
            note.id,
            DateUtils.dateOnly(reminder),
          ))) {
        continue;
      }
      add(
        reminder,
        note.title,
        MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(reminder)),
        Icons.alarm_rounded,
        () => widget.onPreview(item),
      );
    }
    for (final due in dues) {
      add(
        due.date,
        due.source.note.title,
        due.receivable ? 'Por cobrar' : 'Por pagar',
        Icons.account_balance_wallet_outlined,
        () => widget.onOpen(day),
      );
    }
    for (final d in widget.dates) {
      add(
        d,
        'Vencimiento CMR',
        'Pago sin verificar',
        Icons.credit_card_rounded,
        widget.onStatements,
      );
    }
    final first = DateTime(day.year, day.month);
    final offset = first.weekday - 1;
    final length = DateUtils.getDaysInMonth(day.year, day.month);
    final local = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final events = dates[day] ?? [];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        widget.horizontal,
        12,
        widget.horizontal,
        120,
      ),
      children: [
        _TodayGlassSurface(
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Mes anterior',
                    onPressed: () =>
                        setState(() => day = DateTime(day.year, day.month - 1)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      local.formatMonthYear(day),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mes siguiente',
                    onPressed: () =>
                        setState(() => day = DateTime(day.year, day.month + 1)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Row(
                children: [
                  for (final d in ['L', 'M', 'X', 'J', 'V', 'S', 'D'])
                    Expanded(
                      child: Center(
                        child: Text(d, style: theme.textTheme.labelSmall),
                      ),
                    ),
                ],
              ),
              for (int week = 0; week < offset + length; week += 7)
                Row(
                  children: [
                    for (int i = week; i < week + 7; i++)
                      Expanded(
                        child: i < offset || i >= length + offset
                            ? const SizedBox.shrink()
                            : Builder(
                                builder: (context) {
                                  final date = DateTime(
                                    day.year,
                                    day.month,
                                    i - offset + 1,
                                  );
                                  final selected = day == date;
                                  final count = dates[date]?.length ?? 0;
                                  final ink = selected
                                      ? theme.colorScheme.onPrimary
                                      : theme.colorScheme.onSurface;
                                  return Semantics(
                                    button: true,
                                    selected: selected,
                                    label:
                                        '${local.formatFullDate(date)}, $count eventos',
                                    excludeSemantics: true,
                                    child: Material(
                                      color: selected
                                          ? theme.colorScheme.primary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(14),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () => setState(() => day = date),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 7,
                                          ),
                                          child: Column(
                                            children: [
                                              FittedBox(
                                                child: Text(
                                                  '${date.day}',
                                                  style: TextStyle(
                                                    color: ink,
                                                    fontWeight: date == today
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              CircleAvatar(
                                                radius: 2.5,
                                                backgroundColor: count == 0
                                                    ? Colors.transparent
                                                    : selected
                                                    ? ink
                                                    : theme.colorScheme.primary,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                  ],
                ),
              if (day != today)
                TextButton(
                  onPressed: () => setState(() => day = today),
                  child: const Text('Volver a hoy'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(local.formatFullDate(day), style: theme.textTheme.titleMedium),
        if (events.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Sin eventos para este día'),
          ),
        for (final e in events)
          ListTile(
            leading: Icon(e.icon),
            title: Text(e.title),
            subtitle: Text(e.detail),
            onTap: e.open,
          ),
      ],
    );
  }
}
