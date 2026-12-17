import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_exceptions.dart';
import '../data/admin_cleaning_repository.dart';
import '../providers/admin_cleaning_provider.dart';
import 'widgets/admin_package_photos_picker.dart';

class AdminCleaningPackageWizardScreen extends ConsumerStatefulWidget {
  final AdminCleaningPackageModel? existing;
  final String? packageId;
  final String? fallbackCategoryId;

  const AdminCleaningPackageWizardScreen({
    super.key,
    this.existing,
    this.packageId,
    this.fallbackCategoryId,
  });

  @override
  ConsumerState<AdminCleaningPackageWizardScreen> createState() =>
      _AdminCleaningPackageWizardScreenState();
}

class _AdminCleaningPackageWizardScreenState
    extends ConsumerState<AdminCleaningPackageWizardScreen> {
  static const Color _inkPrimary = Color(0xFF0F172A);
  static const Color _inkSecondary = Color(0xFF64748B);
  static const Color _borderSubtle = Color(0xFFE2E8F0);
  static const Color _canvasBg = Color(0xFFF8FAFC);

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

  final _step1FormKey = GlobalKey<FormState>();
  final _step2FormKey = GlobalKey<FormState>();
  final _step3FormKey = GlobalKey<FormState>();

  late final String _createIdempotencyKey;
  AdminCleaningPackageModel? _sourcePackage;

  int _currentStep = 0;
  bool _isDirty = false;
  bool _isSaving = false;
  bool _allowDirectPop = false;
  bool _hydrated = false;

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
  late List<String> _photos;
  int _uploadingPhotoCount = 0;

  late Set<int> _selectedWeekdays;
  late Set<String> _selectedTimeSlots;
  late bool _isFeatured;
  late bool _isActive;

  bool get _isEditing => _sourcePackage != null;
  bool get _isUploadingPhotos => _uploadingPhotoCount > 0;

  @override
  void initState() {
    super.initState();
    _createIdempotencyKey = _generateIdempotencyKey();
    _initControllers();

    if (widget.existing != null) {
      _hydrateFromPackage(widget.existing!);
    } else if (widget.packageId == null || widget.packageId!.trim().isEmpty) {
      _hydrateDefaults();
    }
  }

  String _generateIdempotencyKey() {
    final rng = Random.secure();
    final hex = List.generate(
      16,
      (_) => rng.nextInt(16).toRadixString(16),
    ).join();
    return 'pkg_create_${DateTime.now().millisecondsSinceEpoch}_$hex';
  }

  AdminCleaningPackageModel? _findPackageById(
    List<AdminCleaningPackageModel>? list,
    String? id,
  ) {
    if (list == null || id == null || id.trim().isEmpty) return null;
    for (final item in list) {
      if (item.id == id.trim()) return item;
    }
    return null;
  }

  void _initControllers() {
    _periodType = 'WEEKLY';
    _selectedCategoryId = widget.fallbackCategoryId ?? '';
    _categoryIdCtrl = TextEditingController();
    _cityCtrl = TextEditingController();
    _nameCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _badgeCtrl = TextEditingController();
    _periodDaysCtrl = TextEditingController();
    _totalVisitsCtrl = TextEditingController();
    _baseRubCtrl = TextEditingController();
    _discRubCtrl = TextEditingController();
    _commPctCtrl = TextEditingController();
    _cutoffHoursCtrl = TextEditingController();
    _maxReschedulesCtrl = TextEditingController();
    _autoAcceptHoursCtrl = TextEditingController();
    _slaAlertHoursCtrl = TextEditingController();
    _sortOrderCtrl = TextEditingController();

    _scopeItems = [];
    _photos = [];
    _selectedWeekdays = {1, 3, 5};
    _selectedTimeSlots = {'09:00-12:00', '13:00-16:00', '17:00-20:00'};
    _isFeatured = false;
    _isActive = true;

    for (final ctrl in _allControllers) {
      ctrl.addListener(_onTextFieldChanged);
    }
  }

  List<TextEditingController> get _allControllers => [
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
  ];

  void _onTextFieldChanged() {
    if (!_hydrated) return;
    if (!_isDirty) {
      setState(() => _isDirty = true);
    } else if (_currentStep == 1) {
      setState(() {});
    }
  }

  void _markDirty([VoidCallback? mutate]) {
    setState(() {
      mutate?.call();
      _isDirty = true;
    });
  }

  void _hydrateDefaults() {
    _hydrated = false;
    _sourcePackage = null;
    _periodType = 'WEEKLY';
    _selectedCategoryId = widget.fallbackCategoryId ?? '';
    _categoryIdCtrl.text = _selectedCategoryId;
    _cityCtrl.text = '';
    _nameCtrl.text = 'Недельный пакет: 3 уборки (Кухня, Окна, Диван)';
    _descCtrl.text = 'Регулярный уход за квартирой по фиксированному графику с гарантией Безопасной сделки.';
    _badgeCtrl.text = 'Выгода −20%';
    _periodDaysCtrl.text = '7';
    _totalVisitsCtrl.text = '3';
    _baseRubCtrl.text = '9000';
    _discRubCtrl.text = '7200';
    _commPctCtrl.text = '15';
    _cutoffHoursCtrl.text = '12';
    _maxReschedulesCtrl.text = '2';
    _autoAcceptHoursCtrl.text = '24';
    _slaAlertHoursCtrl.text = '24';
    _sortOrderCtrl.text = '0';
    _scopeItems = [
      const AdminScopeItem(code: 'kitchen', label: 'Уборка кухни и плиты'),
      const AdminScopeItem(
        code: 'windows',
        label: 'Мытьё окон',
        visitNumbers: [1, 3],
      ),
      const AdminScopeItem(
        code: 'sofa',
        label: 'Чистка дивана',
        visitNumbers: [2],
      ),
    ];
    _photos = [];
    _selectedWeekdays = {1, 3, 5};
    _selectedTimeSlots = {'09:00-12:00', '13:00-16:00', '17:00-20:00'};
    _isFeatured = false;
    _isActive = true;
    _isDirty = false;
    _hydrated = true;
  }

  void _hydrateFromPackage(AdminCleaningPackageModel pkg) {
    _hydrated = false;
    _sourcePackage = pkg;
    _periodType = pkg.periodType;
    _selectedCategoryId = pkg.categoryId;
    _categoryIdCtrl.text = pkg.categoryId;
    _cityCtrl.text = pkg.city ?? '';
    _nameCtrl.text = pkg.name;
    _descCtrl.text = pkg.description ?? '';
    _badgeCtrl.text = pkg.badgeText ?? '';
    _periodDaysCtrl.text = pkg.periodDays.toString();
    _totalVisitsCtrl.text = pkg.totalVisits.toString();
    _baseRubCtrl.text = (pkg.basePriceKopeks / 100).round().toString();
    _discRubCtrl.text = (pkg.discountedPriceKopeks / 100).round().toString();
    _commPctCtrl.text = (pkg.commissionBps / 100).toStringAsFixed(
      pkg.commissionBps % 100 == 0 ? 0 : 1,
    );
    _cutoffHoursCtrl.text = pkg.rescheduleCutoffHours.toString();
    _maxReschedulesCtrl.text = pkg.maxReschedules.toString();
    _autoAcceptHoursCtrl.text = pkg.autoAcceptHours.toString();
    _slaAlertHoursCtrl.text = pkg.slaUnassignedAlertHours.toString();
    _sortOrderCtrl.text = pkg.sortOrder.toString();
    _scopeItems = List<AdminScopeItem>.of(pkg.serviceScope);
    _photos = List<String>.of(pkg.photos);
    _selectedWeekdays = Set<int>.of(pkg.defaultWeekdays);
    _selectedTimeSlots = Set<String>.of(pkg.allowedTimeSlots);
    _isFeatured = pkg.isFeatured;
    _isActive = pkg.isActive;
    _isDirty = false;
    _hydrated = true;
  }

  @override
  void dispose() {
    for (final ctrl in _allControllers) {
      ctrl.removeListener(_onTextFieldChanged);
      ctrl.dispose();
    }
    super.dispose();
  }

  // ===========================================================================
  // PHOTO UPLOADS (DIRECT TO MINIO VIA PRESIGNED PUT URL)
  // ===========================================================================

  Future<void> _handlePhotosPicked(List<XFile> files) async {
    if (files.isEmpty) return;
    final repo = ref.read(adminCleaningRepositoryProvider);
    final packageId = _sourcePackage?.id;

    setState(() => _uploadingPhotoCount += files.length);

    for (final file in files) {
      try {
        final publicUrl = await repo.uploadPackagePhoto(
          file,
          packageId: packageId,
        );
        if (!mounted) return;
        setState(() {
          if (_photos.length < AdminPackagePhotosPicker.maxPhotos &&
              !_photos.contains(publicUrl)) {
            _photos.add(publicUrl);
            _isDirty = true;
          }
        });
      } on ApiException catch (e) {
        if (mounted) _showSnack(e.message, isError: true);
      } catch (_) {
        if (mounted) {
          _showSnack('Не удалось загрузить фотографию', isError: true);
        }
      } finally {
        if (mounted) {
          setState(() {
            _uploadingPhotoCount = (_uploadingPhotoCount - 1).clamp(0, 100);
          });
        }
      }
    }
  }

  void _removePhotoAt(int index) {
    if (index < 0 || index >= _photos.length) return;
    _markDirty(() => _photos.removeAt(index));
  }

  void _makePhotoCover(int index) {
    if (index <= 0 || index >= _photos.length) return;
    _markDirty(() {
      final selected = _photos.removeAt(index);
      _photos.insert(0, selected);
    });
  }

  // ===========================================================================
  // NAVIGATION & POPSCOPE UNSAVED-CHANGES GUARD
  // ===========================================================================

  Future<bool> _confirmDiscardIfDirty() async {
    if (_isSaving || _isUploadingPhotos) {
      _showSnack(
        _isUploadingPhotos
            ? 'Дождитесь завершения загрузки фотографий'
            : 'Сохранение ещё выполняется',
        isError: true,
      );
      return false;
    }
    if (!_isDirty) return true;

    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Отменить изменения?',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'У вас есть несохранённые правки тарифа. Если выйти сейчас, изменения будут потеряны.',
          style: TextStyle(fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Продолжить'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Выйти без сохранения'),
          ),
        ],
      ),
    );

    return discard == true;
  }

  Future<void> _handleExitRequest() async {
    final canLeave = await _confirmDiscardIfDirty();
    if (!canLeave || !mounted) return;
    setState(() => _allowDirectPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(false);
      }
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError
              ? const Color(0xFFDC2626)
              : const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String? _findInvalidVisitScopeMessage() {
    for (final item in _scopeItems) {
      if (item.visitNumbers.any((n) => n > _totalVisits)) {
        return 'Задача «${item.label}» ссылается на визит больше общего числа визитов ($_totalVisits)';
      }
    }
    return null;
  }

  bool _validateCurrentStep() {
    if (_isUploadingPhotos) {
      _showSnack('Дождитесь завершения загрузки фотографий', isError: true);
      return false;
    }

    switch (_currentStep) {
      case 0:
        if (!(_step1FormKey.currentState?.validate() ?? false)) return false;
        final catId = _selectedCategoryId.isNotEmpty
            ? _selectedCategoryId
            : _categoryIdCtrl.text.trim();
        if (catId.isEmpty) {
          _showSnack(
            'Выберите или укажите UUID категории услуги',
            isError: true,
          );
          return false;
        }
        if (_scopeItems.isEmpty) {
          _showSnack(
            'Добавьте хотя бы одну задачу в чек-лист пакета',
            isError: true,
          );
          return false;
        }
        return true;

      case 1:
        if (!(_step2FormKey.currentState?.validate() ?? false)) return false;
        if (_discKopeks > _baseKopeks) {
          _showSnack(
            'Цена со скидкой не может превышать базовую стоимость',
            isError: true,
          );
          return false;
        }
        final scopeErr = _findInvalidVisitScopeMessage();
        if (scopeErr != null) {
          _showSnack(scopeErr, isError: true);
          return false;
        }
        return true;

      case 2:
        if (!(_step3FormKey.currentState?.validate() ?? false)) return false;
        if (_selectedWeekdays.isEmpty) {
          _showSnack(
            'Выберите хотя бы один день недели по умолчанию',
            isError: true,
          );
          return false;
        }
        if (_selectedTimeSlots.isEmpty) {
          _showSnack('Выберите хотя бы один временной слот', isError: true);
          return false;
        }
        return true;

      default:
        return true;
    }
  }

  void _goNextStep() {
    FocusScope.of(context).unfocus();
    if (!_validateCurrentStep()) return;
    if (_currentStep < 2) {
      setState(() => _currentStep++);
    }
  }

  void _goPrevStep() {
    FocusScope.of(context).unfocus();
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    }
  }

  void _jumpToStep(int target) {
    if (target == _currentStep || _isSaving) return;
    if (target < _currentStep) {
      setState(() => _currentStep = target);
      return;
    }
    if (_validateCurrentStep()) {
      setState(() => _currentStep = target);
    }
  }

  // ===========================================================================
  // CHECKLIST TASK BUILDER
  // ===========================================================================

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

  Future<void> _openScopeDialog({
    AdminScopeItem? existing,
    int? editIndex,
  }) async {
    final existingCodes = _scopeItems
        .asMap()
        .entries
        .where((e) => e.key != editIndex)
        .map((e) => e.value.code)
        .toSet();

    final saved = await showDialog<AdminScopeItem>(
      context: context,
      builder: (_) => _ScopeItemDialog(
        existing: existing,
        totalVisits: _totalVisits,
        existingCodes: existingCodes,
        slugify: (label) =>
            _slugifyTaskCode(label, editIndex ?? _scopeItems.length),
      ),
    );

    if (saved == null || !mounted) return;
    _markDirty(() {
      if (editIndex != null) {
        _scopeItems[editIndex] = saved;
      } else {
        _scopeItems.add(saved);
      }
    });
  }

  // ===========================================================================
  // PRICING CALCULATIONS & SUBMIT (WITH 409 CONFLICT RECOVERY)
  // ===========================================================================

  double _parseRub(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;

  int get _baseKopeks => (_parseRub(_baseRubCtrl.text) * 100).round();
  int get _discKopeks => (_parseRub(_discRubCtrl.text) * 100).round();
  double get _commPct => _parseRub(_commPctCtrl.text);
  int get _totalVisits => int.tryParse(_totalVisitsCtrl.text.trim()) ?? 1;

  int get _savingsPercent {
    if (_baseKopeks <= 0 || _discKopeks > _baseKopeks) return 0;
    return (((_baseKopeks - _discKopeks) / _baseKopeks) * 100).round();
  }

  Future<void> _submit({bool? forceActiveState}) async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();
    if (!_validateCurrentStep()) return;

    final categoryId = _selectedCategoryId.isNotEmpty
        ? _selectedCategoryId
        : _categoryIdCtrl.text.trim();
    if (categoryId.isEmpty || _scopeItems.isEmpty) {
      setState(() => _currentStep = 0);
      _showSnack('Проверьте обязательные поля на шаге 1', isError: true);
      return;
    }

    if (_baseKopeks <= 0 || _discKopeks <= 0 || _discKopeks > _baseKopeks) {
      setState(() => _currentStep = 1);
      _showSnack('Проверьте корректность цен на шаге 2', isError: true);
      return;
    }

    final scopeErr = _findInvalidVisitScopeMessage();
    if (scopeErr != null) {
      setState(() => _currentStep = 0);
      _showSnack(scopeErr, isError: true);
      return;
    }

    final targetActive = forceActiveState ?? _isActive;

    // Guardrail: explicit confirmation when publishing >=40% discount
    if (targetActive && _savingsPercent >= 40) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text('Подтвердите высокую скидку'),
          content: Text(
            'Вы публикуете тариф со скидкой −$_savingsPercent% (${formatRubKopeks(_discKopeks)} вместо ${formatRubKopeks(_baseKopeks)}). Убедитесь, что сумма указана верно.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Проверить цену'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _inkPrimary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Да, опубликовать'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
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
      'totalVisits': _totalVisits,
      'basePriceKopeks': _baseKopeks,
      'discountedPriceKopeks': _discKopeks,
      'commissionBps': (_commPct * 100).round(),
      'serviceScope': _scopeItems.map((s) => s.toJson()).toList(),
      'photos': List<String>.of(_photos),
      'defaultWeekdays': sortedDays,
      'allowedTimeSlots': sortedSlots,
      'rescheduleCutoffHours': int.parse(_cutoffHoursCtrl.text.trim()),
      'maxReschedules': int.parse(_maxReschedulesCtrl.text.trim()),
      'autoAcceptHours': int.parse(_autoAcceptHoursCtrl.text.trim()),
      'slaUnassignedAlertHours': int.parse(_slaAlertHoursCtrl.text.trim()),
      'isFeatured': _isFeatured,
      'isActive': targetActive,
      'sortOrder': int.tryParse(_sortOrderCtrl.text.trim()) ?? 0,
    };

    setState(() => _isSaving = true);
    try {
      await ref
          .read(adminCleaningPackagesProvider.notifier)
          .upsertPackage(
            packageId: _sourcePackage?.id,
            payload: payload,
            idempotencyKey: _isEditing ? null : _createIdempotencyKey,
            expectedVersion: _sourcePackage?.version,
          );

      if (!mounted) return;
      setState(() {
        _isDirty = false;
        _allowDirectPop = true;
      });
      if (context.canPop()) {
        context.pop(true);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'VERSION_CONFLICT') {
        await _showVersionConflictDialog();
      } else {
        _showSnack(e.message, isError: true);
      }
    } catch (_) {
      _showSnack('Не удалось сохранить пакет уборки', isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _showVersionConflictDialog() async {
    final reload = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(
              LucideIcons.triangle_exclamation_point,
              color: Color(0xFFD97706),
              size: 22,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Конфликт версий (409)',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: const Text(
          'Другой администратор изменил этот пакет, пока вы его редактировали. Загрузите актуальную версию, чтобы не перезаписать чужие правки.',
          style: TextStyle(fontSize: 13.5, height: 1.4),
        ),
        actions: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _inkPrimary),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(LucideIcons.refresh_cw, size: 16),
            label: const Text('Загрузить актуальную версию'),
          ),
        ],
      ),
    );

    if (reload == true && mounted) {
      await ref.read(adminCleaningPackagesProvider.notifier).refreshCatalog();
      final freshList = ref.read(adminCleaningPackagesProvider).valueOrNull;
      final targetId = _sourcePackage?.id ?? widget.packageId;
      final fresh = _findPackageById(freshList, targetId);
      if (fresh != null && mounted) {
        setState(() => _hydrateFromPackage(fresh));
        _showSnack('Загружена актуальная версия v${fresh.version}');
      }
    }
  }

  // ===========================================================================
  // BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    if (!_hydrated && widget.packageId != null) {
      final catalogAsync = ref.watch(adminCleaningPackagesProvider);
      return Scaffold(
        backgroundColor: _canvasBg,
        appBar: AppBar(
          backgroundColor: Colors.white,
          title: const Text('Загрузка тарифа...'),
        ),
        body: catalogAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text(err.toString())),
          data: (list) {
            final found = _findPackageById(list, widget.packageId);
            if (found == null) {
              return const Center(child: Text('Пакет не найден'));
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_hydrated) {
                setState(() => _hydrateFromPackage(found));
              }
            });
            return const Center(child: CircularProgressIndicator());
          },
        ),
      );
    }

    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return PopScope<bool>(
      canPop:
          _allowDirectPop || (!_isDirty && !_isSaving && !_isUploadingPhotos),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleExitRequest();
      },
      child: Scaffold(
        backgroundColor: _canvasBg,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
          leading: IconButton(
            tooltip: 'Закрыть',
            icon: const Icon(LucideIcons.x, color: _inkPrimary),
            onPressed: (_isSaving || _isUploadingPhotos)
                ? null
                : _handleExitRequest,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isEditing ? 'Редактирование пакета' : 'Новый пакет уборки',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: _inkPrimary,
                ),
              ),
              Text(
                _isEditing
                    ? 'Версия v${_sourcePackage!.version} • Только карта (Safe Deal)'
                    : 'Шаг ${_currentStep + 1} из 3 • Только карта (Safe Deal)',
                style: const TextStyle(fontSize: 11.5, color: _inkSecondary),
              ),
            ],
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(54),
            child: _buildStepperHeader(),
          ),
        ),
        body: Column(
          children: [
            if (_isEditing && (_sourcePackage?.totalOrdersCount ?? 0) > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: const Color(0xFFFFFBEB),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.info,
                      size: 16,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'По этому пакету уже куплено ${_sourcePackage!.totalOrdersCount} заказ(ов). Изменения цен применятся только к новым покупкам — текущие графики клиентов защищены снимком цены.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF92400E),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: _currentStep,
                children: [
                  _buildStep1Scope(),
                  _buildStep2PricingAndPreview(),
                  _buildStep3ScheduleAndSla(),
                ],
              ),
            ),
            _buildPinnedBottomBar(bottomInset),
          ],
        ),
      ),
    );
  }

  Widget _buildStepperHeader() {
    const labels = ['1. Состав', '2. Цены и превью', '3. График и SLA'];

    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: _borderSubtle),
          bottom: BorderSide(color: _borderSubtle),
        ),
      ),
      child: Row(
        children: List.generate(labels.length, (idx) {
          final isCurrent = idx == _currentStep;
          final isDone = idx < _currentStep;
          return Expanded(
            child: InkWell(
              onTap: () => _jumpToStep(idx),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? _inkPrimary
                      : (isDone
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF1F5F9)),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  labels[idx],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isCurrent
                        ? Colors.white
                        : (isDone ? const Color(0xFF059669) : _inkSecondary),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ===========================================================================
  // STEP 1: OFFER, CLEANING SCOPE & OPTIONAL PHOTOS
  // ===========================================================================

  Widget _buildStep1Scope() {
    final categories =
        ref.watch(adminCategoriesOptionsProvider).valueOrNull ?? const [];

    return Form(
      key: _step1FormKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _sectionCard(
            title: 'Основные параметры тарифа',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                    _markDirty(() {
                      _periodType = s.first;
                      if (!_isEditing) {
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
                const SizedBox(height: 14),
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
                        _markDirty(() => _selectedCategoryId = val ?? ''),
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
                  maxLength: 140,
                  decoration: const InputDecoration(
                    labelText: 'Название пакета *',
                    counterText: '',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().length < 3)
                      ? 'Минимум 3 символа'
                      : null,
                ),
                const SizedBox(height: 12),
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
                          labelText: 'Бейдж (напр. Хит)',
                          counterText: '',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Описание преимуществ для клиента',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Чек-лист услуг в пакете',
            trailing: TextButton.icon(
              onPressed: () => _openScopeDialog(),
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Добавить задачу'),
            ),
            child: _scopeItems.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Добавьте хотя бы одну задачу (например: кухня, мытьё окон, диван).',
                      style: TextStyle(color: Color(0xFFDC2626), fontSize: 13),
                    ),
                  )
                : Column(
                    children: _scopeItems.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final item = entry.value;
                      final visitText = item.visitNumbers.isEmpty
                          ? 'Включено в каждый визит'
                          : 'Только в визитах: ${item.visitNumbers.join(", ")}';

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _canvasBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _borderSubtle),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.check_check,
                              size: 17,
                              color: Color(0xFF059669),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.label,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: _inkPrimary,
                                    ),
                                  ),
                                  Text(
                                    '$visitText • код: ${item.code}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: _inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Редактировать',
                              icon: const Icon(LucideIcons.pencil, size: 16),
                              onPressed: () => _openScopeDialog(
                                existing: item,
                                editIndex: idx,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Удалить',
                              icon: const Icon(
                                LucideIcons.trash,
                                size: 16,
                                color: Color(0xFFDC2626),
                              ),
                              onPressed: () =>
                                  _markDirty(() => _scopeItems.removeAt(idx)),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Фотографии пакета',
            child: AdminPackagePhotosPicker(
              photoUrls: _photos,
              uploadingCount: _uploadingPhotoCount,
              enabled: !_isSaving,
              onFilesPicked: _handlePhotosPicked,
              onRemoveAt: _removePhotoAt,
              onMakeCover: _makePhotoCover,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STEP 2: PRICING, SAFE DEAL SPLIT & LIVE CUSTOMER CARD PREVIEW
  // ===========================================================================

  Widget _buildStep2PricingAndPreview() {
    final commKopeks = ((_discKopeks * _commPct) / 100).round();
    final workerPoolKopeks = (_discKopeks - commKopeks).clamp(0, _discKopeks);
    final perVisitCustomer = _totalVisits > 0
        ? (_discKopeks / _totalVisits).round()
        : 0;
    final perVisitWorker = _totalVisits > 0
        ? (workerPoolKopeks / _totalVisits).round()
        : 0;

    return Form(
      key: _step2FormKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _sectionCard(
            title: 'Стоимость и распределение Safe Deal',
            child: Column(
              children: [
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
                const SizedBox(height: 12),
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
                          if (_parseRub(v ?? '') <= 0) return 'Больше 0';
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
                          labelText: 'Со скидкой ₽ *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final d = _parseRub(v ?? '');
                          if (d <= 0) return 'Больше 0';
                          if (d > _parseRub(_baseRubCtrl.text)) {
                            return 'Выше базы';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _commPctCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Комиссия Klinciti % (0–50) *',
                    helperText: 'Переводится на счёт Klinciti только после финального визита Safe Deal',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final n = double.tryParse(
                      (v ?? '').trim().replaceAll(',', '.'),
                    );
                    if (n == null || n < 0 || n > 50) return 'От 0 до 50%';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Column(
                    children: [
                      _splitRow(
                        'Клиент оплачивает картой (Эскроу)',
                        formatRubKopeks(_discKopeks),
                        bold: true,
                      ),
                      const SizedBox(height: 6),
                      _splitRow(
                        'Экономия клиента',
                        '${formatRubKopeks((_baseKopeks - _discKopeks).clamp(0, _baseKopeks))} (−$_savingsPercent%)',
                      ),
                      const Divider(height: 16, color: Color(0xFFBBF7D0)),
                      _splitRow(
                        'Комиссия Klinciti (${_commPct.toStringAsFixed(1)}%)',
                        formatRubKopeks(commKopeks),
                      ),
                      const SizedBox(height: 6),
                      _splitRow(
                        'Выплата мастеру за 1 визит (E2C)',
                        formatRubKopeks(perVisitWorker),
                        bold: true,
                        valueColor: const Color(0xFF059669),
                      ),
                      const SizedBox(height: 4),
                      _splitRow(
                        'Всего мастерам за $_totalVisits визит(ов)',
                        formatRubKopeks(workerPoolKopeks),
                      ),
                    ],
                  ),
                ),
                if (_savingsPercent >= 40) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.triangle_exclamation_point,
                          size: 16,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Высокая скидка (−$_savingsPercent%). При публикации потребуется дополнительное подтверждение.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'КАК УВИДИТ КЛИЕНТ В ПРИЛОЖЕНИИ',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: _inkSecondary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _isFeatured
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFCBD5E1),
                width: _isFeatured ? 1.8 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: _inkPrimary.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_photos.isNotEmpty) ...[
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Image.network(
                            _photos.first,
                            fit: BoxFit.cover,
                            cacheWidth: 800,
                            errorBuilder: (_, __, ___) => const ColoredBox(
                              color: Color(0xFFF1F5F9),
                              child: Icon(
                                LucideIcons.image,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_photos.length > 1)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '+${_photos.length - 1} фото',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _periodType == 'WEEKLY'
                            ? 'Недельный • $_totalVisits уборок'
                            : 'Месячный • $_totalVisits уборок',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ),
                    if (_badgeCtrl.text.trim().isNotEmpty ||
                        _savingsPercent > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _badgeCtrl.text.trim().isNotEmpty
                              ? _badgeCtrl.text.trim()
                              : '−$_savingsPercent%',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _nameCtrl.text.trim().isEmpty
                      ? 'Название пакета'
                      : _nameCtrl.text.trim(),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _inkPrimary,
                  ),
                ),
                if (_descCtrl.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _descCtrl.text.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: _inkSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _scopeItems
                      .take(4)
                      .map(
                        (s) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _canvasBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            s.label,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_baseKopeks > _discKopeks)
                          Text(
                            formatRubKopeks(_baseKopeks),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        Text(
                          formatRubKopeks(_discKopeks),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            fontFeatures: [FontFeature.tabularFigures()],
                            color: _inkPrimary,
                          ),
                        ),
                        Text(
                          '${formatRubKopeks(perVisitCustomer)} / визит • Оплата только картой',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF059669),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _inkPrimary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Выбрать',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STEP 3: SCHEDULE, RESCHEDULE & SLA RULES
  // ===========================================================================

  Widget _buildStep3ScheduleAndSla() {
    return Form(
      key: _step3FormKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _sectionCard(
            title: 'График и слоты по умолчанию',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Дни недели по умолчанию',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _weekdayItems.map((d) {
                    final selected = _selectedWeekdays.contains(d.$1);
                    return FilterChip(
                      selected: selected,
                      label: Text(d.$2),
                      onSelected: (v) => _markDirty(() {
                        if (v) {
                          _selectedWeekdays.add(d.$1);
                        } else {
                          _selectedWeekdays.remove(d.$1);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Доступные временные слоты',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _presetTimeSlots.map((slot) {
                    final selected = _selectedTimeSlots.contains(slot);
                    return FilterChip(
                      selected: selected,
                      label: Text(slot, style: const TextStyle(fontSize: 12)),
                      onSelected: (v) => _markDirty(() {
                        if (v) {
                          _selectedTimeSlots.add(slot);
                        } else {
                          _selectedTimeSlots.remove(slot);
                        }
                      }),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Операционные правила и SLA',
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cutoffHoursCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Перенос за (ч, 1–72)',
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
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Макс. переносов (0–10)',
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _autoAcceptHoursCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Автоприёмка (ч, 2–72)',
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
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'SLA тревога (ч, 2–72)',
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: _sortOrderCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Порядок сортировки (0 = выше в списке)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Выделенный тариф (Featured)'),
                  subtitle: const Text(
                    'Подсвечивать зелёной рамкой в каталоге',
                  ),
                  value: _isFeatured,
                  onChanged: (v) => _markDirty(() => _isFeatured = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Опубликован для клиентов'),
                  subtitle: const Text(
                    'Отключите, чтобы сохранить как скрытый черновик',
                  ),
                  value: _isActive,
                  onChanged: (v) => _markDirty(() => _isActive = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // PINNED FOOTER & SHARED HELPERS
  // ===========================================================================

  Widget _buildPinnedBottomBar(double bottomInset) {
    final bool actionsDisabled = _isSaving || _isUploadingPhotos;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: _borderSubtle)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          if (_currentStep > 0) ...[
            OutlinedButton(
              onPressed: actionsDisabled ? null : _goPrevStep,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(92, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Назад'),
            ),
            const SizedBox(width: 10),
          ],
          if (_currentStep < 2)
            Expanded(
              child: FilledButton.icon(
                onPressed: actionsDisabled ? null : _goNextStep,
                style: FilledButton.styleFrom(
                  backgroundColor: _inkPrimary,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isUploadingPhotos
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.arrow_right, size: 17),
                label: Text(
                  _isUploadingPhotos ? 'Загрузка фото...' : 'Далее',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            )
          else ...[
            if (!_isEditing) ...[
              OutlinedButton(
                onPressed: actionsDisabled
                    ? null
                    : () => _submit(forceActiveState: false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(110, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Черновик'),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: FilledButton.icon(
                onPressed: actionsDisabled ? null : () => _submit(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isSaving
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.save, size: 17),
                label: Text(
                  _isSaving
                      ? 'Сохраняем...'
                      : (_isEditing
                            ? 'Сохранить изменения'
                            : (_isActive
                                  ? 'Опубликовать пакет'
                                  : 'Сохранить пакет')),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _inkPrimary,
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _splitRow(
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: const Color(0xFF14532D),
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 13.5 : 12.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: valueColor ?? const Color(0xFF14532D),
          ),
        ),
      ],
    );
  }
}

class _ScopeItemDialog extends StatefulWidget {
  final AdminScopeItem? existing;
  final int totalVisits;
  final Set<String> existingCodes;
  final String Function(String label) slugify;

  const _ScopeItemDialog({
    this.existing,
    required this.totalVisits,
    required this.existingCodes,
    required this.slugify,
  });

  @override
  State<_ScopeItemDialog> createState() => _ScopeItemDialogState();
}

class _ScopeItemDialogState extends State<_ScopeItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelCtrl;
  late final TextEditingController _visitsCtrl;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.existing?.label ?? '');
    _visitsCtrl = TextEditingController(
      text:
          (widget.existing != null && widget.existing!.visitNumbers.isNotEmpty)
          ? widget.existing!.visitNumbers.join(', ')
          : '',
    );
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _visitsCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final label = _labelCtrl.text.trim();
    final rawVisits = _visitsCtrl.text.trim();
    final visitNums = rawVisits.isEmpty
        ? <int>[]
        : (rawVisits
              .split(RegExp(r'[,\s]+'))
              .where((s) => s.isNotEmpty)
              .map(int.parse)
              .toSet()
              .toList()
            ..sort());

    var code = widget.existing?.code ?? widget.slugify(label);
    if (widget.existingCodes.contains(code)) {
      code = '${code}_${widget.existingCodes.length + 1}';
    }

    Navigator.of(context)
        .pop(AdminScopeItem(code: code, label: label, visitNumbers: visitNums));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        widget.existing == null
            ? 'Добавить задачу в чек-лист'
            : 'Изменить задачу',
        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _labelCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Название задачи *',
                hintText: 'Например: Мытьё окон или уборка кухни',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().length < 2)
                  ? 'Минимум 2 символа'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _visitsCtrl,
              decoration: InputDecoration(
                labelText: 'Визиты (пусто = каждый визит)',
                hintText: 'Например: 1, 3 (из ${widget.totalVisits})',
                border: const OutlineInputBorder(),
              ),
              validator: (v) {
                final raw = (v ?? '').trim();
                if (raw.isEmpty) return null;
                final parts = raw
                    .split(RegExp(r'[,\s]+'))
                    .where((s) => s.isNotEmpty);
                for (final p in parts) {
                  final n = int.tryParse(p);
                  if (n == null || n < 1 || n > 31) {
                    return 'Укажите номера визитов от 1 до 31 через запятую';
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0F172A),
          ),
          onPressed: _save,
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
