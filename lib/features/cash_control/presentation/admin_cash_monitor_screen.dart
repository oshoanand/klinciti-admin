import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/route_names.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/cash_control_models.dart';
import '../providers/admin_cash_control_provider.dart';

class AdminCashMonitorScreen extends ConsumerStatefulWidget {
  const AdminCashMonitorScreen({super.key});

  @override
  ConsumerState<AdminCashMonitorScreen> createState() =>
      _AdminCashMonitorScreenState();
}

class _AdminCashMonitorScreenState extends ConsumerState<AdminCashMonitorScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  bool _isSendingGlobalReminder = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _tabCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFDC2626) : null,
      ),
    );
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        ref.read(adminCashMonitorProvider.notifier).loadOverview(search: value);
      }
    });
  }

  Future<void> _confirmAndRemindAllOverdue() async {
    if (_isSendingGlobalReminder) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Отправить напоминания?'),
        content: const Text(
          'Всем исполнителям с просроченной комиссией будет отправлено FCM-напоминание (с учетом лимита паузы).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Отправить'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSendingGlobalReminder = true);
    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .remindAllOverdue();
      _showSnack(msg);
    } catch (e) {
      _showSnack(ApiException.fromDioException(e).message, isError: true);
    } finally {
      if (mounted) setState(() => _isSendingGlobalReminder = false);
    }
  }

  Future<void> _confirmAndUnsuspend(WorkerCashItem worker) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Разблокировать аккаунт?'),
        content: Text(
          'Аккаунт «${worker.name}» будет разблокирован с предоставлением льготного периода на погашение долга.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0D9488),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Разблокировать'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .unsuspendWorker(workerId: worker.workerId, grantGracePeriod: true);
      _showSnack(msg);
    } catch (e) {
      _showSnack(ApiException.fromDioException(e).message, isError: true);
    }
  }

  Future<void> _showSettleSheet(WorkerCashItem worker) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SettleDebtSheet(worker: worker),
    );
    if (msg != null && msg.isNotEmpty) _showSnack(msg);
  }

  Future<void> _showAdjustSheet(WorkerCashItem worker) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AdjustWalletSheet(worker: worker),
    );
    if (msg != null && msg.isNotEmpty) _showSnack(msg);
  }

  Future<void> _showCashPolicySheet(WorkerCashItem worker) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CashPolicySheet(worker: worker),
    );
    if (msg != null && msg.isNotEmpty) _showSnack(msg);
  }

  Future<void> _showLedgerSheet(WorkerCashItem worker) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        builder: (ctx, scrollCtrl) =>
            _WorkerLedgerSheet(worker: worker, scrollController: scrollCtrl),
      ),
    );
  }

  Future<void> _showResolveDisputeDialog(OpenCashDispute dispute) async {
    final msg = await showDialog<String>(
      context: context,
      builder: (_) => _ResolveDisputeDialog(dispute: dispute),
    );
    if (msg != null && msg.isNotEmpty) _showSnack(msg);
  }

  // ==========================================================================
  // BUILD
  // ==========================================================================

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminCashMonitorProvider);
    final notifier = ref.read(adminCashMonitorProvider.notifier);
    final canManageCashSettings = ref.watch(isSuperAdminProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrow_left, color: Color(0xFF0F172A)),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.home);
            }
          },
        ),
        title: const Text(
          'Наличные и комиссии',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Напомнить всем должникам',
            icon: _isSendingGlobalReminder
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons.bell_ring),
            onPressed: _isSendingGlobalReminder
                ? null
                : _confirmAndRemindAllOverdue,
          ),
          if (canManageCashSettings)
            IconButton(
              tooltip: 'Настройки комиссий и блокировок',
              icon: const Icon(LucideIcons.settings_2),
              onPressed: () async {
                await context.push(AppRoutes.cashSettings);
                if (mounted) notifier.loadOverview();
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: const Color(0xFF0F172A),
          indicatorColor: const Color(0xFF0F172A),
          tabs: [
            Tab(text: 'Исполнители (${state.summary.debtorCount})'),
            Tab(text: 'Споры (${state.summary.openDisputesCount})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // TAB 1: WORKERS & KPIs
          RefreshIndicator(
            onRefresh: () => notifier.loadOverview(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (state.settings != null && !state.settings!.cashEnabled)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          LucideIcons.ban,
                          color: Color(0xFFDC2626),
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Прием наличной оплаты глобально отключен в настройках.',
                            style: TextStyle(
                              color: Color(0xFF991B1B),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // KPI Grid
                Row(
                  children: [
                    Expanded(
                      child: _KpiTile(
                        label: 'Общий долг',
                        value: formatKopeksRub(state.summary.totalDebtKopeks),
                        accent: const Color(0xFFE0780F),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _KpiTile(
                        label: 'Собрано комиссий',
                        value: formatKopeksRub(
                          state.summary.totalSettledKopeks,
                        ),
                        accent: const Color(0xFF0D9488),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _KpiTile(
                        label: 'Должников',
                        value: '${state.summary.debtorCount}',
                        accent: const Color(0xFF2563EB),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _KpiTile(
                        label: 'Заблокированы',
                        value: '${state.summary.blockedWorkersCount}',
                        accent: const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Search bar
                TextField(
                  controller: _searchCtrl,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    hintText: 'Поиск по имени или телефону...',
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              notifier.loadOverview(search: '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // Filter chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: CashMonitorFilter.values.map((f) {
                      final selected = state.filter == f;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(f.label),
                          selected: selected,
                          selectedColor: const Color(0xFF0F172A),
                          labelStyle: TextStyle(
                            color: selected
                                ? Colors.white
                                : const Color(0xFF0F172A),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          onSelected: (_) => notifier.loadOverview(filter: f),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 14),

                if (state.isLoading && state.debtors.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Text(
                          state.error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFDC2626)),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => notifier.loadOverview(),
                          icon: const Icon(LucideIcons.refresh_cw, size: 16),
                          label: const Text('Повторить'),
                        ),
                      ],
                    ),
                  )
                else if (state.debtors.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                        'Нет исполнителей по выбранному фильтру',
                        style: TextStyle(color: Color(0xFF64748B)),
                      ),
                    ),
                  )
                else
                  ...state.debtors.map((w) => _buildWorkerCard(w, notifier)),
              ],
            ),
          ),

          // TAB 2: OPEN CASH DISPUTES
          RefreshIndicator(
            onRefresh: () => notifier.loadOverview(),
            child: state.openDisputes.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: 80),
                      Center(
                        child: Text(
                          'Открытых споров по наличным нет',
                          style: TextStyle(color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: state.openDisputes.length,
                    itemBuilder: (_, i) {
                      final d = state.openDisputes[i];
                      return Card(
                        color: Colors.white,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: Color(0xFFFED7AA)),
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
                                      'Заказ #${d.shortId}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    formatKopeksRub(d.totalAmountKopeks),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Комиссия: ${formatKopeksRub(d.platformCommissionKopeks)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                d.reason ?? 'Без комментария',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF334155),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => context.push(
                                        '${AppRoutes.jobDetail}/${d.id}',
                                      ),
                                      child: const Text('К заказу'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () =>
                                          _showResolveDisputeDialog(d),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFFE0780F,
                                        ),
                                      ),
                                      child: const Text('Решить'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkerCard(WorkerCashItem w, AdminCashMonitorNotifier notifier) {
    final isBlocked = !w.canAcceptCash || w.isSuspended;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isBlocked ? const Color(0xFFFCA5A5) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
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
                      Text(
                        w.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${w.mobile ?? '—'} • Лимит: ${formatKopeksRub(w.debtLimitKopeks.abs())}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (w.daysInDebt > 0)
                            _StatusPill(
                              label: 'Долг ${w.daysInDebt} дн.',
                              bg: const Color(0xFFFFF7ED),
                              fg: const Color(0xFFC2410C),
                            ),
                          if (w.manualCashBan)
                            const _StatusPill(
                              label: 'Ручной бан',
                              bg: Color(0xFFFEF2F2),
                              fg: Color(0xFFB91C1C),
                            )
                          else if (!w.canAcceptCash)
                            const _StatusPill(
                              label: 'Нал. отключен',
                              bg: Color(0xFFFEF2F2),
                              fg: Color(0xFFB91C1C),
                            ),
                          if (w.isSuspended)
                            const _StatusPill(
                              label: 'Аккаунт заблокирован',
                              bg: Color(0xFF7F1D1D),
                              fg: Colors.white,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatKopeksRub(w.balanceKopeks, signed: true),
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: w.balanceKopeks < 0
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF0D9488),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _showSettleSheet(w),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                    ),
                    icon: const Icon(LucideIcons.banknote, size: 16),
                    label: const Text('Принять'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Отправить напоминание (FCM)',
                  icon: const Icon(LucideIcons.bell, size: 18),
                  onPressed: w.dueKopeks <= 0
                      ? null
                      : () async {
                          try {
                            final msg = await notifier.remindWorker(w.workerId);
                            _showSnack(msg);
                          } catch (e) {
                            _showSnack(
                              ApiException.fromDioException(e).message,
                              isError: true,
                            );
                          }
                        },
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  icon: const Icon(LucideIcons.ellipsis_vertical),
                  onSelected: (action) async {
                    if (action == 'ledger') {
                      await _showLedgerSheet(w);
                    } else if (action == 'policy') {
                      await _showCashPolicySheet(w);
                    } else if (action == 'adjust') {
                      await _showAdjustSheet(w);
                    } else if (action == 'unsuspend') {
                      await _confirmAndUnsuspend(w);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'ledger',
                      child: Text('История операций (Ledger)'),
                    ),
                    const PopupMenuItem(
                      value: 'policy',
                      child: Text('Лимит и запрет наличных'),
                    ),
                    const PopupMenuItem(
                      value: 'adjust',
                      child: Text('Корректировка баланса'),
                    ),
                    if (w.isSuspended)
                      const PopupMenuItem(
                        value: 'unsuspend',
                        child: Text(
                          'Разблокировать аккаунт',
                          style: TextStyle(
                            color: Color(0xFF0D9488),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// STATEFUL SHEETS & DIALOGS (Properly dispose controllers & scroll safely)
// ============================================================================

class _SettleDebtSheet extends ConsumerStatefulWidget {
  final WorkerCashItem worker;

  const _SettleDebtSheet({required this.worker});

  @override
  ConsumerState<_SettleDebtSheet> createState() => _SettleDebtSheetState();
}

class _SettleDebtSheetState extends ConsumerState<_SettleDebtSheet> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _refCtrl;
  final _noteCtrl = TextEditingController();
  String _channel = 'CASH_HANDOVER';
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.worker.dueKopeks > 0
          ? (widget.worker.dueKopeks / 100).toStringAsFixed(2)
          : '',
    );
    _refCtrl = TextEditingController(
      text: 'CASH-${DateTime.now().millisecondsSinceEpoch % 1000000}',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final amount = double.tryParse(
      _amountCtrl.text.replaceAll(',', '.').trim(),
    );
    if (amount == null || amount <= 0) {
      setState(() => _errorText = 'Введите корректную сумму больше 0');
      return;
    }
    if (_refCtrl.text.trim().length < 3) {
      setState(() => _errorText = 'Укажите номер платежа (минимум 3 символа)');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .settleDebt(
            workerId: widget.worker.workerId,
            amountRub: amount,
            reference: _refCtrl.text,
            paymentChannel: _channel,
            note: _noteCtrl.text,
          );
      if (mounted) Navigator.pop(context, msg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorText = ApiException.fromDioException(e).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Принять оплату • ${widget.worker.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Текущий долг: ${formatKopeksRub(widget.worker.dueKopeks)}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Сумма (₽)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'CASH_HANDOVER', label: Text('Нал')),
                ButtonSegment(value: 'SBP', label: Text('СБП')),
                ButtonSegment(value: 'BANK_TRANSFER', label: Text('Банк')),
              ],
              selected: {_channel},
              onSelectionChanged: (sel) => setState(() => _channel = sel.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _refCtrl,
              decoration: const InputDecoration(
                labelText: 'Номер платежа / квитанции',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Комментарий (опционально)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 13),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Подтвердить зачисление'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdjustWalletSheet extends ConsumerStatefulWidget {
  final WorkerCashItem worker;

  const _AdjustWalletSheet({required this.worker});

  @override
  ConsumerState<_AdjustWalletSheet> createState() => _AdjustWalletSheetState();
}

class _AdjustWalletSheetState extends ConsumerState<_AdjustWalletSheet> {
  final _amountCtrl = TextEditingController();
  late final TextEditingController _refCtrl;
  final _noteCtrl = TextEditingController();
  bool _isCredit = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _refCtrl = TextEditingController(
      text: 'ADJ-${DateTime.now().millisecondsSinceEpoch % 1000000}',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final raw = double.tryParse(_amountCtrl.text.replaceAll(',', '.').trim());
    if (raw == null || raw <= 0) {
      setState(() => _errorText = 'Введите сумму больше 0');
      return;
    }
    if (_noteCtrl.text.trim().length < 3) {
      setState(() => _errorText = 'Укажите причину (минимум 3 символа)');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .adjustWallet(
            workerId: widget.worker.workerId,
            amountRub: _isCredit ? raw : -raw,
            reference: _refCtrl.text,
            note: _noteCtrl.text,
          );
      if (mounted) Navigator.pop(context, msg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorText = ApiException.fromDioException(e).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Корректировка • ${widget.worker.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Списать (+)')),
                ButtonSegment(value: false, label: Text('Начислить (-)')),
              ],
              selected: {_isCredit},
              onSelectionChanged: (s) => setState(() => _isCredit = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Сумма (₽)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _refCtrl,
              decoration: const InputDecoration(
                labelText: 'Референс операции',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Причина корректировки (обязательно)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 13),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Применить корректировку'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashPolicySheet extends ConsumerStatefulWidget {
  final WorkerCashItem worker;

  const _CashPolicySheet({required this.worker});

  @override
  ConsumerState<_CashPolicySheet> createState() => _CashPolicySheetState();
}

class _CashPolicySheetState extends ConsumerState<_CashPolicySheet> {
  late final TextEditingController _limitCtrl;
  final _reasonCtrl = TextEditingController();
  late bool _manualBan;
  bool _resetClock = false;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _limitCtrl = TextEditingController(
      text: (widget.worker.debtLimitKopeks.abs() / 100).toStringAsFixed(0),
    );
    _manualBan = widget.worker.manualCashBan;
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final parsed = double.tryParse(_limitCtrl.text.trim());
    if (parsed == null || parsed < 0 || parsed > 100000) {
      setState(() => _errorText = 'Лимит должен быть от 0 до 100 000 ₽');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .updateCashPolicy(
            workerId: widget.worker.workerId,
            debtLimitRub: -parsed,
            manualCashBan: _manualBan,
            resetOverdueClock: _resetClock,
            reason: _reasonCtrl.text,
          );
      if (mounted) Navigator.pop(context, msg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorText = ApiException.fromDioException(e).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Политика наличных • ${widget.worker.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _limitCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Лимит долга (₽, положительное число)',
                helperText: 'Например 5000 сохранится как лимит -5000 ₽',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ручной запрет наличных'),
              subtitle: const Text(
                'Блокирует прием наличных независимо от баланса',
              ),
              value: _manualBan,
              onChanged: (v) => setState(() => _manualBan = v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Сбросить счетчик дней просрочки'),
              subtitle: Text('В долге: ${widget.worker.daysInDebt} дн.'),
              value: _resetClock,
              onChanged: (v) => setState(() => _resetClock = v ?? false),
            ),
            TextField(
              controller: _reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Комментарий для исполнителя (опционально)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 13),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text('Сохранить политику'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolveDisputeDialog extends ConsumerStatefulWidget {
  final OpenCashDispute dispute;

  const _ResolveDisputeDialog({required this.dispute});

  @override
  ConsumerState<_ResolveDisputeDialog> createState() =>
      _ResolveDisputeDialogState();
}

class _ResolveDisputeDialogState extends ConsumerState<_ResolveDisputeDialog> {
  final _noteCtrl = TextEditingController();
  String _resolution = 'CONFIRM_PAID';
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_noteCtrl.text.trim().length < 3) {
      setState(() => _errorText = 'Укажите комментарий (минимум 3 символа)');
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      final msg = await ref
          .read(adminCashMonitorProvider.notifier)
          .resolveCashDispute(
            jobId: widget.dispute.id,
            workerId: widget.dispute.workerId,
            resolution: _resolution,
            note: _noteCtrl.text,
          );
      if (mounted) Navigator.pop(context, msg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorText = ApiException.fromDioException(e).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dispute;
    return AlertDialog(
      title: Text('Спор #${d.shortId}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Сумма: ${formatKopeksRub(d.totalAmountKopeks)} • Комиссия: ${formatKopeksRub(d.platformCommissionKopeks)}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            if (d.reason != null && d.reason!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Причина: ${d.reason}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
            const SizedBox(height: 14),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'CONFIRM_PAID', label: Text('Оплачен')),
                ButtonSegment(
                  value: 'REVERSE_COMMISSION',
                  label: Text('Возврат'),
                ),
              ],
              selected: {_resolution},
              onSelectionChanged: (s) => setState(() => _resolution = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Решение администратора',
                border: OutlineInputBorder(),
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: const TextStyle(
                  color: Color(0xFFDC2626),
                  fontSize: 12.5,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text('Закрыть спор'),
        ),
      ],
    );
  }
}

class _WorkerLedgerSheet extends ConsumerWidget {
  final WorkerCashItem worker;
  final ScrollController scrollController;

  const _WorkerLedgerSheet({
    required this.worker,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledgerAsync = ref.watch(workerLedgerProvider(worker.workerId));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Журнал операций • ${worker.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.refresh_cw, size: 18),
                tooltip: 'Обновить',
                onPressed: () =>
                    ref.invalidate(workerLedgerProvider(worker.workerId)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ledgerAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ApiException.fromDioException(err).message,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () =>
                          ref.invalidate(workerLedgerProvider(worker.workerId)),
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
              data: (entries) {
                if (entries.isEmpty) {
                  return const Center(child: Text('Операций пока нет'));
                }
                return ListView.separated(
                  controller: scrollController,
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final e = entries[i];
                    final isPositive = e.amountKopeks > 0;
                    final dateStr = e.createdAt != null
                        ? DateFormat('dd.MM.yy HH:mm')
                              .format(e.createdAt!.toLocal())
                        : null;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        e.note?.isNotEmpty == true ? e.note! : e.entryType,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        '${e.entryType}'
                        '${e.createdByName != null ? ' • ${e.createdByName}' : ''}'
                        '${dateStr != null ? ' • $dateStr' : ''}\n'
                        'Баланс после: ${formatKopeksRub(e.balanceAfterKopeks, signed: true)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      trailing: Text(
                        formatKopeksRub(e.amountKopeks, signed: true),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: isPositive
                              ? const Color(0xFF0D9488)
                              : const Color(0xFFDC2626),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _KpiTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _StatusPill({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}
