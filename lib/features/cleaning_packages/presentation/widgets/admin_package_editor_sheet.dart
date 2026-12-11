import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../providers/admin_cleaning_provider.dart';

class AdminPackageEditorSheet extends ConsumerStatefulWidget {
  final AdminCleaningPackageModel? existing;
  final String? fallbackCategoryId;

  const AdminPackageEditorSheet({
    super.key,
    this.existing,
    this.fallbackCategoryId,
  });

  @override
  ConsumerState<AdminPackageEditorSheet> createState() =>
      _AdminPackageEditorSheetState();
}

class _AdminPackageEditorSheetState
    extends ConsumerState<AdminPackageEditorSheet> {
  static const List<(int, String)> _weekdayItems = [
    (1, 'Пн'),
    (2, 'Вт'),
    (3, 'Ср'),
    (4, 'Чт'),
    (5, 'Пт'),
    (6, 'Сб'),
    (7, 'Вс'),
  ];

  static const List<String> _presetTimeSlots = [
    '08:00-11:00',
    '09:00-12:00',
    '12:00-15:00',
    '13:00-16:00',
    '16:00-19:00',
    '17:00-20:00',
  ];

  static const Map<String, String> _ruToLat = {
    'а': 'a',
    'б': 'b',
    'в': 'v',
    'г': 'g',
    'д': 'd',
    'е': 'e',
    'ё': 'e',
    'ж': 'zh',
    'з': 'z',
    'и': 'i',
    'й': 'y',
    'к': 'k',
    'л': 'l',
    'м': 'm',
    'н': 'n',
    'о': 'o',
    'п': 'p',
    'р': 'r',
    'с': 's',
    'т': 't',
    'у': 'u',
    'ф': 'f',
    'х': 'h',
    'ц': 'ts',
    'ч': 'ch',
    'ш': 'sh',
    'щ': 'sch',
    'ы': 'y',
    'э': 'e',
    'ю': 'yu',
    'я': 'ya',
  };

  final _formKey = GlobalKey<FormState>();

  late String _periodType;
  late String _selectedCategoryId;
  late final TextEditingController _categoryIdCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _badgeCtrl;
  late final TextEditingController _periodDaysCtrl;
  late final TextEditingController _totalVisitsCtrl;
  late final TextEditingController _baseRubCtrl;
  late final TextEditingController _discRubCtrl;
  late final TextEditingController _commPctCtrl;
  late final TextEditingController _cutoffHoursCtrl;
  late final TextEditingController _maxReschedulesCtrl;
  late final TextEditingController _autoAcceptHoursCtrl;
  late final TextEditingController _slaAlertHoursCtrl;
  late final TextEditingController _sortOrderCtrl;

  late List<AdminScopeItem> _scopeItems;
  late Set<int> _selectedWeekdays;
  late Set<String> _selectedTimeSlots;
  late bool _isFeatured;
  late bool _isActive;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;

    _periodType = e?.periodType ?? 'WEEKLY';
    _selectedCategoryId = e?.categoryId ?? widget.fallbackCategoryId ?? '';
    _categoryIdCtrl = TextEditingController(text: _selectedCategoryId);
    _cityCtrl = TextEditingController(text: e?.city ?? '');
    _nameCtrl = TextEditingController(
      text: e?.name ?? 'Недельный пакет: 3 уборки (Кухня, Окна, Диван)',
    );
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _badgeCtrl = TextEditingController(text: e?.badgeText ?? '');
    _periodDaysCtrl = TextEditingController(
      text: (e?.periodDays ?? 7).toString(),
    );
    _totalVisitsCtrl = TextEditingController(
      text: (e?.totalVisits ?? 3).toString(),
    );
    _baseRubCtrl = TextEditingController(
      text: e != null ? (e.basePriceKopeks / 100).round().toString() : '9000',
    );
    _discRubCtrl = TextEditingController(
      text: e != null
          ? (e.discountedPriceKopeks / 100).round().toString()
          : '7200',
    );
    _commPctCtrl = TextEditingController(
      text: e != null ? (e.commissionBps / 100).toStringAsFixed(1) : '15',
    );
    _cutoffHoursCtrl = TextEditingController(
      text: (e?.rescheduleCutoffHours ?? 12).toString(),
    );
    _maxReschedulesCtrl = TextEditingController(
      text: (e?.maxReschedules ?? 2).toString(),
    );
    _autoAcceptHoursCtrl = TextEditingController(
      text: (e?.autoAcceptHours ?? 24).toString(),
    );
    _slaAlertHoursCtrl = TextEditingController(
      text: (e?.slaUnassignedAlertHours ?? 24).toString(),
    );
    _sortOrderCtrl = TextEditingController(
      text: (e?.sortOrder ?? 0).toString(),
    );

    _scopeItems = List<AdminScopeItem>.of(
      e?.serviceScope ??
          const [
            AdminScopeItem(code: 'kitchen', label: 'Уборка кухни и плиты'),
            AdminScopeItem(
              code: 'windows',
              label: 'Мытьё окон',
              visitNumbers: [1, 3],
            ),
            AdminScopeItem(
              code: 'sofa',
              label: 'Чистка дивана',
              visitNumbers: [2],
            ),
          ],
    );

    _selectedWeekdays = Set<int>.of(e?.defaultWeekdays ?? const [1, 3, 5]);
    _selectedTimeSlots = Set<String>.of(
      e?.allowedTimeSlots ??
          const ['09:00-12:00', '13:00-16:00', '17:00-20:00'],
    );
    _isFeatured = e?.isFeatured ?? false;
    _isActive = e?.isActive ?? true;

    for (final ctrl in [
      _baseRubCtrl,
      _discRubCtrl,
      _commPctCtrl,
      _totalVisitsCtrl,
    ]) {
      ctrl.addListener(_triggerLivePreview);
    }
  }

  void _triggerLivePreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final ctrl in [
      _categoryIdCtrl,
      _cityCtrl,
      _nameCtrl,
      _descCtrl,
      _badgeCtrl,
      _periodDaysCtrl,
      _totalVisitsCtrl,
      _baseRubCtrl,
      _discRubCtrl,
      _commPctCtrl,
      _cutoffHoursCtrl,
      _maxReschedulesCtrl,
      _autoAcceptHoursCtrl,
      _slaAlertHoursCtrl,
      _sortOrderCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String _slugifyTaskCode(String label, int index) {
    final lower = label.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      if (_ruToLat.containsKey(ch)) {
        buffer.write(_ruToLat[ch]);
      } else if (RegExp(r'[a-z0-9]').hasMatch(ch)) {
        buffer.write(ch);
      } else if (ch == ' ' || ch == '-' || ch == '_') {
        buffer.write('_');
      }
    }
    final cleaned = buffer
        .toString()
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final base = cleaned.length >= 2 ? cleaned : 'task_${index + 1}';
    return base.length > 42 ? base.substring(0, 42) : base;
  }

  Future<void> _openAddOrEditScopeDialog({
    AdminScopeItem? existing,
    int? editIndex,
  }) async {
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    final visitsCtrl = TextEditingController(
      text: existing != null && existing.visitNumbers.isNotEmpty
          ? existing.visitNumbers.join(', ')
          : '',
    );
    final totalVisits = int.tryParse(_totalVisitsCtrl.text.trim()) ?? 3;
    final dialogFormKey = GlobalKey<FormState>();

    final saved = await showDialog<AdminScopeItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          existing == null ? 'Добавить задачу в чек-лист' : 'Изменить задачу',
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
        ),
        content: Form(
          key: dialogFormKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: labelCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название задачи *',
                  hintText: 'Например: Мытьё окон или уборка кухни',
                ),
                validator: (v) => (v == null || v.trim().length < 2)
                    ? 'Минимум 2 символа'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: visitsCtrl,
                decoration: InputDecoration(
                  labelText: 'Номера визитов (пусто = каждый визит)',
                  hintText: 'Например: 1, 3 (из $totalVisits)',
                ),
                validator: (v) {
                  final raw = (v ?? '').trim();
                  if (raw.isEmpty) return null;
                  final parts = raw
                      .split(RegExp(r'[,\s]+'))
                      .where((s) => s.isNotEmpty);
                  for (final p in parts) {
                    final n = int.tryParse(p);
                    if (n == null || n < 1 || n > totalVisits) {
                      return 'Укажите числа от 1 до $totalVisits через запятую';
                    }
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
            ),
            onPressed: () {
              if (!dialogFormKey.currentState!.validate()) return;
              final label = labelCtrl.text.trim();
              final rawVisits = visitsCtrl.text.trim();
              final visitNums = rawVisits.isEmpty
                  ? <int>[]
                  : (rawVisits
                        .split(RegExp(r'[,\s]+'))
                        .where((s) => s.isNotEmpty)
                        .map(int.parse)
                        .toSet()
                        .toList()
                      ..sort());

              var code =
                  existing?.code ??
                  _slugifyTaskCode(label, editIndex ?? _scopeItems.length);
              // Ensure code uniqueness across items
              final existingCodes = _scopeItems
                  .asMap()
                  .entries
                  .where((e) => e.key != editIndex)
                  .map((e) => e.value.code)
                  .toSet();
              if (existingCodes.contains(code)) {
                code = '${code}_${_scopeItems.length + 1}';
              }

              Navigator.pop(
                ctx,
                AdminScopeItem(
                  code: code,
                  label: label,
                  visitNumbers: visitNums,
                ),
              );
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );

    if (saved == null || !mounted) return;
    setState(() {
      if (editIndex != null) {
        _scopeItems[editIndex] = saved;
      } else {
        _scopeItems.add(saved);
      }
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final categoryId = _selectedCategoryId.isNotEmpty
        ? _selectedCategoryId
        : _categoryIdCtrl.text.trim();
    if (categoryId.isEmpty) {
      _showError('Выберите или укажите UUID категории клининга');
      return;
    }
    if (_scopeItems.isEmpty) {
      _showError('Добавьте хотя бы одну услугу в чек-лист пакета');
      return;
    }
    if (_selectedWeekdays.isEmpty) {
      _showError('Выберите хотя бы один день недели по умолчанию');
      return;
    }
    if (_selectedTimeSlots.isEmpty) {
      _showError('Выберите хотя бы один допустимый временной слот');
      return;
    }

    final baseRub = double.parse(_baseRubCtrl.text.trim().replaceAll(',', '.'));
    final discRub = double.parse(_discRubCtrl.text.trim().replaceAll(',', '.'));
    final commPct = double.parse(_commPctCtrl.text.trim().replaceAll(',', '.'));

    final baseKopeks = (baseRub * 100).round();
    final discKopeks = (discRub * 100).round();
    final commBps = (commPct * 100).round();

    if (discKopeks > baseKopeks) {
      _showError('Цена со скидкой не может превышать базовую стоимость');
      return;
    }

    final sortedDays = _selectedWeekdays.toList()..sort();
    final sortedSlots = _selectedTimeSlots.toList()..sort();

    final payload = <String, dynamic>{
      'categoryId': categoryId,
      'city': _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
      'name': _nameCtrl.text.trim(),
      'description': _descCtrl.text.trim().isEmpty
          ? null
          : _descCtrl.text.trim(),
      'badgeText': _badgeCtrl.text.trim().isEmpty
          ? null
          : _badgeCtrl.text.trim(),
      'periodType': _periodType,
      'periodDays': int.parse(_periodDaysCtrl.text.trim()),
      'totalVisits': int.parse(_totalVisitsCtrl.text.trim()),
      'basePriceKopeks': baseKopeks,
      'discountedPriceKopeks': discKopeks,
      'commissionBps': commBps,
      'serviceScope': _scopeItems.map((s) => s.toJson()).toList(),
      'defaultWeekdays': sortedDays,
      'allowedTimeSlots': sortedSlots,
      'rescheduleCutoffHours': int.parse(_cutoffHoursCtrl.text.trim()),
      'maxReschedules': int.parse(_maxReschedulesCtrl.text.trim()),
      'autoAcceptHours': int.parse(_autoAcceptHoursCtrl.text.trim()),
      'slaUnassignedAlertHours': int.parse(_slaAlertHoursCtrl.text.trim()),
      'isFeatured': _isFeatured,
      'isActive': _isActive,
      'sortOrder': int.tryParse(_sortOrderCtrl.text.trim()) ?? 0,
    };

    setState(() => _isSaving = true);
    try {
      await ref
          .read(adminCleaningMutationProvider.notifier)
          .upsertPackage(packageId: widget.existing?.id, payload: payload);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('Не удалось сохранить пакет уборки');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildLiveFinancialPreview() {
    final baseRub =
        double.tryParse(_baseRubCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final discRub =
        double.tryParse(_discRubCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final commPct =
        double.tryParse(_commPctCtrl.text.trim().replaceAll(',', '.')) ?? 15;
    final visits = int.tryParse(_totalVisitsCtrl.text.trim()) ?? 1;

    final baseKopeks = (baseRub * 100).round();
    final discKopeks = (discRub * 100).round();
    final commKopeks = ((discKopeks * commPct) / 100).round();
    final workerPoolKopeks = (discKopeks - commKopeks).clamp(0, discKopeks);
    final perVisitWorker = visits > 0 ? (workerPoolKopeks / visits).round() : 0;
    final savingsPct = baseKopeks > 0 && discKopeks <= baseKopeks
        ? (((baseKopeks - discKopeks) / baseKopeks) * 100).round()
        : 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Предпросмотр расчёта (Safe Deal)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF166534),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Скидка −$savingsPct%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF15803D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Клиент платит картой: ${formatRubKopeks(discKopeks)}\n'
            'Комиссия Klinciti (${commPct.toStringAsFixed(1)}%): ${formatRubKopeks(commKopeks)}\n'
            'Выплата мастеру за 1 визит: ${formatRubKopeks(perVisitWorker)} (всего ${formatRubKopeks(workerPoolKopeks)})',
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF14532D),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(adminCategoriesOptionsProvider);
    final categories = categoriesAsync.valueOrNull ?? const [];

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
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
                  widget.existing == null
                      ? 'Новый пакет уборки (Только карта)'
                      : 'Редактировать пакет уборки',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 14),

                // Period selector
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'WEEKLY',
                      label: Text('Недельный'),
                      icon: Icon(LucideIcons.calendar_days, size: 16),
                    ),
                    ButtonSegment(
                      value: 'MONTHLY',
                      label: Text('Месячный'),
                      icon: Icon(LucideIcons.calendar_range, size: 16),
                    ),
                  ],
                  selected: {_periodType},
                  onSelectionChanged: (s) {
                    setState(() {
                      _periodType = s.first;
                      if (widget.existing == null) {
                        _periodDaysCtrl.text = _periodType == 'WEEKLY'
                            ? '7'
                            : '30';
                        _totalVisitsCtrl.text = _periodType == 'WEEKLY'
                            ? '3'
                            : '12';
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),

                // Category picker (or fallback UUID input)
                if (categories.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: categories.any((c) => c.id == _selectedCategoryId)
                        ? _selectedCategoryId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Категория услуги *',
                      border: OutlineInputBorder(),
                    ),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                    onChanged: (val) =>
                        setState(() => _selectedCategoryId = val ?? ''),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Выберите категорию' : null,
                  )
                else
                  TextFormField(
                    controller: _categoryIdCtrl,
                    decoration: const InputDecoration(
                      labelText: 'UUID категории услуги *',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => _selectedCategoryId = v.trim(),
                    validator: (v) => (v == null || v.trim().length < 32)
                        ? 'Укажите корректный UUID категории'
                        : null,
                  ),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Название пакета *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().length < 3)
                      ? 'Минимум 3 символа'
                      : null,
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cityCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Город (пусто = все)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _badgeCtrl,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: 'Бейдж (напр. −20%)',
                          counterText: '',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                TextFormField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Описание для клиента',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),

                // Visits, Period Days & Pricing
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _totalVisitsCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Визитов (2–31) *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          if (n == null || n < 2 || n > 31) return 'От 2 до 31';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _periodDaysCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Период дн. (7–45) *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          if (n == null || n < 7 || n > 45) return 'От 7 до 45';
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _baseRubCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Базовая цена ₽ *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = double.tryParse(
                            (v ?? '').trim().replaceAll(',', '.'),
                          );
                          if (n == null || n <= 0) return 'Больше 0';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _discRubCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Цена со скидкой ₽ *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = double.tryParse(
                            (v ?? '').trim().replaceAll(',', '.'),
                          );
                          if (n == null || n <= 0) return 'Больше 0';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _commPctCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Комиссия % *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final n = double.tryParse(
                            (v ?? '').trim().replaceAll(',', '.'),
                          );
                          if (n == null || n < 0 || n > 50) return '0–50%';
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                _buildLiveFinancialPreview(),
                const SizedBox(height: 16),

                // Service Scope / Checklist Builder
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Чек-лист услуг пакета',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _openAddOrEditScopeDialog(),
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text('Добавить'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _scopeItems.asMap().entries.map((entry) {
                    final item = entry.value;
                    final suffix = item.visitNumbers.isEmpty
                        ? 'все визиты'
                        : 'визиты ${item.visitNumbers.join(",")}';
                    return InputChip(
                      label: Text(
                        '${item.label} ($suffix)',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => _openAddOrEditScopeDialog(
                        existing: item,
                        editIndex: entry.key,
                      ),
                      onDeleted: () =>
                          setState(() => _scopeItems.removeAt(entry.key)),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Default weekdays
                const Text(
                  'Дни недели по умолчанию',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: _weekdayItems.map((d) {
                    final selected = _selectedWeekdays.contains(d.$1);
                    return FilterChip(
                      selected: selected,
                      label: Text(d.$2),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selectedWeekdays.add(d.$1);
                        } else {
                          _selectedWeekdays.remove(d.$1);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                // Allowed time slots
                const Text(
                  'Доступные временные слоты',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _presetTimeSlots.map((slot) {
                    final selected = _selectedTimeSlots.contains(slot);
                    return FilterChip(
                      selected: selected,
                      label: Text(slot, style: const TextStyle(fontSize: 12)),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selectedTimeSlots.add(slot);
                        } else {
                          _selectedTimeSlots.remove(slot);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                // Operational Rules (Expandable)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'Правила переноса, автоподтверждения и SLA',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  children: [
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _cutoffHoursCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Перенос за (ч)',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 1 || n > 72) return '1–72';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _maxReschedulesCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Макс. переносов',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 0 || n > 10) return '0–10';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _autoAcceptHoursCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Автоприёмка (ч)',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 2 || n > 72) return '2–72';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _slaAlertHoursCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'SLA тревога (ч)',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 2 || n > 72) return '2–72';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Выделенный пакет (Featured)'),
                      value: _isFeatured,
                      onChanged: (v) => setState(() => _isFeatured = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Активен для покупки клиентами'),
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v),
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _isSaving ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(LucideIcons.save, size: 18),
                    label: Text(
                      _isSaving ? 'Сохраняем...' : 'Сохранить пакет',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
