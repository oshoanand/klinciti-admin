import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_exceptions.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/admin_reviews_provider.dart';

class AdminReviewsScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;

  const AdminReviewsScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<AdminReviewsScreen> createState() => _AdminReviewsScreenState();
}

class _AdminReviewsScreenState extends ConsumerState<AdminReviewsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    final clampedIndex = widget.initialTabIndex.clamp(0, 2);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: clampedIndex,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (clampedIndex == 1) {
        ref.read(adminReviewFilterProvider.notifier).state =
            const AdminReviewFilter(appealStatus: 'PENDING');
      } else {
        ref.read(adminReviewFilterProvider.notifier).state =
            const AdminReviewFilter();
      }
    });

    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      final notifier = ref.read(adminReviewFilterProvider.notifier);
      final search = _searchCtrl.text.trim();
      if (_tabController.index == 0) {
        notifier.state = AdminReviewFilter(search: search);
      } else if (_tabController.index == 1) {
        notifier.state = AdminReviewFilter(
          appealStatus: 'PENDING',
          search: search,
        );
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final current = ref.read(adminReviewFilterProvider);
      ref.read(adminReviewFilterProvider.notifier).state = current.copyWith(
        search: value.trim(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final statsAsync = ref.watch(adminReviewStatsProvider);
    final isSuperAdmin = ref.watch(isSuperAdminProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Модерация отзывов',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(
              LucideIcons.refresh_cw,
              size: 18,
              color: Color(0xFF0F172A),
            ),
            onPressed: () {
              ref.read(adminReviewsControllerProvider).refreshAll();
              ref.invalidate(adminReviewSettingsProvider);
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: const Color(0xFF0F172A),
          indicatorColor: const Color(0xFF0F172A),
          tabs: [
            const Tab(text: 'Отзывы'),
            Tab(
              text: statsAsync.maybeWhen(
                data: (s) => s.pendingAppeals > 0
                    ? 'Жалобы (${s.pendingAppeals})'
                    : 'Жалобы',
                orElse: () => 'Жалобы',
              ),
            ),
            const Tab(text: 'Настройки'),
          ],
        ),
      ),
      body: Column(
        children: [
          statsAsync.when(
            loading: () => const LinearProgressIndicator(minHeight: 2),
            error: (_, __) => const SizedBox.shrink(),
            data: (s) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  _kpiChip('Всего', '${s.total}', Colors.blueGrey),
                  _kpiChip(
                    'Премодерация',
                    '${s.pendingModeration}',
                    Colors.orange.shade800,
                  ),
                  _kpiChip(
                    'Жалобы',
                    '${s.pendingAppeals}',
                    Colors.red.shade700,
                  ),
                  _kpiChip('Флаги', '${s.flaggedActive}', Colors.deepOrange),
                  _kpiChip('Удаленные', '${s.deletedCount}', Colors.purple),
                  _kpiChip(
                    'Мастера ★',
                    s.avgWorkerRating,
                    Colors.amber.shade800,
                  ),
                  _kpiChip(
                    'Клиенты ★',
                    s.avgCustomerRating,
                    Colors.teal.shade700,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildReviewsTab(isSuperAdmin: isSuperAdmin),
                _buildReviewsTab(isSuperAdmin: isSuperAdmin, appealsView: true),
                _buildSettingsTab(isSuperAdmin: isSuperAdmin),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiChip(String label, String value, Color color) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text('$label: ', style: TextStyle(fontSize: 12, color: color)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewsTab({
    required bool isSuperAdmin,
    bool appealsView = false,
  }) {
    final filter = ref.watch(adminReviewFilterProvider);
    final listAsync = ref.watch(adminReviewsListProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Поиск по имени, тексту или ID заказа...',
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(LucideIcons.x, size: 16),
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                        setState(() {});
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
          ),
        ),
        if (!appealsView)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                _filterChip(
                  'Все',
                  filter.status == 'ALL' &&
                      !filter.flaggedOnly &&
                      !filter.includeDeleted &&
                      filter.direction == 'ALL',
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      AdminReviewFilter(search: filter.search),
                ),
                _filterChip(
                  'Премодерация',
                  filter.status == 'PENDING_MODERATION',
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        status: 'PENDING_MODERATION',
                        flaggedOnly: false,
                        includeDeleted: false,
                      ),
                ),
                _filterChip(
                  'Тревожные',
                  filter.flaggedOnly,
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        status: 'ALL',
                        flaggedOnly: true,
                        includeDeleted: false,
                      ),
                ),
                _filterChip(
                  'Скрытые',
                  filter.status == 'HIDDEN' && !filter.includeDeleted,
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        status: 'HIDDEN',
                        flaggedOnly: false,
                        includeDeleted: false,
                      ),
                ),
                _filterChip(
                  'Вкл. удаленные',
                  filter.includeDeleted,
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        status: 'ALL',
                        flaggedOnly: false,
                        includeDeleted: !filter.includeDeleted,
                      ),
                ),
                _filterChip(
                  'Клиент → Мастер',
                  filter.direction == 'CUSTOMER_TO_WORKER',
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        direction: filter.direction == 'CUSTOMER_TO_WORKER'
                            ? 'ALL'
                            : 'CUSTOMER_TO_WORKER',
                      ),
                ),
                _filterChip(
                  'Мастер → Клиент',
                  filter.direction == 'WORKER_TO_CUSTOMER',
                  () => ref.read(adminReviewFilterProvider.notifier).state =
                      filter.copyWith(
                        direction: filter.direction == 'WORKER_TO_CUSTOMER'
                            ? 'ALL'
                            : 'WORKER_TO_CUSTOMER',
                      ),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: const Color(0xFF0F172A),
            onRefresh: () async {
              ref.read(adminReviewsControllerProvider).refreshAll();
            },
            child: listAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ApiException.fromDioException(e).message,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () => ref
                            .read(adminReviewsControllerProvider)
                            .refreshAll(),
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (reviews) {
                if (reviews.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Text(
                          appealsView
                              ? 'Открытых жалоб нет'
                              : 'Отзывов по фильтру не найдено',
                          style: const TextStyle(color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  );
                }
                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  itemCount: reviews.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) => _AdminReviewCard(
                    review: reviews[i],
                    isSuperAdmin: isSuperAdmin,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _buildSettingsTab({required bool isSuperAdmin}) {
    final settingsAsync = ref.watch(adminReviewSettingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) =>
          Center(child: Text(ApiException.fromDioException(e).message)),
      data: (s) {
        Future<void> updateField(Map<String, dynamic> patch) async {
          if (!isSuperAdmin) return;
          try {
            final msg = await ref
                .read(adminReviewsControllerProvider)
                .updateSettings(patch);
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(msg),
                  backgroundColor: const Color(0xFF059669),
                ),
              );
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(ApiException.fromDioException(e).message),
                  backgroundColor: const Color(0xFFDC2626),
                ),
              );
            }
          }
        }

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (!isSuperAdmin)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Text(
                  'Только главный администратор (ADMINISTRATOR) может изменять глобальные правила отзывов.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
                ),
              ),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Система отзывов включена'),
                    value: s.isEnabled,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'is_enabled': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Отзывы Заказчик → Мастер'),
                    value: s.allowCustomerToWorker,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'allow_customer_to_worker': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Приватные отзывы Мастер → Заказчик'),
                    value: s.allowWorkerToCustomer,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'allow_worker_to_customer': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Только после полной оплаты заказа'),
                    subtitle: const Text(
                      'Блокирует отзывы до PAID / CASH_CONFIRMED',
                    ),
                    value: s.requireFullPayment,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'require_full_payment': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Двойной слепой режим'),
                    subtitle: const Text(
                      'Публикация после ответа обеих сторон или истечения окна',
                    ),
                    value: s.doubleBlindEnabled,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'double_blind_enabled': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Премодерация всех отзывов'),
                    subtitle: const Text(
                      'Новые отзывы требуют ручного одобрения',
                    ),
                    value: s.preModerationEnabled,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'pre_moderation_enabled': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text(
                      'Обязательный комментарий при низкой оценке',
                    ),
                    value: s.requireCommentOnLowRating,
                    onChanged: isSuperAdmin
                        ? (v) =>
                              updateField({'require_comment_on_low_rating': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Разрешить публичный ответ мастера'),
                    value: s.allowWorkerReply,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'allow_worker_reply': v})
                        : null,
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Разрешить обжалование отзывов'),
                    value: s.allowAppeals,
                    onChanged: isSuperAdmin
                        ? (v) => updateField({'allow_appeals': v})
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Окно подачи отзыва (дней)',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DropdownButton<int>(
                          value:
                              [7, 14, 30, 60, 90].contains(s.reviewWindowDays)
                              ? s.reviewWindowDays
                              : 14,
                          items: const [7, 14, 30, 60, 90]
                              .map(
                                (d) => DropdownMenuItem(
                                  value: d,
                                  child: Text('$d дн.'),
                                ),
                              )
                              .toList(),
                          onChanged: isSuperAdmin
                              ? (v) {
                                  if (v != null) {
                                    updateField({'review_window_days': v});
                                  }
                                }
                              : null,
                        ),
                      ],
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Автофлаг тревоги при оценке до',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DropdownButton<int>(
                          value: s.autoFlagMaxRating.clamp(1, 4),
                          items: const [1, 2, 3, 4]
                              .map(
                                (stars) => DropdownMenuItem(
                                  value: stars,
                                  child: Text('$stars ★'),
                                ),
                              )
                              .toList(),
                          onChanged: isSuperAdmin
                              ? (v) {
                                  if (v != null) {
                                    updateField({'auto_flag_max_rating': v});
                                  }
                                }
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AdminReviewCard extends ConsumerWidget {
  final AdminReviewModel review;
  final bool isSuperAdmin;

  const _AdminReviewCard({required this.review, required this.isSuperAdmin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dirLabel = review.isCustomerToWorker
        ? 'Клиент → Мастер'
        : 'Мастер → Клиент (приватно)';
    final dateStr = DateFormat('dd.MM.yyyy HH:mm')
        .format(review.createdAt.toLocal());

    return Card(
      elevation: 0,
      color: review.isSoftDeleted ? const Color(0xFFFAF5FF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: review.isSoftDeleted
              ? Colors.purple.shade200
              : (review.isFlagged
                    ? Colors.red.shade300
                    : const Color(0xFFE2E8F0)),
          width: review.isFlagged ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$dirLabel • ${review.rating} ★',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                _statusBadge(review.status),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Заказ #${review.shortJobId} • $dateStr',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 4),
            Text(
              'От: ${review.reviewerName}  →  Кому: ${review.revieweeName}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF334155),
              ),
            ),

            // Status metadata pills
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (review.isSoftDeleted)
                  _metaPill('Удален автором', Colors.purple),
                if (review.isEdited)
                  _metaPill('Отредактирован', Colors.blueGrey),
                if (!review.isRevealed)
                  _metaPill('Слепой режим (скрыт)', Colors.indigo),
                if (review.excludeFromRating)
                  _metaPill('Исключен из рейтинга', Colors.deepPurple),
                if (review.isPinned) _metaPill('Закреплен', Colors.teal),
              ],
            ),

            if (review.tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: review.tags
                    .map(
                      (code) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          kAdminReviewTagLabels[code] ?? code,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],

            if (review.comment != null && review.comment!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                review.comment!,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF0F172A),
                  height: 1.35,
                ),
              ),
            ],

            if (review.replyText != null && review.replyText!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _calloutBox(
                title: review.replyHidden
                    ? 'Ответ мастера (СКРЫТ МОДЕРАТОРОМ)'
                    : 'Ответ мастера',
                body: review.replyText!,
                bg: review.replyHidden
                    ? Colors.grey.shade100
                    : const Color(0xFFF8FAFC),
                border: const Color(0xFFE2E8F0),
              ),
            ],

            if (review.adminReplyText != null &&
                review.adminReplyText!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _calloutBox(
                title: 'Официальный ответ Klinciti (удаление заблокировано)',
                body: review.adminReplyText!,
                bg: const Color(0xFFEFF6FF),
                border: const Color(0xFFBFDBFE),
              ),
            ],

            if (review.adminNote != null && review.adminNote!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _calloutBox(
                title: 'Внутренняя заметка модератора',
                body: review.adminNote!,
                bg: const Color(0xFFFFFBEB),
                border: const Color(0xFFFDE68A),
              ),
            ],

            if (review.appealStatus != 'NONE') ...[
              const SizedBox(height: 8),
              _calloutBox(
                title:
                    'Жалоба (${review.appealStatus}) • ${kAdminAppealReasonLabels[review.appealReason] ?? review.appealReason ?? ''}',
                body: [
                  if (review.appealDetails != null &&
                      review.appealDetails!.isNotEmpty)
                    review.appealDetails!,
                  if (review.appealResolutionNote != null &&
                      review.appealResolutionNote!.isNotEmpty)
                    'Решение: ${review.appealResolutionNote!}',
                ].join('\n'),
                bg: review.appealStatus == 'PENDING'
                    ? Colors.red.shade50
                    : const Color(0xFFF1F5F9),
                border: review.appealStatus == 'PENDING'
                    ? Colors.red.shade200
                    : const Color(0xFFCBD5E1),
              ),
            ],

            const SizedBox(height: 12),

            // Moderation Action Row
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (review.isSoftDeleted)
                  FilledButton.tonalIcon(
                    onPressed: () => _runAction(
                      context,
                      () => ref
                          .read(adminReviewsControllerProvider)
                          .moderateReview(review.id, {
                            'restoreDeleted': true,
                            'status': 'PUBLISHED',
                            'isRevealed': true,
                          }),
                    ),
                    icon: const Icon(LucideIcons.rotate_ccw, size: 15),
                    label: const Text('Восстановить'),
                  )
                else if (review.status != 'PUBLISHED' || !review.isRevealed)
                  FilledButton.tonal(
                    onPressed: () => _runAction(
                      context,
                      () => ref
                          .read(adminReviewsControllerProvider)
                          .moderateReview(review.id, {
                            'status': 'PUBLISHED',
                            'isRevealed': true,
                            'isFlagged': false,
                          }),
                    ),
                    child: const Text('Опубликовать'),
                  ),
                if (!review.isSoftDeleted && review.status != 'HIDDEN')
                  OutlinedButton(
                    onPressed: () => _runAction(
                      context,
                      () => ref
                          .read(adminReviewsControllerProvider)
                          .moderateReview(review.id, {'status': 'HIDDEN'}),
                    ),
                    child: const Text('Скрыть'),
                  ),
                if (!review.isSoftDeleted)
                  OutlinedButton.icon(
                    onPressed: () => _showAdminReplyDialog(context, ref),
                    icon: const Icon(
                      LucideIcons.message_square_reply,
                      size: 15,
                    ),
                    label: Text(
                      review.adminReplyText != null
                          ? 'Изм. ответ'
                          : 'Ответ админа',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _showEditModerateDialog(context, ref),
                  icon: const Icon(LucideIcons.sliders_horizontal, size: 15),
                  label: const Text('Редактировать'),
                ),
                if (review.appealStatus == 'PENDING')
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                    ),
                    onPressed: () => _showResolveAppealDialog(context, ref),
                    child: const Text('Решить жалобу'),
                  ),
                if (isSuperAdmin)
                  IconButton(
                    tooltip: 'Удалить навсегда',
                    icon: const Icon(
                      LucideIcons.trash,
                      color: Color(0xFFDC2626),
                      size: 19,
                    ),
                    onPressed: () => _confirmHardDelete(context, ref),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(String status) {
    Color color;
    switch (status) {
      case 'PUBLISHED':
        color = const Color(0xFF059669);
        break;
      case 'PENDING_MODERATION':
        color = const Color(0xFFD97706);
        break;
      case 'HIDDEN':
        color = Colors.blueGrey;
        break;
      default:
        color = const Color(0xFFDC2626);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  Widget _metaPill(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }

  Widget _calloutBox({
    required String title,
    required String body,
    required Color bg,
    required Color border,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF334155),
            ),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              body,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF0F172A)),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _runAction(
    BuildContext context,
    Future<String> Function() action,
  ) async {
    try {
      final msg = await action();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ApiException.fromDioException(e).message),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  Future<void> _showAdminReplyDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final ctrl = TextEditingController(text: review.adminReplyText ?? '');
    String? errText;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Официальный ответ Klinciti'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Публикуется под отзывом и автоматически блокирует его удаление автором.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 4,
                maxLength: 600,
                onChanged: (_) {
                  if (errText != null) setDialogState(() => errText = null);
                },
                decoration: InputDecoration(
                  hintText: 'Введите официальный комментарий...',
                  errorText: errText,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                if (ctrl.text.trim().length < 2) {
                  setDialogState(() => errText = 'Минимум 2 символа');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Опубликовать'),
            ),
          ],
        ),
      ),
    );

    final replyText = ctrl.text.trim();
    ctrl.dispose();

    if (ok == true && context.mounted) {
      await _runAction(
        context,
        () => ref
            .read(adminReviewsControllerProvider)
            .replyAsAdmin(reviewId: review.id, replyText: replyText),
      );
    }
  }

  Future<void> _showEditModerateDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final commentCtrl = TextEditingController(text: review.comment ?? '');
    final noteCtrl = TextEditingController(text: review.adminNote ?? '');
    bool excludeFromRating = review.excludeFromRating;
    bool isPinned = review.isPinned;
    bool isFlagged = review.isFlagged;
    bool replyHidden = review.replyHidden;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Модерация и редакция'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: commentCtrl,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Текст отзыва (очистите для удаления текста)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Внутренняя заметка администратора',
                    border: OutlineInputBorder(),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Исключить из рейтинга'),
                  value: excludeFromRating,
                  onChanged: (v) => setDialogState(() => excludeFromRating = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Закрепить отзыв сверху'),
                  value: isPinned,
                  onChanged: (v) => setDialogState(() => isPinned = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Флаг тревоги'),
                  value: isFlagged,
                  onChanged: (v) => setDialogState(() => isFlagged = v),
                ),
                if (review.replyText != null && review.replyText!.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Скрыть ответ мастера'),
                    value: replyHidden,
                    onChanged: (v) => setDialogState(() => replyHidden = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );

    final nextComment = commentCtrl.text.trim();
    final nextNote = noteCtrl.text.trim();
    commentCtrl.dispose();
    noteCtrl.dispose();

    if (saved == true && context.mounted) {
      await _runAction(
        context,
        () =>
            ref.read(adminReviewsControllerProvider).moderateReview(review.id, {
              'comment': nextComment.isEmpty ? null : nextComment,
              'adminNote': nextNote.isEmpty ? null : nextNote,
              'excludeFromRating': excludeFromRating,
              'isPinned': isPinned,
              'isFlagged': isFlagged,
              if (review.replyText != null && review.replyText!.isNotEmpty)
                'replyHidden': replyHidden,
            }),
      );
    }
  }

  Future<void> _showResolveAppealDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    String decision = 'UPHOLD_HIDE';
    final noteCtrl = TextEditingController();
    String? errText;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Решение по жалобе'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: decision,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Решение',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'UPHOLD_HIDE',
                    child: Text('Удовлетворить — скрыть отзыв'),
                  ),
                  DropdownMenuItem(
                    value: 'UPHOLD_EXCLUDE_RATING',
                    child: Text('Удовлетворить — убрать из рейтинга'),
                  ),
                  DropdownMenuItem(
                    value: 'DISMISS_KEEP',
                    child: Text('Отклонить — оставить отзыв'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => decision = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                maxLines: 3,
                maxLength: 500,
                onChanged: (_) {
                  if (errText != null) setDialogState(() => errText = null);
                },
                decoration: InputDecoration(
                  labelText: 'Комментарий к решению (отправится заявителю)',
                  errorText: errText,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                if (noteCtrl.text.trim().length < 3) {
                  setDialogState(() => errText = 'Минимум 3 символа');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Применить'),
            ),
          ],
        ),
      ),
    );

    final note = noteCtrl.text.trim();
    noteCtrl.dispose();

    if (ok == true && context.mounted) {
      await _runAction(
        context,
        () => ref
            .read(adminReviewsControllerProvider)
            .resolveAppeal(
              reviewId: review.id,
              decision: decision,
              resolutionNote: note,
            ),
      );
    }
  }

  Future<void> _confirmHardDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить отзыв навсегда?'),
        content: const Text(
          'Запись будет безвозвратно удалена из базы данных, а рейтинг пересчитается. Запись о действии останется в аудит-логе.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить навсегда'),
          ),
        ],
      ),
    );

    if (ok == true && context.mounted) {
      await _runAction(
        context,
        () => ref.read(adminReviewsControllerProvider).deleteReview(review.id),
      );
    }
  }
}
