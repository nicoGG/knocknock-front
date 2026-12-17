part of 'board_page.dart';

/// Coordinates board-specific commands, derived content, and navigation.
///
/// It stays in the private board library so it can use the page state without
/// expanding the public presentation API.
extension _BoardPageContent on _BoardPageState {
  Widget _contentSliver(
    NotesState state,
    List<Note> notes,
    NoteCategory? selectedCategory,
    String? selectedAssigneeUid,
  ) {
    if ((_scope == _BoardScope.assignedToMe && state.isLoadingAssigned) ||
        (_scope == _BoardScope.pinned && state.isLoadingPinned) ||
        (_scope == _BoardScope.withReminder && state.isLoadingReminderNotes) ||
        state.status == NotesStatus.loading ||
        state.status == NotesStatus.initial) {
      return const SliverFillRemaining(child: BoardLoadingState());
    }
    if (state.status == NotesStatus.failure && state.notes.isEmpty) {
      return SliverFillRemaining(
        child: _MessageState(
          icon: Icons.cloud_off_rounded,
          title: 'No pudimos abrir el tablero',
          detail: 'Enciende el backend y vuelve a intentarlo.',
          actionLabel: 'Reintentar',
          onAction: context.read<NotesCubit>().load,
        ),
      );
    }
    if (_scope == _BoardScope.list &&
        (state.selectedList?.isEncryptionKeyPending ?? false)) {
      return SliverFillRemaining(
        child: _MessageState(
          key: const ValueKey('board-encryption-key-recovery'),
          icon: Icons.key_rounded,
          title: 'Recuperando la llave de esta lista',
          detail:
              'Tus notas siguen cifradas y seguras. Mantén NockNock abierto aquí '
              'y abre la lista en otro dispositivo o desde la cuenta de otra '
              'persona que ya tenga acceso.',
          actionLabel: 'Reintentar',
          onAction: context.read<NotesCubit>().load,
        ),
      );
    }
    if (_scope == _BoardScope.list && state.selectedList?.isFinancial == true) {
      return SliverToBoxAdapter(
        child: FinancialListBoard(
          key: ValueKey('financial-board-${state.selectedListId}'),
          list: state.selectedList!,
          listView:
              widget.viewModeController.viewModeFor(state.selectedListId) ==
              BoardViewMode.list,
          onViewChanged: (listView) => widget.viewModeController.setViewMode(
            state.selectedListId,
            listView ? BoardViewMode.list : BoardViewMode.grid,
          ),
          notes: state.notes,
          onVisibleRecords: (view) => _financialView = view,
          onSave: !state.selectedList!.canEdit
              ? null
              : (draft, note) => context.read<NotesCubit>().saveFinancialEntry(
                  state.selectedListId,
                  draft,
                  existing: note,
                ),
          loadAttachment: (note, id) =>
              context.read<NotesCubit>().loadAttachment(note, id),
          onEdit: (note) => _openFinancialEditor(note: note),
          onAdd: state.selectedList!.canEdit
              ? () => _openFinancialEditor()
              : null,
          onAnalyzeSummary: (month, ids, tip) => _openAssistant(
            sourceListId: state.selectedListId,
            financialSelection: (
              listId: state.selectedListId,
              month: month,
              ids: ids,
            ),
            tip: tip,
          ),
          onOpenAgenda: _openFinancialAgenda,
          onAnalyzeBudget: (selection, [tip]) =>
              _analyzeBudget(state.selectedListId, selection, tip),
          onOpenSeries: !state.selectedList!.canEdit
              ? null
              : () {
                  final cubit = context.read<NotesCubit>();
                  final author =
                      context.read<AuthRepository>().currentUser?.displayName ??
                      'Invitado';
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _assistantSurface(
                        'Series mensuales',
                        MonthlyFinancePage(
                          list: state.selectedList!,
                          cubit: cubit,
                          protection: widget.listProtectionController,
                          author: author,
                        ),
                      ),
                    ),
                  );
                },
        ),
      );
    }
    if (_scope == _BoardScope.list && state.selectedList?.canEdit == false) {
      return notes.isEmpty
          ? const SliverToBoxAdapter(
              child: ListTile(
                title: Text('Sin notas para mostrar'),
                subtitle: Text('Lista de solo lectura'),
              ),
            )
          : SliverList.builder(
              itemCount: notes.length,
              itemBuilder: (_, i) => _readerCard(notes[i]),
            );
    }
    final Widget content;
    if (notes.isEmpty) {
      final isUnfiltered =
          (_scope == _BoardScope.withReminder
              ? _reminderDateFilter == ReminderDateFilter.all
              : _filter == NoteFilter.all) &&
          selectedCategory == null &&
          selectedAssigneeUid == null;
      final isFirstListEmpty = _scope == _BoardScope.list && isUnfiltered;
      final isGuest = context.read<AuthRepository>().currentUser == null;
      content = SliverFillRemaining(
        key: ValueKey(
          'board-empty-${_scope.name}-${_filter.name}'
          '${selectedCategory == null ? '' : '-${selectedCategory.name}'}'
          '${selectedAssigneeUid == null ? '' : '-assignee-$selectedAssigneeUid'}',
        ),
        child: _MessageState(
          icon: switch (_scope) {
            _BoardScope.pinned => Icons.push_pin_outlined,
            _BoardScope.withReminder => Icons.alarm_outlined,
            _BoardScope.list ||
            _BoardScope.assignedToMe => Icons.sticky_note_2_outlined,
          },
          title: switch (_scope) {
            _BoardScope.assignedToMe =>
              isUnfiltered
                  ? 'No tienes notas asignadas'
                  : 'No hay notas asignadas en este filtro',
            _BoardScope.pinned =>
              isUnfiltered
                  ? 'Todavía no tienes notas ancladas'
                  : 'No hay notas ancladas en este filtro',
            _BoardScope.withReminder =>
              isUnfiltered
                  ? 'Todavía no tienes notas con recordatorio'
                  : 'No hay notas con recordatorio en este filtro',
            _BoardScope.list =>
              isUnfiltered
                  ? 'Tu próxima idea empieza aquí'
                  : 'No hay notas en este filtro',
          },
          detail: switch (_scope) {
            _BoardScope.assignedToMe =>
              'Cuando te asignen una nota, aparecerá aquí.',
            _BoardScope.pinned =>
              'Ancla una nota en cualquier lista y aparecerá aquí.',
            _BoardScope.withReminder =>
              'Agrega un recordatorio a una nota y aparecerá aquí.',
            _BoardScope.list =>
              isUnfiltered
                  ? 'Anota una idea, un pendiente o algo que quieras recordar.'
                  : 'Prueba otro filtro o crea una nota nueva.',
          },
          actionLabel: isFirstListEmpty ? 'Crear una nota' : null,
          onAction: isFirstListEmpty ? _openNewNoteEditor : null,
          onActionLongPress: isFirstListEmpty
              ? () => _openQuickCapture()
              : null,
          templateActions: isFirstListEmpty ? _noteTemplates : const [],
          onTemplateSelected: isFirstListEmpty ? _openTemplate : null,
          signInHint: isFirstListEmpty && isGuest
              ? 'Inicia sesión para respaldar, sincronizar y colaborar en tus notas.'
              : null,
        ),
      );
    } else if (_scope == _BoardScope.withReminder) {
      content = RemindersBoard(
        notes: notes,
        sectionBuilder: (sectionNotes) => switch (_viewMode) {
          BoardViewMode.grid => _NotesGrid(
            notes: sectionNotes,
            includeBottomPadding: false,
            groupCompleted: false,
            completedSectionExpanded: true,
            animateEntrances: _animateNoteEntrances,
            showOriginList: true,
            buildCard: _buildCard,
            onReorder: _reorderNotes,
            onCompletedSectionExpansionChanged:
                _changeCompletedSectionExpansion,
          ),
          BoardViewMode.list => _NotesList(
            notes: sectionNotes,
            includeBottomPadding: false,
            groupCompleted: false,
            completedSectionExpanded: true,
            animateEntrances: _animateNoteEntrances,
            layout: PostItCardLayout.compact,
            itemHeight:
                100 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.5),
            maxWidth: 980,
            buildCard: _buildCard,
            onReorder: _reorderNotes,
            onCompletedSectionExpansionChanged:
                _changeCompletedSectionExpansion,
          ),
        },
      );
    } else {
      content = KeyedSubtree(
        key: ValueKey(
          'board-notes-${_scope.name}-'
          '${_scope == _BoardScope.list ? state.selectedListId : _scope.name}-'
          '${_viewMode.name}-${_filter.name}'
          '${selectedCategory == null ? '' : '-${selectedCategory.name}'}'
          '${selectedAssigneeUid == null ? '' : '-assignee-$selectedAssigneeUid'}',
        ),
        child: switch (_viewMode) {
          BoardViewMode.grid => _NotesGrid(
            key: const ValueKey('notes-grid'),
            notes: notes,
            groupCompleted: _filter == NoteFilter.all,
            completedSectionExpanded: _completedSectionExpanded,
            animateEntrances: _animateNoteEntrances,
            showOriginList:
                _scope == _BoardScope.assignedToMe ||
                _scope == _BoardScope.pinned ||
                _scope == _BoardScope.withReminder,
            buildCard: _buildCard,
            onReorder: _reorderNotes,
            onCompletedSectionExpansionChanged:
                _changeCompletedSectionExpansion,
          ),
          BoardViewMode.list => _NotesList(
            key: const ValueKey('notes-list'),
            notes: notes,
            groupCompleted: _filter == NoteFilter.all,
            completedSectionExpanded: _completedSectionExpanded,
            animateEntrances: _animateNoteEntrances,
            layout: PostItCardLayout.compact,
            itemHeight: 55,
            maxWidth: 980,
            buildCard: _buildCard,
            onReorder: _reorderNotes,
            onCompletedSectionExpansionChanged:
                _changeCompletedSectionExpansion,
          ),
        },
      );
    }
    return _RetiringSliverFadeTransition(
      key: const ValueKey('board-content-fade'),
      opacity: _contentOpacity,
      sliver: content,
    );
  }

  void _scheduleBoardPagination(NotesState state) {
    if (_scope != _BoardScope.list ||
        state.status != NotesStatus.ready ||
        !state.hasMoreNotes ||
        state.isLoadingMoreNotes) {
      return;
    }
    final request = (
      state.selectedListId,
      state.nextNotesCursor,
      _filter,
      _categoryFilter,
      _assigneeFilterUid,
      _viewMode,
      _completedSectionExpanded,
    );
    if (_lastAutomaticPaginationRequest == request) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_boardScrollController.hasClients) return;
      final cubit = context.read<NotesCubit>();
      if (_scope != _BoardScope.list ||
          cubit.state.selectedListId != state.selectedListId ||
          cubit.state.nextNotesCursor != state.nextNotesCursor ||
          cubit.state.isLoadingMoreNotes ||
          !cubit.state.hasMoreNotes ||
          _lastAutomaticPaginationRequest == request ||
          _boardScrollController.position.extentAfter >= 480) {
        return;
      }
      // A filtered/short page may not produce another scroll event. Continue
      // filling the viewport, but never automatically retry a failed cursor.
      _lastAutomaticPaginationRequest = request;
      unawaited(cubit.loadMoreNotes());
    });
  }

  bool _handleBoardScroll(ScrollNotification notification) {
    _updateAppBarParallax(notification);
    if (notification.depth == 0 &&
        notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 480 &&
        _scope == _BoardScope.list) {
      final cubit = context.read<NotesCubit>();
      if (cubit.state.hasMoreNotes && !cubit.state.isLoadingMoreNotes) {
        unawaited(cubit.loadMoreNotes());
      }
    }
    return false;
  }

  bool _updateAppBarParallax(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final progress = (notification.metrics.pixels / 96).clamp(0.0, 1.0);
    if ((_appBarScrollProgress.value - progress).abs() > 0.001) {
      _appBarScrollProgress.value = progress;
    }
    return false;
  }

  String _reminderListDetails(Note note, String listName) {
    final reminder = note.reminderAt?.toLocal();
    if (reminder == null) return listName;
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatShortDate(reminder);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(reminder),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final recurrence = note.reminderRecurrence;
    final frequency = recurrence == null
        ? 'Una vez'
        : switch (recurrence.frequency) {
            ReminderRecurrenceFrequency.daily =>
              recurrence.interval == 1
                  ? 'Cada día'
                  : 'Cada ${recurrence.interval} días',
            ReminderRecurrenceFrequency.weekly =>
              recurrence.interval == 1
                  ? 'Cada semana'
                  : 'Cada ${recurrence.interval} semanas',
            ReminderRecurrenceFrequency.monthly =>
              recurrence.interval == 1
                  ? 'Cada mes'
                  : 'Cada ${recurrence.interval} meses',
          };
    return '$date · $time\n$frequency · $listName';
  }

  Widget _buildCard(
    Note note,
    PostItCardLayout layout, {
    bool? completedChecklistExpanded,
    ValueChanged<bool>? onCompletedChecklistExpansionChanged,
  }) {
    final state = context.read<NotesCubit>().state;
    final noteList = state.lists
        .where((list) => list.id == note.boardId)
        .firstOrNull;
    if (noteList?.canEdit == false) return _readerCard(note);
    final collaborators = noteList?.collaborators ?? const [];
    final assignee = resolveNoteAssignee(note, collaborators);
    final normalizedAuthorName = note.authorName.trim().toLowerCase();
    final author = collaborators
        .where(
          (person) =>
              person.displayName.trim().toLowerCase() == normalizedAuthorName,
        )
        .firstOrNull;
    final currentUser = context.read<AuthRepository>().currentUser;
    final currentUserPhoto =
        currentUser?.displayName.trim().toLowerCase() == normalizedAuthorName
        ? currentUser?.photoUrl?.trim()
        : null;
    final collaboratorPhoto = author?.photoUrl?.trim();
    return _NoteFilterEntrance(
      animation: _contentOpacity,
      motionId: note.id,
      child: _NoteCompletionTransition(
        key: ValueKey('note-completion-transition-${note.id}'),
        note: note,
        removesFromCurrentFilter: switch (_filter) {
          NoteFilter.all => true,
          NoteFilter.pending => !note.isCompleted,
          NoteFilter.completed => note.isCompleted,
        },
        onToggle: () => context.read<NotesCubit>().toggleNote(note),
        builder: (context, displayedNote, onToggle) => PostItCard(
          note: displayedNote,
          layout: layout,
          compactTitleMaxLines: _scope == _BoardScope.withReminder ? 2 : 1,
          compactSubtitle:
              _scope == _BoardScope.withReminder &&
                  layout == PostItCardLayout.compact
              ? _reminderListDetails(note, noteList?.name ?? 'Lista')
              : null,
          originListName:
              _scope == _BoardScope.assignedToMe ||
                  _scope == _BoardScope.pinned ||
                  _scope == _BoardScope.withReminder
              ? noteList?.name ?? 'Lista desconocida'
              : null,
          assignee: assignee,
          assignees: resolveNoteAssignees(displayedNote, collaborators),
          authorPhotoUrl: currentUserPhoto?.isNotEmpty == true
              ? currentUserPhoto
              : collaboratorPhoto,
          onToggle: onToggle,
          onPin: () {
            _playBoardTapSound();
            HapticFeedback.lightImpact();
            context.read<NotesCubit>().togglePin(note);
          },
          onOpen: () {
            unawaited(_openNotePreview(note));
          },
          onChecklistToggle: (item) {
            HapticFeedback.selectionClick();
            context.read<NotesCubit>().toggleChecklistItem(note, item);
          },
          attachmentLoader: note.photoAttachments.isEmpty
              ? null
              : (attachmentId) => context.read<NotesCubit>().loadAttachment(
                  note,
                  attachmentId,
                ),
          completedChecklistExpanded: completedChecklistExpanded,
          onCompletedChecklistExpansionChanged:
              onCompletedChecklistExpansionChanged,
        ),
      ),
    );
  }

  List<Note> _filtered(List<Note> notes) {
    if (_scope == _BoardScope.withReminder) {
      return filterRemindersByDate(notes, _reminderDateFilter, DateTime.now());
    }
    return switch (_filter) {
      NoteFilter.all => notes,
      NoteFilter.pending => notes.where((note) => !note.isCompleted).toList(),
      NoteFilter.completed => notes.where((note) => note.isCompleted).toList(),
    };
  }

  Map<NoteCategory, int> _categoryCounts(List<Note> notes) {
    final visibleCategories = notes.map((note) => note.category).toSet();
    final unorderedCounts = <NoteCategory, int>{
      for (final category in visibleCategories) category: 0,
    };
    for (final note in notes) {
      unorderedCounts.update(
        note.category,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    return {
      for (final category in NoteCategory.values)
        if (visibleCategories.contains(category))
          category: unorderedCounts[category]!,
    };
  }

  List<_AssigneeFilterOption> _assigneeFilters(
    List<Note> notes,
    List<NoteList> lists,
  ) {
    final collaboratorsByUid = <String, ListCollaborator>{};
    for (final list in lists) {
      for (final collaborator in list.collaborators) {
        collaboratorsByUid.putIfAbsent(collaborator.uid, () => collaborator);
      }
    }

    final counts = <String, int>{};
    final customNamesByKey = <String, String>{};
    for (final note in notes) {
      for (final assigneeKey in noteAssigneeFilterKeys(note)) {
        counts.update(assigneeKey, (count) => count + 1, ifAbsent: () => 1);
        final customName = note.assignedCustomNames
            .where((name) => 'custom:${name.toLowerCase()}' == assigneeKey)
            .firstOrNull;
        if (customName != null && customName.isNotEmpty) {
          customNamesByKey.putIfAbsent(assigneeKey, () => customName);
        }
      }
    }

    return counts.entries
        .map((entry) {
          final collaborator = collaboratorsByUid[entry.key];
          final customName = customNamesByKey[entry.key];
          final displayName = collaborator?.displayName.trim();
          final email = collaborator?.email.trim();
          return _AssigneeFilterOption(
            uid: entry.key,
            displayName: displayName?.isNotEmpty == true
                ? displayName!
                : email?.isNotEmpty == true
                ? email!.split('@').first
                : customName?.isNotEmpty == true
                ? customName!
                : 'Usuario asignado',
            photoUrl: collaborator?.photoUrl,
            count: entry.value,
          );
        })
        .toList(growable: false);
  }

  List<Note> _assignedToCurrentUser(List<Note> notes) {
    final userId = context.read<AuthRepository>().currentUser?.id;
    return notes
        .where(
          (note) => userId != null && note.assignedUserIds.contains(userId),
        )
        .toList();
  }

  int _pendingScopeCount(Iterable<Note> notes) => {
    for (final note in notes)
      if (!note.isCompleted &&
          widget.listProtectionController.canAccess(note.boardId))
        note.id,
  }.length;

  Future<AssistantReply?> _openAssistant({
    List<NoteSearchResult>? todayNotes,
    List<NoteSearchResult>? scopedNotes,
    String? section,
    Set<String>? visibleIds,
    String? noteId,
    BudgetSelection? budget,
    FinancialBoardSelection? financialSelection,
    String? sourceListId,
    AssistantMode? compose,
    String initialPrompt = '',
    MascotTip? tip,
  }) async {
    final auth = context.read<AuthRepository>();
    final uid = auth.currentUser?.id;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Inicia sesión para usar el asistente.')),
      );
      _openProfile();
      return null;
    }
    final cubit = context.read<NotesCubit>(),
        protection = widget.listProtectionController;
    final aggregate =
        todayNotes != null ||
        scopedNotes != null ||
        section != null ||
        compose != null;
    final id =
        sourceListId ??
        (!aggregate && _scope == _BoardScope.list
            ? cubit.state.selectedListId
            : null);
    final finance =
        financialSelection ??
        (_financialView?.listId == id &&
                cubit.state.selectedList?.isFinancial == true
            ? _financialView
            : null);
    AssistantView view(NotesState state) {
      if (compose != null) {
        return compose == AssistantMode.list
            ? const AssistantView(
                'createList',
                'Nueva lista',
                'Proponer una lista',
                '',
              )
            : const AssistantView(
                'createNote',
                'Nueva nota',
                'Preparar una nota',
                '',
              );
      }
      if (todayNotes != null) {
        return AssistantView.today(todayNotes, state, protection, uid);
      }
      if (scopedNotes != null) {
        return AssistantView.selection(
          section!,
          scopedNotes,
          state,
          protection,
        );
      }
      final list = state.selectedList;
      if (id != null &&
          list != null &&
          list.id == id &&
          !protection.isProtected(id) &&
          !list.isEncryptionKeyPending) {
        if (noteId != null) {
          final note =
              [
                    ...state.notes,
                    ...state.pinnedNotes,
                    ...state.assignedNotes,
                    ...state.reminderNotes,
                  ]
                  .where(
                    (n) =>
                        n.id == noteId &&
                        n.boardId == list.id &&
                        n.deletedAt == null,
                  )
                  .firstOrNull;
          if (note == null) {
            return const AssistantView(
              'general',
              'NockNock',
              'Ayuda con la app',
              '¿Cómo organizo mis notas?',
            );
          }
          return AssistantView(
            'list/${list.id}/note/$noteId',
            note.title,
            'Desglosar esta nota',
            'A partir del extracto, identifica el objetivo de esta nota y propón los siguientes pasos.',
            detail: 'Nota de «${list.name}»',
            excerpt: AssistantView.list(
              list,
              state.copyWith(notes: [note], hasMoreNotes: false),
            ).excerpt,
          );
        }
        if (budget != null) return AssistantView.budget(list, state, budget);
        final filterIds = visibleIds ?? finance?.ids;
        final filtered = filterIds == null
            ? state
            : state.copyWith(
                notes: state.notes
                    .where((n) => filterIds.contains(n.id))
                    .toList(),
              );
        return AssistantView.list(list, filtered, month: finance?.month);
      }
      final label = section ?? 'NockNock';
      final suggestion = switch (label) {
        'Agenda de pagos y cobros' =>
          '¿Cómo organizo los próximos pagos y cobros en la agenda?',
        'Series mensuales' => '¿Cómo organizo gastos que se repiten cada mes?',
        'Papelera' => '¿Cómo recupero una nota desde la papelera?',
        'Widgets de inicio' =>
          '¿Cómo elijo qué información mostrar en un widget?',
        'Configuración' => '¿Dónde configuro mis preferencias en NockNock?',
        'Perfil' => '¿Cómo administro mi cuenta en NockNock?',
        'Notificaciones' =>
          '¿Cómo puedo revisar mis recordatorios y notificaciones?',
        _ => '¿Cómo uso las listas y las notas en NockNock?',
      };
      return AssistantView(
        'general/$label',
        label,
        'Ayuda con esta pantalla',
        suggestion,
      );
    }

    return Navigator.of(context).push<AssistantReply>(
      AssistantChatRoute(
        context: context,
        builder: (_) => AssistantPage(
          auth: auth,
          userId: uid,
          cubit: cubit,
          listId: id,
          noteId: noteId,
          protection: protection,
          viewBuilder: view,
          createClient: widget.createAssistantClient,
          compose: compose,
          initialPrompt: tip?.prompt ?? initialPrompt,
          initialUsesExcerpt: tip?.usesExcerpt ?? false,
          memory: compose == null ? _assistantMemory : null,
          onReviewList: (proposal) => _createList(proposal: proposal),
        ),
      ),
    );
  }

  void _analyzeBudget(String id, BudgetSelection selection, [MascotTip? tip]) {
    _openAssistant(sourceListId: id, budget: selection, tip: tip);
  }

  Widget _assistantSurface(String section, Widget child) => AssistantSurface(
    label: section,
    onOpen: context.read<AuthRepository>().currentUser == null
        ? null
        : ([tip]) => _openAssistant(section: section, tip: tip),
    child: child,
  );

  void _openFinancialAgenda() {
    final cubit = context.read<NotesCubit>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _assistantSurface(
          'Agenda de pagos y cobros',
          FinancialAgendaPage(
            cubit: cubit,
            protection: widget.listProtectionController,
          ),
        ),
      ),
    );
  }

  Future<void> _openToday() async {
    final cubit = context.read<NotesCubit>();
    final userId = context.read<AuthRepository>().currentUser?.id;
    final result = await Navigator.of(context).push<NoteSearchResult>(
      MaterialPageRoute(
        builder: (_) => TodayPage(
          cubit: cubit,
          protection: widget.listProtectionController,
          userId: userId,
          displayName: context.read<AuthRepository>().currentUser?.displayName,
          loadStatements: userId == null
              ? null
              : () async {
                  final auth = context.read<AuthRepository>();
                  if (auth.currentUser?.id != userId) return const [];
                  final client = PersonalExpensesClient(
                    tokenProvider: () => auth.getIdToken(),
                  );
                  try {
                    final statements = await client.list();
                    if (auth.currentUser?.id != userId) return const [];
                    return upcomingCmrDates(statements);
                  } finally {
                    client.close();
                  }
                },
          onOpenStatements: () async {
            if (!mounted ||
                context.read<AuthRepository>().currentUser?.id != userId) {
              return;
            }
            final auth = context.read<AuthRepository>();
            await Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => PersonalExpensesPage(
                  client: PersonalExpensesClient(
                    tokenProvider: () => auth.getIdToken(),
                  ),
                ),
              ),
            );
          },
          onQuickCreate: (editorContext, id, action) async {
            ReminderScheduleSelection? schedule;
            NoteAttachment? receipt;
            if (action == TodayAction.reminder) {
              schedule = await showReminderSchedulePicker(editorContext);
              if (schedule == null) return;
            } else if (action == TodayAction.receipt) {
              try {
                receipt = (await pickNoteAttachments(
                  context: editorContext,
                  remaining: 1,
                  includeCamera: true,
                  imagesOnly: true,
                )).firstOrNull;
                if (receipt == null) return;
              } on NoteAttachmentPickFailure catch (error) {
                if (editorContext.mounted) {
                  ScaffoldMessenger.of(editorContext)
                      .showSnackBar(SnackBar(content: Text(error.message)));
                }
                return;
              }
            }
            if (!mounted ||
                !editorContext.mounted ||
                context.read<AuthRepository>().currentUser?.id != userId ||
                !widget.listProtectionController.canAccess(id) ||
                !await _selectList(id) ||
                !mounted ||
                !editorContext.mounted ||
                cubit.state.selectedListId != id ||
                context.read<AuthRepository>().currentUser?.id != userId) {
              return;
            }
            final destination = cubit.state.selectedList;
            if (destination == null ||
                !destination.canEdit ||
                destination.isEncryptionKeyPending ||
                !widget.listProtectionController.canAccess(id) ||
                (schedule != null
                    ? destination.isFinancial
                    : destination.configuration.type !=
                          NoteListType.expenses)) {
              return;
            }
            if (schedule != null) {
              await _openEditor(
                editorContext: editorContext,
                schedule: schedule,
              );
            } else {
              await _openFinancialEditor(
                editorContext: editorContext,
                initialReceipt: receipt,
              );
            }
          },
          onAssistant: (notes, [tip]) async {
            await _openAssistant(todayNotes: notes, tip: tip);
          },
          onCreateNote: (editorContext, listId) async {
            if (!await _selectList(listId) || !editorContext.mounted) return;
            await _openEditor(editorContext: editorContext);
          },
          onPreviewNote: (previewContext, result) async {
            if (!await _selectList(result.list.id) || !previewContext.mounted) {
              return false;
            }
            return _openNotePreview(
              result.note,
              previewContext: previewContext,
              openDetail: false,
              showOpenNoteButton: true,
            );
          },
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (!await _selectList(result.list.id) || !mounted) return;
    if ((_filter == NoteFilter.pending && result.note.isCompleted) ||
        (_filter == NoteFilter.completed && !result.note.isCompleted)) {
      _changeFilter(
        result.note.isCompleted ? NoteFilter.completed : NoteFilter.pending,
      );
    }
    await _openNotePreview(result.note);
  }

  Future<void> _openGlobalSearch() async {
    _playBoardTapSound();
    final cubit = context.read<NotesCubit>();
    final result = await showGlobalNoteSearch(
      context: context,
      cubit: cubit,
      canShowList: widget.listProtectionController.canAccess,
    );
    if (!mounted || result == null) return;
    unawaited(_openNotePreview(result.note));
  }

  Future<bool> _selectList(String listId) async {
    final cubit = context.read<NotesCubit>();
    final targetList = cubit.state.lists
        .where((list) => list.id == listId)
        .firstOrNull;
    if (targetList != null) {
      final result = await widget.listProtectionController.unlock(
        listId,
        listName: targetList.name,
      );
      _automaticUnlockAttemptedListIds.add(listId);
      if (result != ListProtectionResult.success || !mounted) return false;
    }
    final previousListId = cubit.state.selectedListId;
    if (previousListId != listId) {
      widget.listProtectionController.lock(previousListId);
    }
    if (_scope != _BoardScope.list ||
        _categoryFilter != null ||
        _assigneeFilterUid != null) {
      _update(() {
        _scope = _BoardScope.list;
        _categoryFilter = null;
        _assigneeFilterUid = null;
      });
    }
    final refresh = cubit.selectList(listId);
    unawaited(_listShortcutsController.recordOpened(listId));
    if (!mounted) return false;
    _restoreBoardPreferences(listId);
    _scheduleActiveListProtectionSync(cubit.state);
    await refresh;
    return mounted && cubit.state.selectedListId == listId;
  }

  Future<void> _openAssignedToMe() async {
    final authRepository = context.read<AuthRepository>();
    if (authRepository.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inicia sesión para ver las notas asignadas a ti.'),
        ),
      );
      _openProfile();
      return;
    }
    widget.listProtectionController
      ..setActiveList(null)
      ..lockAll();
    _update(() {
      _scope = _BoardScope.assignedToMe;
      _categoryFilter = null;
      _assigneeFilterUid = null;
    });
    _scheduleActiveListProtectionSync(context.read<NotesCubit>().state);
    await context.read<NotesCubit>().loadAssignedNotes();
  }

  Future<void> _openPinned() async {
    widget.listProtectionController
      ..setActiveList(null)
      ..lockAll();
    _update(() {
      _scope = _BoardScope.pinned;
      _categoryFilter = null;
      _assigneeFilterUid = null;
    });
    await context.read<NotesCubit>().loadPinnedNotes();
  }

  Future<void> _openWithReminder() async {
    widget.listProtectionController
      ..setActiveList(null)
      ..lockAll();
    _update(() {
      _scope = _BoardScope.withReminder;
      _categoryFilter = null;
      _assigneeFilterUid = null;
    });
    await context.read<NotesCubit>().loadReminderNotes();
  }

  void _reorderNotes(List<String> orderedIds) {
    if (_scope != _BoardScope.list) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ordena estas notas dentro de su lista original.'),
        ),
      );
      return;
    }
    context.read<NotesCubit>().reorderVisibleNotes(orderedIds);
  }

  void _openNote(Note note) {
    final cubit = context.read<NotesCubit>();
    final currentUser = context.read<AuthRepository>().currentUser;
    final sourceList = cubit.state.lists
        .where((list) => list.id == note.boardId)
        .firstOrNull;
    Navigator.of(context).push(
      buildNoteDetailRoute(
        context: context,
        builder: (_) => BlocProvider<NotesCubit>.value(
          value: cubit,
          child: AssistantSurface(
            label: 'Detalle de nota',
            topic: MascotTopic.note,
            onOpen:
                sourceList == null ||
                    widget.listProtectionController.isProtected(note.boardId)
                ? null
                : ([tip]) => _openAssistant(
                    tip: tip,
                    sourceListId: note.boardId,
                    noteId: note.id,
                  ),
            child: NoteDetailPage(
              noteId: note.id,
              initialNote: note,
              listName:
                  sourceList?.name ??
                  cubit.state.selectedList?.name ??
                  'Mis notas',
              defaultAuthorName: currentUser?.displayName ?? note.authorName,
              heroTag: noteHeroTag(
                note.id,
                variant: switch (_viewMode) {
                  BoardViewMode.grid => PostItCardLayout.grid.name,
                  BoardViewMode.list => PostItCardLayout.compact.name,
                },
              ),
              currentUserId: currentUser?.id,
              currentUserPhotoUrl: currentUser?.photoUrl,
            ),
          ),
        ),
      ),
    );
  }

  Widget _readerCard(Note note) => Card(
    child: ListTile(
      leading: const Icon(Icons.visibility_outlined),
      title: Text(note.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        note.content.isEmpty ? 'Solo lectura' : note.content,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _openNotePreview(note),
    ),
  );

  Future<void> _readNote(Note note) async {
    final cubit = context.read<NotesCubit>();
    final protection = widget.listProtectionController;
    bool accessible() =>
        protection.canAccess(note.boardId) &&
        cubit.state.lists.any(
          (l) => l.id == note.boardId && !l.isEncryptionKeyPending,
        );
    if (!accessible()) return;
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Solo lectura'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NoteVersionPreview(note: note),
                for (final file in note.photoAttachments)
                  ListTile(
                    leading: const Icon(Icons.attachment),
                    title: Text(file.name),
                    onTap: () async {
                      if (!widget.listProtectionController.canAccess(
                        note.boardId,
                      )) {
                        return;
                      }
                      try {
                        if (file.isPdf) {
                          await showNotePdfViewer(
                            ctx,
                            attachment: file,
                            loader: (id) => cubit.loadAttachment(note, id),
                          );
                          return;
                        }
                        final loaded = file.dataBase64 != null
                            ? file
                            : await cubit.loadAttachment(note, file.id);
                        if (ctx.mounted &&
                            widget.listProtectionController.canAccess(
                              note.boardId,
                            )) {
                          await showDialog<void>(
                            context: ctx,
                            builder: (c) => Dialog(
                              child: InteractiveViewer(
                                child: Image.memory(
                                  decodeNoteAttachmentBytes(loaded),
                                ),
                              ),
                            ),
                          );
                        }
                      } catch (_) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text('No se pudo abrir el adjunto.'),
                            ),
                          );
                        }
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => showNoteHistorySheet(
              context: ctx,
              currentNote: () => note,
              load: () => cubit.loadNoteHistory(note.id),
              protectionChanges: protection,
              canAccess: accessible,
            ),
            child: const Text('Historial'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    void closeIfInaccessible() {
      if (!accessible() && route.isActive) {
        nav.popUntil((r) => r == route);
        nav.pop();
      }
    }

    final changes = cubit.stream.listen((_) => closeIfInaccessible());
    protection.addListener(closeIfInaccessible);
    try {
      await nav.push(route);
    } finally {
      protection.removeListener(closeIfInaccessible);
      await changes.cancel();
    }
  }

  Future<bool> _openNotePreview(
    Note initialNote, {
    BuildContext? previewContext,
    bool openDetail = true,
    bool showOpenNoteButton = false,
  }) async {
    final financialList = context
        .read<NotesCubit>()
        .state
        .lists
        .where((list) => list.id == initialNote.boardId)
        .firstOrNull;
    if (financialList?.canEdit == false) {
      await _readNote(initialNote);
      return false;
    }
    if (financialList?.isFinancial == true) {
      if (await _selectList(financialList!.id) && mounted) {
        await _openFinancialEditor(note: initialNote);
      }
      return false;
    }
    _playBoardTapSound();
    HapticFeedback.lightImpact();
    final cubit = context.read<NotesCubit>();
    final currentUser = context.read<AuthRepository>().currentUser;

    Note latestNote(NotesState state) =>
        [
          ...state.notes,
          ...state.pinnedNotes,
          ...state.reminderNotes,
        ].where((note) => note.id == initialNote.id).firstOrNull ??
        initialNote;

    final reminderNotifications = widget.notificationsController;
    if (initialNote.reminderAt != null && reminderNotifications != null) {
      await reminderNotifications.load(includeCompleted: true);
      if (!mounted) return false;
    }
    final shouldOpen = await showNotePreviewDialog(
      isReminderCompleted: (note) =>
          note.reminderAt != null &&
          (reminderNotifications?.isReminderCompleted(
                note.id,
                note.reminderAt!,
              ) ??
              false),
      onCompleteReminder: reminderNotifications == null
          ? null
          : (note) async {
              if (!widget.listProtectionController.canAccess(note.boardId)) {
                throw const NotesPersistenceFailure();
              }
              await reminderNotifications.completeScheduledReminder(
                note.id,
                note.reminderAt!,
              );
            },
      onAnalyze:
          widget.listProtectionController.isProtected(initialNote.boardId)
          ? null
          : ([tip]) => _openAssistant(
              tip: tip,
              sourceListId: initialNote.boardId,
              noteId: initialNote.id,
            ),
      context: previewContext ?? context,
      showOpenNoteButton: showOpenNoteButton,
      noteChanges: cubit.stream,
      onHistory: (historyContext) => showNoteHistorySheet(
        context: historyContext,
        currentNote: () => latestNote(cubit.state),
        load: () => cubit.loadNoteHistory(latestNote(cubit.state).id),
        restore: (current, version) async {
          if (!widget.listProtectionController.canAccess(current.boardId)) {
            throw const NotesPersistenceFailure();
          }
          await cubit.restoreNoteVersion(current, version);
        },
        protectionChanges: widget.listProtectionController,
        canAccess: () => widget.listProtectionController.canAccess(
          latestNote(cubit.state).boardId,
        ),
      ),
      noteProvider: () => latestNote(cubit.state),
      assigneesProvider: () {
        final note = latestNote(cubit.state);
        return cubit.state.lists
                .where((list) => list.id == note.boardId)
                .firstOrNull
                ?.collaborators ??
            const <ListCollaborator>[];
      },
      onSave: (note, draft) => cubit.editNote(note, draft),
      onDelete: cubit.deleteNote,
      cardBuilder:
          (
            dialogContext,
            editAssignee,
            editAttachment,
            editTarget,
            saveInline,
            closeButton,
          ) => BlocBuilder<NotesCubit, NotesState>(
            bloc: cubit,
            buildWhen: (previous, current) {
              final previousNote = latestNote(previous);
              final currentNote = latestNote(current);
              final previousList = previous.lists
                  .where((list) => list.id == previousNote.boardId)
                  .firstOrNull;
              final currentList = current.lists
                  .where((list) => list.id == currentNote.boardId)
                  .firstOrNull;
              return previousNote != currentNote ||
                  previousList != currentList ||
                  previous.isSaving != current.isSaving;
            },
            builder: (context, state) {
              final note = latestNote(state);
              final sourceList = state.lists
                  .where((list) => list.id == note.boardId)
                  .firstOrNull;
              final collaborators =
                  sourceList?.collaborators ?? const <ListCollaborator>[];
              final signedInUserId = currentUser?.id;
              final reactionAuthorNames = <String, String>{
                for (final person in collaborators)
                  person.uid: person.displayName.trim().isNotEmpty
                      ? person.displayName.trim()
                      : person.email.trim(),
                ?signedInUserId: 'Tú',
                localNoteReactionUserId: 'Tú',
              };
              final assignee = resolveNoteAssignee(note, collaborators);
              final normalizedAuthorName = note.authorName.trim().toLowerCase();
              final author = collaborators
                  .where(
                    (person) =>
                        person.displayName.trim().toLowerCase() ==
                        normalizedAuthorName,
                  )
                  .firstOrNull;
              final currentUserPhoto =
                  currentUser?.displayName.trim().toLowerCase() ==
                      normalizedAuthorName
                  ? currentUser?.photoUrl?.trim()
                  : null;
              final collaboratorPhoto = author?.photoUrl?.trim();
              return PostItCard(
                topRightOverlay: closeButton,
                note: note,
                layout: PostItCardLayout.large,
                enableHero: false,
                originListName: sourceList?.name,
                assignee: assignee,
                assignees: resolveNoteAssignees(note, collaborators),
                authorPhotoUrl: currentUserPhoto?.isNotEmpty == true
                    ? currentUserPhoto
                    : collaboratorPhoto,
                currentUserId: signedInUserId,
                reactionAuthorNames: reactionAuthorNames,
                isSavingReaction: state.isSaving,
                onToggleReaction: (emoji) {
                  HapticFeedback.selectionClick();
                  return cubit.toggleReaction(note, emoji, signedInUserId);
                },
                onToggle: () {
                  HapticFeedback.selectionClick();
                  cubit.toggleNote(note);
                },
                onPin: () {
                  _playBoardTapSound();
                  HapticFeedback.lightImpact();
                  cubit.togglePin(note);
                },
                onOpen: () {},
                onAssigneeTap: editAssignee,
                attachmentLoader: note.photoAttachments.isEmpty
                    ? null
                    : (attachmentId) =>
                          cubit.loadAttachment(note, attachmentId),
                inlineEditTarget: editTarget,
                onInlineSave: saveInline,
                onChecklistToggle: (item) {
                  HapticFeedback.selectionClick();
                  cubit.toggleChecklistItem(note, item);
                },
              );
            },
          ),
    );
    if (!mounted || !shouldOpen) return false;
    if (openDetail) _openNote(latestNote(cubit.state));
    return true;
  }

  Future<void> _openEditor({
    Note? note,
    Note? initialNote,
    ReminderScheduleSelection? schedule,
    BuildContext? editorContext,
  }) async {
    if (context.read<NotesCubit>().state.selectedList?.isFinancial == true) {
      await _openFinancialEditor(note: note, editorContext: editorContext);
      return;
    }
    final destination = context.read<NotesCubit>().state.selectedList;
    final currentUser = context.read<AuthRepository>().currentUser;
    final assignees = context
        .read<NotesCubit>()
        .state
        .selectedList
        ?.collaborators;
    final defaultAuthorName = currentUser == null
        ? 'Invitado'
        : currentUser.displayName.trim().isNotEmpty
        ? currentUser.displayName.trim()
        : currentUser.email.trim();
    final availableAssignees = assignees ?? const <ListCollaborator>[];
    final draft = note == null
        ? await showCreateNoteDialog(
            context: editorContext ?? context,
            defaultAuthorName: defaultAuthorName,
            showAuthorField: currentUser == null,
            assignees: availableAssignees,
            initialNote: initialNote,
            initialSchedule: schedule,
            suggest:
                currentUser == null ||
                    destination == null ||
                    widget.listProtectionController.isProtected(destination.id)
                ? null
                : (seed) async => (await _openAssistant(
                    compose: AssistantMode.draft,
                    initialPrompt: seed,
                  ))?.draft,
          )
        : await showNoteEditor(
            context,
            note: note,
            defaultAuthorName: defaultAuthorName,
            showAuthorField: currentUser == null,
            assignees: availableAssignees,
          );
    if (draft == null || !mounted) return;
    final cubit = context.read<NotesCubit>();
    final selected = cubit.state.selectedList;
    if (destination == null ||
        selected?.id != destination.id ||
        !selected!.canEdit ||
        selected.isEncryptionKeyPending ||
        !widget.listProtectionController.canAccess(destination.id) ||
        context.read<AuthRepository>().currentUser?.id != currentUser?.id) {
      return;
    }
    if (note == null) {
      await cubit.createNote(draft);
    } else {
      await cubit.editNote(note, draft);
    }
  }

  Future<bool?> _openFinancialEditor({
    Note? note,
    NoteAttachment? initialReceipt,
    BuildContext? editorContext,
  }) async {
    final cubit = context.read<NotesCubit>();
    final list = cubit.state.selectedList;
    if (list == null ||
        !widget.listProtectionController.canAccess(list.id) ||
        list.isEncryptionKeyPending) {
      return null;
    }
    if (!list.canEdit) {
      if (note != null) await _readNote(note);
      return null;
    }
    if (note?.financialEntry?.isBudget == true) {
      await showFinancialBudgetDialog(
        context,
        onAnalyze: (selection, [tip]) =>
            _analyzeBudget(list.id, selection, tip),
        currency: note!.financialEntry!.currency,
        notes: cubit.state.notes,
        month: note.financialEntry!.period == 'all'
            ? null
            : note.financialEntry!.period,
        save: (draft, existing) =>
            cubit.saveFinancialEntry(list.id, draft, existing: existing),
      );
      return null;
    }
    return showFinancialEntryEditor(
      initialReceipt: initialReceipt,
      context: editorContext ?? context,
      list: list,
      author:
          context.read<AuthRepository>().currentUser?.displayName ?? 'Invitado',
      note: note,
      attachmentLoader: note == null
          ? null
          : (id) => cubit.loadAttachment(note, id),
      onDelete: note == null ? null : () => cubit.deleteFinancialEntry(note),
      onHistory: note == null
          ? null
          : () => showNoteHistorySheet(
              context: editorContext ?? context,
              currentNote: () =>
                  cubit.state.notes
                      .where((item) => item.id == note.id)
                      .firstOrNull ??
                  note,
              load: () => cubit.loadNoteHistory(note.id),
              restore: (current, version) =>
                  cubit.restoreNoteVersion(current, version),
              protectionChanges: widget.listProtectionController,
              canAccess: () =>
                  widget.listProtectionController.canAccess(list.id),
            ),
      onSave: (draft) =>
          cubit.saveFinancialEntry(list.id, draft, existing: note),
    );
  }

  void _openNewNoteEditor() {
    _playBoardTapSound();
    unawaited(_openEditor());
  }

  List<_NoteTemplate> get _noteTemplates => const [
    _NoteTemplate(
      label: 'Tarea',
      description: 'Organiza pendientes',
      icon: Icons.task_alt_rounded,
      title: 'Nueva tarea',
      category: NoteCategory.work,
    ),
    _NoteTemplate(
      label: 'Compra',
      description: 'No olvides nada',
      icon: Icons.shopping_cart_outlined,
      title: 'Lista de compras',
      category: NoteCategory.shopping,
      checklist: ['Producto', 'Producto'],
    ),
    _NoteTemplate(
      label: 'Idea',
      description: 'Captúrala al vuelo',
      icon: Icons.lightbulb_outline_rounded,
      title: 'Nueva idea',
      category: NoteCategory.ideas,
    ),
    _NoteTemplate(
      label: 'Reunión',
      description: 'Objetivo y acuerdos',
      icon: Icons.groups_2_outlined,
      title: 'Reunión',
      content: 'Objetivo:\n\nNotas:\n\nPróximos pasos:',
      category: NoteCategory.work,
    ),
    _NoteTemplate(
      label: 'Checklist',
      description: 'Paso a paso',
      icon: Icons.checklist_rounded,
      title: 'Checklist',
      checklist: ['Pendiente'],
    ),
  ];

  void _openTemplate(_NoteTemplate template) {
    _playBoardTapSound();
    final now = DateTime.now();
    final author = context.read<AuthRepository>().currentUser;
    final authorName = author == null
        ? 'Invitado'
        : author.displayName.trim().isNotEmpty
        ? author.displayName.trim()
        : author.email.trim();
    unawaited(
      _openEditor(
        initialNote: Note(
          id: 'new-note-template',
          boardId: '',
          title: template.title,
          content: template.content,
          color: NoteColor.yellow,
          authorName: authorName,
          category: template.category,
          checklist: [
            for (var index = 0; index < template.checklist.length; index++)
              NoteChecklistItem(
                id: 'template-$index',
                text: template.checklist[index],
                isCompleted: false,
              ),
          ],
          isCompleted: false,
          positionX: 0,
          positionY: 0,
          createdAt: now,
          updatedAt: now,
        ),
      ),
    );
  }

  Future<bool> _createList({AssistantListDraft? proposal}) async {
    final auth = context.read<AuthRepository>(), uid = auth.currentUser?.id;
    final cubit = context.read<NotesCubit>();
    final previousIds = cubit.state.lists.map((l) => l.id).toSet();
    final result = await showDialog<_CreateListResult>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.4),
      builder: (_) => _CreateListDialog(
        proposal: proposal,
        suggest: uid == null
            ? null
            : (seed) async => (await _openAssistant(
                compose: AssistantMode.list,
                initialPrompt: seed,
              ))?.listDraft,
        customTypes: context
            .read<NotesCubit>()
            .state
            .lists
            .where(
              (list) =>
                  list.configuration.type == NoteListType.custom &&
                  !list.isEncryptionKeyPending &&
                  widget.listProtectionController.canAccess(list.id),
            )
            .map((list) => list.configuration.customTypeName)
            .whereType<String>()
            .toSet()
            .toList(),
      ),
    );
    if (result == null || !mounted || auth.currentUser?.id != uid) return false;
    widget.listProtectionController.lockAll();
    await context.read<NotesCubit>().createList(
      result.name,
      configuration: result.configuration,
    );
    if (mounted && (_categoryFilter != null || _assigneeFilterUid != null)) {
      _update(() {
        _categoryFilter = null;
        _assigneeFilterUid = null;
      });
    }
    return !previousIds.contains(cubit.state.selectedListId) &&
        cubit.state.selectedList != null;
  }

  Future<void> _openListReorder() async {
    final cubit = context.read<NotesCubit>();
    final lists = List<NoteList>.of(cubit.state.lists);
    if (lists.length < 2) return;
    final orderedIds = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.24),
      builder: (_) => _ReorderListsSheet(
        lists: lists,
        selectedListId: cubit.state.selectedListId,
      ),
    );
    if (orderedIds == null || !mounted) return;
    await cubit.reorderLists(orderedIds);
  }

  Future<void> _openCollaborators(NoteList? list) async {
    if (list == null) return;
    final authRepository = context.read<AuthRepository>();
    if (authRepository.currentUser == null) {
      final openProfile = await showDialog<bool>(
        context: context,
        builder: (context) => LiquidAlertDialog(
          title: const Text('Inicia sesión para compartir'),
          content: const Text(
            'Conecta tu cuenta de Google para invitar por correo y mantener '
            'la lista sincronizada entre todos los colaboradores.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Ahora no'),
            ),
            FilledButton.icon(
              key: const ValueKey('share-sign-in-button'),
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.login_rounded),
              label: const Text('Iniciar sesión'),
            ),
          ],
        ),
      );
      if (openProfile == true && mounted) _openProfile();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (_) => BlocProvider<NotesCubit>.value(
        value: context.read<NotesCubit>(),
        child: _CollaboratorsDialog(initialList: list),
      ),
    );
  }

  Future<void> _openBackgroundPicker() async {
    final cubit = context.read<NotesCubit>();
    final list = cubit.state.selectedList;
    if (_scope == _BoardScope.list && list == null) return;
    final aggregateScope = switch (_scope) {
      _BoardScope.assignedToMe => AggregateBoardScope.assignedToMe,
      _BoardScope.pinned => AggregateBoardScope.pinned,
      _BoardScope.withReminder => AggregateBoardScope.withReminder,
      _BoardScope.list => null,
    };
    final appearance = await showListBackgroundPicker(
      context,
      initialAppearance: switch (_scope) {
        _BoardScope.assignedToMe =>
          cubit.state.aggregateBoardAppearances.assignedToMe,
        _BoardScope.pinned => cubit.state.aggregateBoardAppearances.pinned,
        _BoardScope.withReminder =>
          cubit.state.aggregateBoardAppearances.withReminder,
        _BoardScope.list => list!.appearance,
      },
    );
    if (appearance == null || !mounted) return;
    if (aggregateScope != null) {
      await cubit.updateAggregateBoardAppearance(aggregateScope, appearance);
      return;
    }
    await cubit.updateListAppearance(appearance);
  }

  Future<void> _renameList() async {
    final cubit = context.read<NotesCubit>();
    final list = cubit.state.selectedList;
    if (list == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _EditListNameDialog(initialName: list.name),
    );
    if (name == null || !mounted) return;
    await cubit.updateSelectedList(name);
  }

  Future<void> _deleteList() async {
    final cubit = context.read<NotesCubit>();
    final list = cubit.state.selectedList;
    if (list == null) return;
    final isOnlyList = cubit.state.lists.length == 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => LiquidAlertDialog(
        title: const Text('Eliminar lista'),
        content: Text(
          'Se eliminará “${list.name}” junto con todas sus notas. '
          'Esta acción no se puede deshacer.'
          '${isOnlyList ? ' Como es tu única lista, se creará una lista vacía para que puedas seguir usando NockNock.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-list-button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar definitivamente'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final deleted = await cubit.deleteSelectedList();
      if (deleted) {
        unawaited(widget.viewModeController.forgetList(list.id));
        await widget.listProtectionController.forgetList(list.id);
        if (mounted &&
            (_categoryFilter != null || _assigneeFilterUid != null)) {
          _update(() {
            _categoryFilter = null;
            _assigneeFilterUid = null;
          });
        }
      }
    }
  }

  void _openSettings() {
    final authRepository = context.read<AuthRepository>();
    final notesCubit = context.read<NotesCubit>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _assistantSurface(
          'Configuración',
          SettingsPage(
            authRepository: authRepository,
            onOpenProfile: _openProfile,
            onOpenHomeWidgets: widget.homeWidgets?.supported == true
                ? () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _assistantSurface(
                          'Widgets de inicio',
                          HomeWidgetSettingsPage(
                            controller: widget.homeWidgets!,
                            lists: notesCubit.state.lists,
                          ),
                        ),
                      ),
                    );
                  }
                : null,
            onClearLocalData: notesCubit.clearLocalData,
            notificationsController: widget.notificationsController,
            onOpenNotifications: widget.notificationsController == null
                ? null
                : _openNotifications,
          ),
        ),
      ),
    );
  }

  Future<void> _refreshTrashCount() async {
    final generation = ++_trashCountGeneration;
    final auth = context.read<AuthRepository>();
    final userId = auth.currentUser?.id;
    _update(() => _trashCount = null);
    try {
      final notes = await context.read<NotesCubit>().fetchTrash();
      if (!mounted ||
          generation != _trashCountGeneration ||
          auth.currentUser?.id != userId) {
        return;
      }
      _update(() => _trashCount = notes.length);
    } catch (_) {
      // An unavailable count must not look like an empty trash.
      if (mounted && generation == _trashCountGeneration) {
        _update(() => _trashCount = null);
      }
    }
  }

  Future<void> _openTrash() async {
    final cubit = context.read<NotesCubit>();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _assistantSurface('Papelera', TrashPage(cubit: cubit)),
      ),
    );
    if (mounted) await _refreshTrashCount();
  }

  void _restoreBoardPreferences([String? listId]) {
    if (!mounted) return;
    final activeListId =
        listId ?? context.read<NotesCubit>().state.selectedListId;
    final restoredFilter = widget.viewModeController.filterFor(activeListId);
    final restoredViewMode = widget.viewModeController.viewModeFor(
      activeListId,
    );
    final restoredCompletedSectionExpanded = widget.viewModeController
        .completedSectionExpandedFor(activeListId);
    _activePreferenceListId = activeListId;
    if (_filter == restoredFilter &&
        _viewMode == restoredViewMode &&
        _completedSectionExpanded == restoredCompletedSectionExpanded) {
      return;
    }
    _update(() {
      _filter = restoredFilter;
      _viewMode = restoredViewMode;
      _completedSectionExpanded = restoredCompletedSectionExpanded;
    });
  }

  void _restoreListProtectionState() {
    if (mounted) _update(() {});
  }

  void _scheduleActiveListProtectionSync(NotesState _) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentState = context.read<NotesCubit>().state;
      final showsSelectedList = _scope == _BoardScope.list;
      final list = showsSelectedList ? currentState.selectedList : null;
      widget.listProtectionController.setActiveList(list?.id, name: list?.name);
    });
  }

  void _scheduleAutomaticUnlock(NoteList list) {
    if (!_automaticUnlockAttemptedListIds.add(list.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.listProtectionController.canAccess(list.id)) {
        return;
      }
      await widget.listProtectionController.unlock(
        list.id,
        listName: list.name,
      );
    });
  }

  Future<void> _toggleListProtection() async {
    final list = context.read<NotesCubit>().state.selectedList;
    if (list == null) return;
    final wasProtected = widget.listProtectionController.isProtected(list.id);
    final result = await widget.listProtectionController.setProtection(
      list.id,
      enabled: !wasProtected,
      listName: list.name,
    );
    if (!mounted) return;
    final platform = Theme.of(context).platform;
    if (result == ListProtectionResult.success) {
      _automaticUnlockAttemptedListIds.add(list.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wasProtected
                ? 'Protección biométrica desactivada.'
                : 'Lista protegida con ${listBiometricMethodLabel(platform)}.',
          ),
        ),
      );
      return;
    }
    if (result == ListProtectionResult.unavailable) {
      await showDialog<void>(
        context: context,
        builder: (context) => LiquidAlertDialog(
          title: const Text('Biometría no disponible'),
          content: Text(
            '${listBiometricSetupInstruction(platform)} en los ajustes del '
            'dispositivo para proteger esta lista.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
    } else if (result == ListProtectionResult.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pudimos comprobar tu identidad. Inténtalo nuevamente.',
          ),
        ),
      );
    }
  }

  void _changeFilter(NoteFilter value) {
    if (_filter == value &&
        _categoryFilter == null &&
        _assigneeFilterUid == null) {
      return;
    }
    _playBoardTapSound();
    _withoutNoteEntrances(
      () => _update(() {
        _filter = value;
        _categoryFilter = null;
        _assigneeFilterUid = null;
      }),
    );
    if (_scope == _BoardScope.list) {
      final listId = context.read<NotesCubit>().state.selectedListId;
      unawaited(widget.viewModeController.setFilter(listId, value));
    }
  }

  void _changeCompletedSectionExpansion(bool expanded) {
    if (_completedSectionExpanded == expanded) return;
    _playBoardTapSound();
    _update(() => _completedSectionExpanded = expanded);
    if (_scope == _BoardScope.list) {
      final listId = context.read<NotesCubit>().state.selectedListId;
      unawaited(
        widget.viewModeController.setCompletedSectionExpanded(listId, expanded),
      );
    }
  }

  void _changeCategoryFilter(NoteCategory? value) {
    if (_categoryFilter == value && _assigneeFilterUid == null) return;
    _playBoardTapSound();
    _withoutNoteEntrances(
      () => _update(() {
        _categoryFilter = value;
        _assigneeFilterUid = null;
      }),
    );
  }

  void _changeAssigneeFilter(String? uid) {
    if (_assigneeFilterUid == uid) return;
    _playBoardTapSound();
    _withoutNoteEntrances(() => _update(() => _assigneeFilterUid = uid));
  }

  void _clearFacetFilters() {
    if (_categoryFilter == null && _assigneeFilterUid == null) return;
    _playBoardTapSound();
    _withoutNoteEntrances(
      () => _update(() {
        _categoryFilter = null;
        _assigneeFilterUid = null;
      }),
    );
  }

  void _changeViewMode(BoardViewMode value) {
    if (_viewMode == value) return;
    _playBoardTapSound();
    _withoutNoteEntrances(() => _update(() => _viewMode = value));
    if (_scope == _BoardScope.list) {
      final listId = context.read<NotesCubit>().state.selectedListId;
      unawaited(widget.viewModeController.setViewMode(listId, value));
    }
  }

  void _withoutNoteEntrances(VoidCallback update) {
    _animateNoteEntrances = false;
    final epoch = ++_noteEntranceSuppressionEpoch;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!disableAnimations) {
      _contentTransitionController.forward(from: 0);
    }
    update();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _noteEntranceSuppressionEpoch) return;
      _animateNoteEntrances = true;
      if (disableAnimations) {
        _contentTransitionController.value = 1;
      }
    });
  }

  void _openProfile() {
    final authRepository = context.read<AuthRepository>();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RepositoryProvider<AuthRepository>.value(
          value: authRepository,
          child: _assistantSurface(
            'Perfil',
            ProfilePage(themeController: widget.themeController),
          ),
        ),
      ),
    );
  }

  Future<void> _openNotifications() async {
    final controller = widget.notificationsController;
    if (controller == null) return;
    final notification = await Navigator.of(context).push<AppNotification>(
      MaterialPageRoute<AppNotification>(
        builder: (_) => _assistantSurface(
          'Notificaciones',
          NotificationsPage(controller: controller),
        ),
      ),
    );
    if (notification != null && mounted) {
      await _handleNotificationData(notification.data);
    }
  }

  Future<void> _handleNotificationData(Map<String, String> data) async {
    if (!mounted) return;
    final boardId = data['boardId'];
    if (boardId == null || boardId.isEmpty) return;
    final cubit = context.read<NotesCubit>();
    if (cubit.state.lists.isEmpty &&
        (cubit.state.status == NotesStatus.initial ||
            cubit.state.status == NotesStatus.loading)) {
      await cubit.stream
          .firstWhere(
            (state) =>
                state.status == NotesStatus.ready ||
                state.status == NotesStatus.failure,
          )
          .timeout(const Duration(seconds: 10), onTimeout: () => cubit.state);
    }
    if (!mounted) return;
    final didOpenList = await _selectList(boardId);
    if (!didOpenList) return;
    if (!mounted) return;
    final noteId = data['noteId'];
    if (noteId == null || noteId.isEmpty) return;
    while (mounted && cubit.state.selectedListId == boardId) {
      final note = cubit.state.notes
          .where((note) => note.id == noteId)
          .firstOrNull;
      if (note != null) {
        await _openNotePreview(note);
        return;
      }
      if (!cubit.state.hasMoreNotes) return;
      final previousCursor = cubit.state.nextNotesCursor;
      await cubit.loadMoreNotes();
      if (cubit.state.nextNotesCursor == previousCursor) return;
    }
  }
}

class _RetiringSliverFadeTransition extends StatelessWidget {
  const _RetiringSliverFadeTransition({
    required this.opacity,
    required this.sliver,
    super.key,
  });

  final Animation<double> opacity;
  final Widget sliver;

  @override
  Widget build(BuildContext context) =>
      SliverFadeTransition(opacity: opacity, sliver: sliver);
}
