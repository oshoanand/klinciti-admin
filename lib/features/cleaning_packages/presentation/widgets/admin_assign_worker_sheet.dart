import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../providers/admin_cleaning_provider.dart';

class AdminAssignWorkerSheet extends ConsumerStatefulWidget {
  final AdminRosterVisitModel visit;

  const AdminAssignWorkerSheet({super.key, required this.visit});

  @override
  ConsumerState<AdminAssignWorkerSheet> createState() =>
      _AdminAssignWorkerSheetState();
}

class _AdminAssignWorkerSheetState
    extends ConsumerState<AdminAssignWorkerSheet> {
  final _searchCtrl = TextEditingController();
  final _manualUuidCtrl = TextEditingController();
  Timer? _searchDebounce;

  String _query = '';
  String? _selectedWorkerId;
  bool _applyToRemaining = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _selectedWorkerId = widget.visit.workerId;
    _manualUuidCtrl.text = widget.visit.workerId ?? '';
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _manualUuidCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _query = raw.trim());
    });
  }

  Future<void> _confirmAssign() async {
    if (_isSubmitting) return;
    final targetId = (_selectedWorkerId ?? _manualUuidCtrl.text).trim();
    if (targetId.isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Выберите исполнителя или введите UUID'),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final msg = await ref
          .read(adminCleaningMutationProvider.notifier)
          .assignWorker(
            visitId: widget.visit.id,
            workerId: targetId,
            applyToRemainingVisits: _applyToRemaining,
          );
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(e.message),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('Не удалось назначить мастера. Попробуйте позже.'),
              backgroundColor: Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final workersAsync = ref.watch(adminActiveWorkersProvider(_query));
    final v = widget.visit;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              v.workerId == null
                  ? 'Назначить мастера • Визит #${v.visitNumber}'
                  : 'Заменить мастера • Визит #${v.visitNumber}',
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${v.scheduledDate} (${v.timeSlot}) • ${v.city}, ${v.pickupAddress}',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Очистить',
                        icon: const Icon(LucideIcons.x, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          _searchDebounce?.cancel();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                hintText: 'Поиск активного мастера по имени или телефону...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: workersAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                error: (_, __) => TextField(
                  controller: _manualUuidCtrl,
                  decoration: const InputDecoration(
                    labelText: 'UUID активного мастера *',
                    hintText: 'Вставьте UUID исполнителя',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (val) => _selectedWorkerId = val.trim(),
                ),
                data: (workers) {
                  if (workers.isEmpty) {
                    return TextField(
                      controller: _manualUuidCtrl,
                      decoration: const InputDecoration(
                        labelText: 'UUID активного мастера *',
                        hintText: 'Вставьте UUID исполнителя',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) => _selectedWorkerId = val.trim(),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: workers.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final w = workers[idx];
                      final selected = _selectedWorkerId == w.id;
                      return ListTile(
                        dense: true,
                        selected: selected,
                        selectedTileColor: const Color(0xFFF0F9FF),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: Icon(
                          selected
                              ? LucideIcons.circle_check
                              : LucideIcons.user,
                          color: selected
                              ? const Color(0xFF0284C7)
                              : const Color(0xFF64748B),
                          size: 20,
                        ),
                        title: Text(
                          w.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (w.city != null) w.city!,
                            if (w.mobile != null) w.mobile!,
                            if (w.rating != null)
                              '★ ${w.rating!.toStringAsFixed(1)}',
                            if (!w.hasPayoutCard) 'Нет карты E2C',
                          ].join(' • '),
                          style: const TextStyle(fontSize: 12),
                        ),
                        onTap: () => setState(() {
                          _selectedWorkerId = w.id;
                          _manualUuidCtrl.text = w.id;
                        }),
                      );
                    },
                  );
                },
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _applyToRemaining,
              onChanged: _isSubmitting
                  ? null
                  : (val) => setState(() => _applyToRemaining = val ?? false),
              title: const Text(
                'Назначить на все оставшиеся визиты этого пакета',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSubmitting ? null : _confirmAssign,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.user_check, size: 18),
                label: Text(
                  _isSubmitting ? 'Назначаем...' : 'Подтвердить назначение',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
