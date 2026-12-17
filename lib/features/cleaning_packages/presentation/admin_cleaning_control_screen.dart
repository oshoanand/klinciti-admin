import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/route_names.dart';
import '../providers/admin_cleaning_provider.dart';
import 'widgets/admin_assign_worker_sheet.dart';

enum _RosterFilter { all, unassignedSla, disputed, payoutReady }

class AdminCleaningControlScreen extends ConsumerStatefulWidget {
  final String? defaultCategoryId;
  final int initialTabIndex;
  final String? initialOrderIdFilter;

  const AdminCleaningControlScreen({
    super.key,
    this.defaultCategoryId,
    this.initialTabIndex = 0,
    this.initialOrderIdFilter,
  });

  @override
  ConsumerState<AdminCleaningControlScreen> createState() =>
      _AdminCleaningControlScreenState();
}

class _AdminCleaningControlScreenState
    extends ConsumerState<AdminCleaningControlScreen>
    with SingleTickerProviderStateMixin {
  static const Color _inkPrimary = Color(0xFF0F172A);
  static const Color _inkSecondary = Color(0xFF64748B);
  static const Color _borderSubtle = Color(0xFFE2E8F0);

  late final TabController _tabCtrl;
  late final TextEditingController _rosterSearchCtrl;
  String _periodFilter = 'ALL'; // ALL | WEEKLY | MONTHLY
  _RosterFilter _rosterFilter = _RosterFilter.all;
  String _rosterSearch = '';
  bool _isPackageActionBusy = false;

  @override
  void initState() {
    super.initState();
    final safeTab = widget.initialTabIndex.clamp(0, 1);
    _tabCtrl = TabController(length: 2, vsync: this, initialIndex: safeTab);

    final initialFilter = (widget.initialOrderIdFilter ?? '').trim();
    _rosterSearch = initialFilter.toLowerCase();
    _rosterSearchCtrl = TextEditingController(text: initialFilter);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _rosterSearchCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: isError
              ? const Color(0xFFDC2626)
              : const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _openPackageWizard([AdminCleaningPackageModel? existing]) async {
    final String route = existing == null
        ? (widget.defaultCategoryId != null &&
                  widget.defaultCategoryId!.trim().isNotEmpty
              ? '${AppRoutes.cleaningPackageCreate}?categoryId=${Uri.encodeComponent(widget.defaultCategoryId!.trim())}'
              : AppRoutes.cleaningPackageCreate)
        : AppRoutes.cleaningPackageEditPath(existing.id);

    final saved = await context.push<bool>(route, extra: existing);
    if (saved == true && mounted) {
      _snack(existing == null ? 'Пакет уборки создан' : 'Пакет обновлён');
    }
  }

  Future<void> _togglePackage(
    AdminCleaningPackageModel pkg,
    bool nextActive,
  ) async {
    try {
      await ref
          .read(adminCleaningPackagesProvider.notifier)
          .togglePackageOptimistic(pkg.id, nextActive);
      _snack(
        nextActive
            ? 'Пакет «${pkg.name}» активирован'
            : 'Пакет «${pkg.name}» скрыт из каталога',
      );
    } on ApiException catch (e) {
      _snack(e.message, isError: true);
    } catch (_) {
      _snack('Не удалось изменить статус пакета', isError: true);
    }
  }

  Future<void> _duplicatePackage(AdminCleaningPackageModel pkg) async {
    if (_isPackageActionBusy) return;
    setState(() => _isPackageActionBusy = true);
    try {
      final copy = await ref
          .read(adminCleaningPackagesProvider.notifier)
          .duplicatePackage(pkg);
      if (!mounted) return;
      _snack('Создан черновик «${copy.name}»');
      await _openPackageWizard(copy);
    } on ApiException catch (e) {
      _snack(e.message, isError: true);
    } catch (_) {
      _snack('Не удалось дублировать пакет', isError: true);
    } finally {
      if (mounted) setState(() => _isPackageActionBusy = false);
    }
  }

  Future<void> _confirmDeletePackage(AdminCleaningPackageModel pkg) async {
    if (_isPackageActionBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Удалить пакет уборки?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          pkg.totalOrdersCount > 0
              ? 'Пакет «${pkg.name}» используется в ${pkg.totalOrdersCount} заказ(ах). Он будет безопасно перенесён в архив (скрыт из каталога) без потери истории.'
              : 'Пакет «${pkg.name}» не имеет заказов и будет полностью удалён.',
          style: const TextStyle(fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(pkg.totalOrdersCount > 0 ? 'В архив' : 'Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isPackageActionBusy = true);
    try {
      final result = await ref
          .read(adminCleaningPackagesProvider.notifier)
          .deletePackage(pkg.id);
      _snack(result.message);
    } on ApiException catch (e) {
      _snack(e.message, isError: true);
    } catch (_) {
      _snack('Не удалось удалить пакет', isError: true);
    } finally {
      if (mounted) setState(() => _isPackageActionBusy = false);
    }
  }

  Future<void> _openAssignSheet(AdminRosterVisitModel visit) async {
    final resultMsg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AdminAssignWorkerSheet(visit: visit),
    );
    if (resultMsg != null) {
      _snack(resultMsg);
    }
  }

  Future<void> _confirmReleasePayout(AdminRosterVisitModel visit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Выплатить мастеру за визит #${visit.visitNumber}?'),
        content: Text(
          'Мастеру ${visit.workerName ?? ""} будет переведено ${formatRubKopeks(visit.workerNetKopeks)} через T-Bank E2C (с учётом автоматического удержания долга по наличным, если он есть).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Выплатить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final msg = await ref
          .read(adminCleaningMutationProvider.notifier)
          .releaseVisitPayout(visit.id);
      _snack(msg);
    } on ApiException catch (e) {
      _snack(e.message, isError: true);
    }
  }

  Future<void> _confirmCancelPackageOrder(AdminRosterVisitModel visit) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelPackageOrderDialog(
        packageName: visit.packageName,
        customerName: visit.customerName,
      ),
    );

    if (reason == null || !mounted) return;
    try {
      final msg = await ref
          .read(adminCleaningMutationProvider.notifier)
          .cancelPackageOrder(
            orderId: visit.cleaningOrderId,
            reason: reason.isEmpty ? null : reason,
          );
      _snack(msg);
    } on ApiException catch (e) {
      _snack(e.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManagePackages = ref.watch(adminCanManagePackagesProvider);
    final isRosterMutating = ref.watch(adminCleaningMutationProvider);
    final isBusy = isRosterMutating || _isPackageActionBusy;
    final packagesAsync = ref.watch(adminCleaningPackagesProvider);
    final rostersAsync = ref.watch(adminCleaningRostersProvider);

    final rosters = rostersAsync.valueOrNull ?? const [];
    final slaCount = rosters.where((v) => v.isSlaUrgent).length;
    final disputeCount = rosters.where((v) => v.isDisputed).length;
    final payoutCount = rosters.where((v) => v.isPayoutActionable).length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        leading: context.canPop()
            ? IconButton(
                icon: const Icon(LucideIcons.arrow_left, color: _inkPrimary),
                onPressed: () => context.pop(),
              )
            : null,
        title: const Text(
          'Пакеты уборки и графики',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: _inkPrimary,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: isBusy
                ? null
                : () {
                    ref
                        .read(adminCleaningPackagesProvider.notifier)
                        .refreshCatalog();
                    ref.invalidate(adminCleaningRostersProvider);
                  },
            icon: const Icon(
              LucideIcons.refresh_cw,
              size: 18,
              color: _inkPrimary,
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: _inkPrimary,
          unselectedLabelColor: _inkSecondary,
          indicatorColor: _inkPrimary,
          tabs: [
            Tab(text: 'Тарифы (${packagesAsync.valueOrNull?.length ?? 0})'),
            Tab(
              text: slaCount > 0
                  ? 'График уборок • SLA $slaCount'
                  : 'График уборок (${rosters.length})',
            ),
          ],
        ),
      ),
      floatingActionButton: canManagePackages
          ? FloatingActionButton.extended(
              onPressed: isBusy ? null : () => _openPackageWizard(),
              backgroundColor: _inkPrimary,
              foregroundColor: Colors.white,
              icon: const Icon(LucideIcons.plus, size: 18),
              label: const Text('Новый пакет'),
            )
          : null,
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                _KpiPill(
                  label: 'SLA <24ч',
                  value: '$slaCount',
                  accent: slaCount > 0
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF059669),
                ),
                const SizedBox(width: 8),
                _KpiPill(
                  label: 'Споры',
                  value: '$disputeCount',
                  accent: disputeCount > 0
                      ? const Color(0xFFD97706)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 8),
                _KpiPill(
                  label: 'К выплате',
                  value: '$payoutCount',
                  accent: const Color(0xFF0284C7),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _borderSubtle),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildPackagesTab(packagesAsync, canManagePackages, isBusy),
                _buildRostersTab(rostersAsync, canManagePackages, isBusy),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackagesTab(
    AsyncValue<List<AdminCleaningPackageModel>> async,
    bool canManage,
    bool isBusy,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              for (final item in const [
                ('ALL', 'Все'),
                ('WEEKLY', 'Недельные'),
                ('MONTHLY', 'Месячные'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(item.$2),
                    selected: _periodFilter == item.$1,
                    onSelected: (_) => setState(() => _periodFilter = item.$1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref
                .read(adminCleaningPackagesProvider.notifier)
                .refreshCatalog(),
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _ErrorRetry(
                message: e is ApiException ? e.message : e.toString(),
                onRetry: () => ref
                    .read(adminCleaningPackagesProvider.notifier)
                    .refreshCatalog(),
              ),
              data: (all) {
                final filtered = _periodFilter == 'ALL'
                    ? all
                    : all.where((p) => p.periodType == _periodFilter).toList();

                if (filtered.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 120),
                      Center(
                        child: Text(
                          'Нет пакетов уборки. Нажмите «Новый пакет», чтобы создать тариф.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _inkSecondary),
                        ),
                      ),
                    ],
                  );
                }

                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, idx) {
                    final pkg = filtered[idx];
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: pkg.isActive
                              ? _borderSubtle
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            pkg.name,
                                            style: const TextStyle(
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: _inkPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            'v${pkg.version}',
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: _inkSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${pkg.periodType == "WEEKLY" ? "Недельный" : "Месячный"} • ${pkg.totalVisits} уборок за ${pkg.periodDays} дн. • ${pkg.city ?? "Все города"} • Только карта',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _inkSecondary,
                                      ),
                                    ),
                                    if (pkg.totalOrdersCount > 0) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        'Активных заказов: ${pkg.activeOrdersCount} (всего ${pkg.totalOrdersCount})',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0369A1),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (canManage)
                                Switch(
                                  value: pkg.isActive,
                                  onChanged: isBusy
                                      ? null
                                      : (val) => _togglePackage(pkg, val),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: pkg.serviceScope
                                .map(
                                  (s) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      s.visitNumbers.isEmpty
                                          ? s.label
                                          : '${s.label} (#${s.visitNumbers.join(",")})',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: _inkPrimary,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                          const Divider(height: 22),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${formatRubKopeks(pkg.discountedPriceKopeks)} (−${pkg.savingsPercent}%)',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                        color: Color(0xFF059669),
                                      ),
                                    ),
                                    Text(
                                      'Комиссия ${(pkg.commissionBps / 100).toStringAsFixed(1)}% (${formatRubKopeks(pkg.totalCommissionKopeks)}) • Мастеру ${formatRubKopeks(pkg.perVisitWorkerNetKopeks)}/визит',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: _inkSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (canManage) ...[
                                OutlinedButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : () => _openPackageWizard(pkg),
                                  icon: const Icon(
                                    LucideIcons.pencil,
                                    size: 14,
                                  ),
                                  label: const Text('Изменить'),
                                ),
                                const SizedBox(width: 4),
                                PopupMenuButton<String>(
                                  enabled: !isBusy,
                                  icon: const Icon(
                                    Icons.more_vert,
                                    size: 20,
                                    color: _inkSecondary,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  onSelected: (action) {
                                    switch (action) {
                                      case 'edit':
                                        _openPackageWizard(pkg);
                                        break;
                                      case 'duplicate':
                                        _duplicatePackage(pkg);
                                        break;
                                      case 'toggle':
                                        _togglePackage(pkg, !pkg.isActive);
                                        break;
                                      case 'delete':
                                        _confirmDeletePackage(pkg);
                                        break;
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          LucideIcons.pencil,
                                          size: 16,
                                        ),
                                        title: Text('Редактировать'),
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'duplicate',
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          LucideIcons.copy,
                                          size: 16,
                                        ),
                                        title: Text('Дублировать как черновик'),
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: 'toggle',
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          pkg.isActive
                                              ? LucideIcons.eye_off
                                              : LucideIcons.eye,
                                          size: 16,
                                        ),
                                        title: Text(
                                          pkg.isActive
                                              ? 'Скрыть из каталога'
                                              : 'Активировать',
                                        ),
                                      ),
                                    ),
                                    const PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(
                                          LucideIcons.trash,
                                          size: 16,
                                          color: Color(0xFFDC2626),
                                        ),
                                        title: Text(
                                          pkg.totalOrdersCount > 0
                                              ? 'Перенести в архив'
                                              : 'Удалить пакет',
                                          style: const TextStyle(
                                            color: Color(0xFFDC2626),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRostersTab(
    AsyncValue<List<AdminRosterVisitModel>> async,
    bool canManage,
    bool isBusy,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            controller: _rosterSearchCtrl,
            decoration: InputDecoration(
              prefixIcon: const Icon(LucideIcons.search, size: 17),
              suffixIcon: _rosterSearch.isNotEmpty
                  ? IconButton(
                      tooltip: 'Очистить',
                      icon: const Icon(LucideIcons.x, size: 16),
                      onPressed: () {
                        _rosterSearchCtrl.clear();
                        setState(() => _rosterSearch = '');
                      },
                    )
                  : null,
              hintText: 'Поиск по адресу, клиенту, мастеру или UUID пакета...',
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _borderSubtle),
              ),
            ),
            onChanged: (v) =>
                setState(() => _rosterSearch = v.trim().toLowerCase()),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              for (final f in const [
                (_RosterFilter.all, 'Все'),
                (_RosterFilter.unassignedSla, 'Без мастера (SLA)'),
                (_RosterFilter.disputed, 'Споры'),
                (_RosterFilter.payoutReady, 'К выплате'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _rosterFilter == f.$1,
                    onSelected: (_) => setState(() => _rosterFilter = f.$1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(adminCleaningRostersProvider.future),
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _ErrorRetry(
                message: e is ApiException ? e.message : e.toString(),
                onRetry: () => ref.invalidate(adminCleaningRostersProvider),
              ),
              data: (all) {
                final filtered = all.where((v) {
                  if (_rosterFilter == _RosterFilter.unassignedSla &&
                      !v.isUnassigned) {
                    return false;
                  }
                  if (_rosterFilter == _RosterFilter.disputed &&
                      !v.isDisputed) {
                    return false;
                  }
                  if (_rosterFilter == _RosterFilter.payoutReady &&
                      !v.isPayoutActionable) {
                    return false;
                  }
                  if (_rosterSearch.isNotEmpty) {
                    final haystack =
                        '${v.packageName} ${v.city} ${v.pickupAddress} ${v.customerName} ${v.workerName ?? ""} ${v.cleaningOrderId}'
                            .toLowerCase();
                    return haystack.contains(_rosterSearch);
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 120),
                      Center(
                        child: Text(
                          'Нет визитов по выбранному фильтру',
                          style: TextStyle(color: _inkSecondary),
                        ),
                      ),
                    ],
                  );
                }

                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final v = filtered[idx];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: v.isSlaUrgent
                            ? const Color(0xFFFEF2F2)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: v.isSlaUrgent || v.isDisputed
                              ? const Color(0xFFFCA5A5)
                              : _borderSubtle,
                          width: v.isSlaUrgent ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${v.scheduledDate} (${v.timeSlot}) • #${v.visitNumber}/${v.totalVisits}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                    color: _inkPrimary,
                                  ),
                                ),
                              ),
                              if (v.isSlaUrgent)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'SLA <24Ч',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              Text(
                                v.status,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: v.isDisputed
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF0284C7),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${v.packageName}\n${v.city}, ${v.pickupAddress}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: _inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Клиент: ${v.customerName}${v.customerMobile != null ? " (${v.customerMobile})" : ""}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: _inkSecondary,
                            ),
                          ),
                          Text(
                            'Мастер: ${v.workerName ?? "НЕ НАЗНАЧЕН"}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: v.workerId == null
                                  ? const Color(0xFFDC2626)
                                  : _inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Эскроу визита: ${formatRubKopeks(v.grossKopeks)} (Комиссия ${formatRubKopeks(v.commissionKopeks)} • Мастеру ${formatRubKopeks(v.workerNetKopeks)} • Выплата: ${v.payoutStatus})',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: _inkSecondary,
                            ),
                          ),
                          if (v.disputeReason != null) ...[
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFFDE68A),
                                ),
                              ),
                              child: Text(
                                'Спор: ${v.disputeReason}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (v.canAssignWorker)
                                OutlinedButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : () => _openAssignSheet(v),
                                  icon: const Icon(
                                    LucideIcons.user_check,
                                    size: 15,
                                  ),
                                  label: Text(
                                    v.workerId == null
                                        ? 'Назначить мастера'
                                        : 'Заменить мастера',
                                  ),
                                ),
                              if (canManage && v.isPayoutActionable)
                                FilledButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : () => _confirmReleasePayout(v),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF059669),
                                  ),
                                  icon: const Icon(
                                    LucideIcons.wallet,
                                    size: 15,
                                  ),
                                  label: const Text('Выплатить мастеру'),
                                ),
                              if (canManage && v.orderStatus == 'ACTIVE')
                                TextButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : () => _confirmCancelPackageOrder(v),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFDC2626),
                                  ),
                                  icon: const Icon(
                                    LucideIcons.circle_x,
                                    size: 15,
                                  ),
                                  label: const Text('Отменить пакет'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CancelPackageOrderDialog extends StatefulWidget {
  final String packageName;
  final String customerName;

  const _CancelPackageOrderDialog({
    required this.packageName,
    required this.customerName,
  });

  @override
  State<_CancelPackageOrderDialog> createState() =>
      _CancelPackageOrderDialogState();
}

class _CancelPackageOrderDialogState extends State<_CancelPackageOrderDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Отменить пакет и оформить возврат?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Все невыполненные визиты пакета «${widget.packageName}» (клиент: ${widget.customerName}) будут отменены с пропорциональным возвратом на карту через T-Bank.',
            style: const TextStyle(fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            maxLines: 2,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Причина отмены (для аудита)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Нет'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFDC2626),
          ),
          onPressed: () => Navigator.of(context).pop(_reasonCtrl.text.trim()),
          child: const Text('Отменить и вернуть'),
        ),
      ],
    );
  }
}

class _KpiPill extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _KpiPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorRetry({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.circle_exclamation_point,
              color: Color(0xFFDC2626),
              size: 40,
            ),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
              ),
              onPressed: onRetry,
              child: const Text('Повторить'),
            ),
          ],
        ),
      ),
    );
  }
}
