import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/router/route_names.dart';
import '../../chat/data/chat_repository.dart';
import '../data/job_model.dart';
import '../providers/job_detail_provider.dart'
    show
        AssignableWorkerModel,
        availableWorkersForJobProvider,
        jobAuditLogsProvider,
        jobDetailProvider;
import '../providers/job_provider.dart' show jobStatsProvider, jobsListProvider;

typedef WorkerSelectCallback = void Function(String workerId);
typedef StatusTranslator = String Function(String status);

class _BroadcastFormResult {
  final String customMessage;
  final bool onlySameCity;

  const _BroadcastFormResult({
    required this.customMessage,
    required this.onlySameCity,
  });
}

class JobDetailScreen extends ConsumerStatefulWidget {
  final String jobId;
  const JobDetailScreen({super.key, required this.jobId});

  @override
  ConsumerState<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends ConsumerState<JobDetailScreen> {
  bool _isProcessing = false;
  bool _isStartingChat = false;

  void _invalidateJobCaches() {
    ref.invalidate(jobDetailProvider(widget.jobId));
    ref.invalidate(jobAuditLogsProvider(widget.jobId));
    ref.invalidate(jobStatsProvider);
    ref.invalidate(jobsListProvider);
  }

  Future<void> _safeRefresh() async {
    ref.invalidate(jobDetailProvider(widget.jobId));
    try {
      await ref.read(jobDetailProvider(widget.jobId).future);
    } catch (_) {
      // Error UI is handled by jobAsync.when
    }
  }

  // ==========================================
  // HARDWARE INTEGRATIONS
  // ==========================================
  Future<void> _makeCall(String? mobile) async {
    if (mobile == null || mobile.trim().isEmpty) return;

    final cleanNumber = mobile.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri launchUri = Uri(scheme: 'tel', path: cleanNumber);

    try {
      await launchUrl(launchUri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Невозможно открыть набор номера на этом устройстве'),
          ),
        );
      }
    }
  }

  Future<void> _startChat({
    required String participantId,
    String? partnerName,
    String? partnerAvatar,
  }) async {
    if (_isStartingChat) return;
    setState(() => _isStartingChat = true);

    try {
      final session = await ref
          .read(chatRepositoryProvider)
          .initiateChat(participantId);
      if (!mounted) return;

      final uri = Uri(
        path: '${AppRoutes.chatDetail}/${session.id}/$participantId',
        queryParameters: {
          if (partnerName != null && partnerName.trim().isNotEmpty)
            'partnerName': partnerName.trim(),
          if (partnerAvatar != null && partnerAvatar.trim().isNotEmpty)
            'partnerAvatar': partnerAvatar.trim(),
        },
      );
      context.push(uri.toString());
    } catch (e) {
      if (mounted) {
        final msg = ApiException.fromDioException(e).message;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка создания чата: $msg'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isStartingChat = false);
    }
  }

  // ==========================================
  // API MUTATIONS
  // ==========================================
  Future<void> _unassignWorker() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      await ref
          .read(apiClientProvider)
          .dio
          .patch('/jobs/admin/${widget.jobId}/unassign');

      if (!mounted) return;
      _invalidateJobCaches();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Исполнитель успешно снят с заказа'),
          backgroundColor: Colors.orange,
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = ApiException.fromDioException(e).message;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _updateJobStatus(String status, {String? workerId}) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      await ref
          .read(apiClientProvider)
          .dio
          .patch(
            '/jobs/admin/${widget.jobId}/status',
            data: {
              'status': status,
              if (workerId != null) 'workerId': workerId,
            },
          );

      if (!mounted) return;
      _invalidateJobCaches();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            workerId != null
                ? 'Исполнитель успешно назначен'
                : 'Статус заказа обновлен',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = ApiException.fromDioException(e).message;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _confirmAndUpdatePaymentStatus(String paymentStatus) async {
    if (_isProcessing) return;

    if (paymentStatus == 'PENDING') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Сбросить статус оплаты?'),
          content: const Text(
            'Статус оплаты заказа вернется в ожидание (PENDING). Продолжить?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Сбросить',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    await _updatePaymentStatus(paymentStatus);
  }

  Future<void> _updatePaymentStatus(String paymentStatus) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .patch(
            '/jobs/admin/${widget.jobId}/payment-status',
            data: {'paymentStatus': paymentStatus},
          );

      if (!mounted) return;
      _invalidateJobCaches();

      final msg = (response.data is Map && response.data['message'] != null)
          ? response.data['message'].toString()
          : 'Статус оплаты обновлен';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: paymentStatus == 'PAID'
              ? Colors.green
              : Colors.orange,
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = ApiException.fromDioException(e).message;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _broadcastToEligibleWorkers({
    String? customMessage,
    required bool onlySameCity,
  }) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .post(
            '/jobs/admin/${widget.jobId}/broadcast',
            data: {
              if (customMessage != null && customMessage.trim().isNotEmpty)
                'customMessage': customMessage.trim(),
              'onlySameCity': onlySameCity,
            },
          );

      if (!mounted) return;
      _invalidateJobCaches();

      final msg = (response.data is Map && response.data['message'] != null)
          ? response.data['message'].toString()
          : 'Рассылка выполнена';
      final sentCount =
          (response.data is Map && response.data['sentCount'] != null)
          ? int.tryParse(response.data['sentCount'].toString()) ?? 0
          : 0;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: sentCount > 0 ? Colors.green : Colors.orange,
        ),
      );
    } catch (e) {
      if (mounted) {
        final msg = ApiException.fromDioException(e).message;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  // ==========================================
  // MODALS & DIALOGS
  // ==========================================
  void _showAssignWorkerModal(JobModel job) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _AssignWorkerBottomSheet(
        job: job,
        onWorkerSelected: (workerId) {
          Navigator.pop(sheetContext);
          _updateJobStatus('ACCEPTED', workerId: workerId);
        },
      ),
    );
  }

  Future<void> _showBroadcastDialog(JobModel job) async {
    final result = await showDialog<_BroadcastFormResult>(
      context: context,
      builder: (_) => _BroadcastDialog(job: job),
    );

    if (result != null && mounted) {
      await _broadcastToEligibleWorkers(
        customMessage: result.customMessage,
        onlySameCity: result.onlySameCity,
      );
    }
  }

  void _showAuditLogsModal(JobModel job) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) =>
          _AuditLogsBottomSheet(job: job, statusTranslator: _getStatusText),
    );
  }

  void _showCancelDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Отменить заказ?'),
        content: const Text(
          'Вы уверены, что хотите отменить этот заказ? Это действие нельзя отменить.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Нет'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.pop(dialogContext);
              _updateJobStatus('CANCELLED');
            },
            child: const Text(
              'Да, отменить',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  void _showUnassignDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Снять исполнителя?'),
        content: const Text(
          'Вы уверены, что хотите снять текущего исполнителя? Заказ снова перейдет в статус поиска, и вам нужно будет назначить нового мастера.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () {
              Navigator.pop(dialogContext);
              _unassignWorker();
            },
            child: const Text(
              'Да, снять',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  void _openPhotoGalleryViewer({
    required String title,
    required List<String> photos,
    required int initialIndex,
  }) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _FullScreenGalleryViewer(
          title: title,
          photos: photos,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  // ==========================================
  // BUILD METHOD
  // ==========================================
  @override
  Widget build(BuildContext context) {
    final jobAsync = ref.watch(jobDetailProvider(widget.jobId));

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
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
          'Детали заказа',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.refresh_cw, size: 18),
            tooltip: 'Обновить',
            onPressed: _safeRefresh,
          ),
          jobAsync.when(
            data: (job) => IconButton(
              icon: const Icon(LucideIcons.timeline, color: Colors.blueGrey),
              tooltip: 'История изменений',
              onPressed: () => _showAuditLogsModal(job),
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
        ],
      ),
      body: jobAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.circle_exclamation_point,
                  color: Colors.red,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text(
                  'Ошибка загрузки заказа: ${ApiException.fromDioException(err).message}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _safeRefresh,
                  icon: const Icon(LucideIcons.refresh_cw, size: 16),
                  label: const Text('Повторить'),
                ),
              ],
            ),
          ),
        ),
        data: (job) => RefreshIndicator(
          onRefresh: _safeRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. LIVE SLA TIMER & STALE-JOB ALERT BANNER
                if (job.isWaitingForWorker) ...[
                  _SlaAlertBanner(
                    job: job,
                    onBroadcastTap: _isProcessing
                        ? null
                        : () => _showBroadcastDialog(job),
                    onAssignTap: _isProcessing
                        ? null
                        : () => _showAssignWorkerModal(job),
                  ),
                  const SizedBox(height: 16),
                ],

                // 2. HEADER CARD
                _buildHeaderCard(job),
                const SizedBox(height: 16),

                // 3. CUSTOMER & WORKER TILES
                if (job.customerId != null && job.customerId!.isNotEmpty)
                  _buildProfileTile(
                    title: 'Заказчик',
                    name: job.customerName ?? 'Неизвестно',
                    mobile: job.customerMobile,
                    imageUrl: job.customerImage,
                    participantId: job.customerId!,
                  ),
                const SizedBox(height: 16),

                if (job.workerId != null && job.workerId!.isNotEmpty)
                  _buildProfileTile(
                    title: 'Исполнитель',
                    name: job.workerName ?? 'Неизвестно',
                    mobile: job.workerMobile,
                    imageUrl: job.workerImage,
                    participantId: job.workerId!,
                  )
                else
                  _buildEmptyWorkerTile(),

                const SizedBox(height: 24),

                // 4. DESCRIPTION
                const Text(
                  'Описание задачи',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Text(
                    (job.description != null &&
                            job.description!.trim().isNotEmpty)
                        ? job.description!
                        : 'Описание отсутствует',
                    style: const TextStyle(fontSize: 15, height: 1.4),
                  ),
                ),

                // 5. BEFORE / AFTER COMPLETION PHOTO VERIFICATION
                const SizedBox(height: 24),
                _buildBeforeAfterPhotoSection(job),

                // 6. ADMIN ACTION PANEL
                const SizedBox(height: 24),
                if (job.status != 'CANCELLED') _buildAdminActionPanel(job),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // BEFORE / AFTER PHOTO VERIFICATION SECTION
  // ==========================================
  Widget _buildBeforeAfterPhotoSection(JobModel job) {
    final hasBefore = job.photos.isNotEmpty;
    final hasAfter = job.completionPhotos.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.camera,
                size: 18,
                color: Color(0xFF0F172A),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Фотоконтроль (ДО и ПОСЛЕ)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (hasAfter) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Отчет (${job.completionPhotos.length})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade800,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),

          // Customer "BEFORE" Photos
          Text(
            'Фото ДО начала работ (от заказчика: ${job.photos.length})',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 8),
          if (!hasBefore)
            _buildEmptyPhotosPlaceholder('Заказчик не прикрепил исходные фото')
          else
            _buildHorizontalPhotoStrip(
              title: 'Фото ДО (Заказчик)',
              photos: job.photos,
              badgeColor: Colors.blue,
              badgeText: 'ДО',
            ),

          const Divider(height: 28),

          // Worker "AFTER" Completion Photos
          Row(
            children: [
              Expanded(
                child: Text(
                  'Фото ПОСЛЕ выполнения (от мастера: ${job.completionPhotos.length})',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
                ),
              ),
              if (job.completedAt != null) ...[
                const SizedBox(width: 8),
                Text(
                  DateFormat('dd.MM HH:mm').format(job.completedAt!.toLocal()),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (!hasAfter)
            _buildEmptyPhotosPlaceholder(
              job.status == 'COMPLETED'
                  ? 'Заказ завершен без загрузки фотоотчета'
                  : 'Фотоотчет появится после завершения работы мастером',
            )
          else
            _buildHorizontalPhotoStrip(
              title: 'Фото ПОСЛЕ (Мастер)',
              photos: job.completionPhotos,
              badgeColor: Colors.green,
              badgeText: 'ПОСЛЕ',
            ),

          // Payment & Quality Verification Action when COMPLETED
          if (job.status == 'COMPLETED') ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: job.isPaid ? Colors.green.shade50 : Colors.amber.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: job.isPaid
                      ? Colors.green.shade200
                      : Colors.amber.shade300,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        job.isPaid
                            ? LucideIcons.circle_check
                            : LucideIcons.clock,
                        color: job.isPaid
                            ? Colors.green.shade700
                            : Colors.amber.shade900,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          job.isPaid
                              ? (job.isCashJob
                                    ? 'Оплата наличными подтверждена (CASH_CONFIRMED)'
                                    : 'Фотоотчет проверен • Оплата подтверждена (PAID)')
                              : (job.paymentStatus == 'CASH_DUE'
                                    ? 'Ожидает подтверждения наличных от мастера (CASH_DUE)'
                                    : 'Ожидает подтверждения оплаты (PAYMENT_PENDING)'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: job.isPaid
                                ? Colors.green.shade900
                                : Colors.amber.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: !job.isPaid
                        ? ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _isProcessing
                                ? null
                                : () => _confirmAndUpdatePaymentStatus('PAID'),
                            child: const Text(
                              'Подтвердить оплату',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : TextButton(
                            onPressed: _isProcessing
                                ? null
                                : () =>
                                      _confirmAndUpdatePaymentStatus('PENDING'),
                            child: const Text(
                              'Сбросить статус оплаты',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyPhotosPlaceholder(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.image, size: 18, color: Colors.grey.shade400),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.grey.shade500,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalPhotoStrip({
    required String title,
    required List<String> photos,
    required Color badgeColor,
    required String badgeText,
  }) {
    return SizedBox(
      height: 110,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final photoUrl = photos[index];
          return GestureDetector(
            onTap: () => _openPhotoGalleryViewer(
              title: title,
              photos: photos,
              initialIndex: index,
            ),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    photoUrl,
                    width: 110,
                    height: 110,
                    cacheWidth: 240,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 110,
                      height: 110,
                      color: Colors.grey.shade200,
                      child: const Icon(
                        LucideIcons.image_off,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.maximize_2,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==========================================
  // UI HELPERS
  // ==========================================
  Widget _buildHeaderCard(JobModel job) {
    final shortId = job.id.length >= 8
        ? job.id.substring(0, 8).toUpperCase()
        : job.id.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _getStatusColor(job.status)
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _getStatusText(job.status),
                        style: TextStyle(
                          color: _getStatusColor(job.status),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (job.status == 'COMPLETED')
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: job.isPaid
                              ? Colors.green.shade50
                              : Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          job.isPaid
                              ? (job.isCashJob
                                    ? 'Оплачен наличными'
                                    : 'Оплачен')
                              : (job.paymentStatus == 'CASH_DUE'
                                    ? 'Ждет наличные'
                                    : 'Ждет оплаты'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: job.isPaid
                                ? Colors.green.shade800
                                : Colors.amber.shade900,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '№ $shortId',
                style: const TextStyle(
                  color: Colors.grey,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            job.categoryName ?? 'Без категории',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          if (job.subcategoryName != null &&
              job.subcategoryName!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                job.subcategoryName!,
                style: const TextStyle(color: Colors.grey, fontSize: 14),
              ),
            ),
          const Divider(height: 32),
          Row(
            children: [
              const Icon(LucideIcons.wallet, size: 20, color: Colors.blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  job.budget != null
                      ? '${job.budget!.toStringAsFixed(0)} ₽'
                      : 'Не указан',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                job.isCashJob ? LucideIcons.banknote : LucideIcons.credit_card,
                size: 20,
                color: job.isCashJob ? Colors.green.shade700 : Colors.indigo,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  job.isCashJob
                      ? 'Оплата: Наличные'
                      : (job.paymentMethod == 'B2B'
                            ? 'Оплата: Безналичный счет (B2B)'
                            : 'Оплата: Карта онлайн'),
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(LucideIcons.map_pin, size: 20, color: Colors.red),
              const SizedBox(width: 8),
              Expanded(child: Text(job.pickupAddress ?? 'Адрес не указан')),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(LucideIcons.calendar, size: 20, color: Colors.orange),
              const SizedBox(width: 8),
              Text(
                DateFormat('dd.MM.yyyy HH:mm').format(job.createdAt.toLocal()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTile({
    required String title,
    required String name,
    required String? mobile,
    required String? imageUrl,
    required String participantId,
  }) {
    final hasImage = imageUrl != null && imageUrl.trim().isNotEmpty;
    final hasPhone = mobile != null && mobile.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            color: Colors.grey,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: Colors.grey.shade100,
                backgroundImage: hasImage
                    ? ResizeImage(NetworkImage(imageUrl), width: 120)
                    : null,
                onBackgroundImageError: hasImage ? (_, __) {} : null,
                child: !hasImage
                    ? const Icon(LucideIcons.user, color: Colors.grey)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      hasPhone ? mobile : 'Нет телефона',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(
                  LucideIcons.phone,
                  color: hasPhone ? Colors.green : Colors.grey.shade300,
                ),
                onPressed: hasPhone ? () => _makeCall(mobile) : null,
              ),
              IconButton(
                icon: _isStartingChat
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(
                        LucideIcons.message_circle,
                        color: Colors.blue,
                      ),
                onPressed: _isStartingChat
                    ? null
                    : () => _startChat(
                        participantId: participantId,
                        partnerName: name,
                        partnerAvatar: imageUrl,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyWorkerTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Исполнитель',
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: const Row(
            children: [
              Icon(LucideIcons.circle_exclamation_point, color: Colors.orange),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Исполнитель еще не назначен',
                  style: TextStyle(
                    color: Colors.orange,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAdminActionPanel(JobModel job) {
    final hasNoWorker = job.workerId == null || job.workerId!.trim().isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Действия администратора',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),

        // Broadcast Push Button (Available whenever job is PENDING & unassigned)
        if (job.status == 'PENDING' && hasNoWorker) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.indigo,
                side: BorderSide(color: Colors.indigo.shade300, width: 1.5),
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _isProcessing ? null : () => _showBroadcastDialog(job),
              icon: const Icon(LucideIcons.megaphone, size: 18),
              label: Text(
                job.lastBroadcastAt != null
                    ? 'Повторить Push-рассылку мастерам'
                    : 'Разослать Push подходящим мастерам',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (job.status != 'COMPLETED')
          Row(
            children: [
              if (job.status == 'PENDING' && hasNoWorker) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isProcessing
                        ? null
                        : () => _showAssignWorkerModal(job),
                    icon: _isProcessing
                        ? const SizedBox.shrink()
                        : const Icon(
                            LucideIcons.user_check,
                            color: Colors.white,
                            size: 18,
                          ),
                    label: _isProcessing
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Назначить',
                              maxLines: 1,
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              if (!hasNoWorker &&
                  (job.status == 'ACCEPTED' || job.status == 'ONGOING')) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange.shade50,
                      foregroundColor: Colors.orange,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _isProcessing ? null : _showUnassignDialog,
                    icon: const Icon(LucideIcons.user_minus, size: 18),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Снять мастера', maxLines: 1),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade50,
                    foregroundColor: Colors.red,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      vertical: 16,
                      horizontal: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isProcessing ? null : _showCancelDialog,
                  icon: const Icon(LucideIcons.circle_x, size: 18),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Отменить заказ', maxLines: 1),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'PENDING':
        return Colors.orange;
      case 'ACCEPTED':
        return Colors.blue;
      case 'ONGOING':
        return Colors.purple;
      case 'COMPLETED':
        return Colors.green;
      case 'CANCELLED':
      case 'REFUSED':
        return Colors.red;
      case 'DISPUTED':
        return Colors.redAccent;
      default:
        return Colors.grey;
    }
  }

  String _getStatusText(String status) {
    switch (status) {
      case 'PENDING':
        return 'Поиск исполнителя';
      case 'ACCEPTED':
        return 'Принят';
      case 'ONGOING':
        return 'В процессе';
      case 'COMPLETED':
        return 'Завершен';
      case 'CANCELLED':
        return 'Отменен';
      case 'REFUSED':
        return 'Отказ';
      case 'DISPUTED':
        return 'Спор';
      default:
        return status;
    }
  }
}

// ==========================================
// BROADCAST DIALOG (Properly disposes controller)
// ==========================================
class _BroadcastDialog extends StatefulWidget {
  final JobModel job;

  const _BroadcastDialog({required this.job});

  @override
  State<_BroadcastDialog> createState() => _BroadcastDialogState();
}

class _BroadcastDialogState extends State<_BroadcastDialog> {
  final _msgController = TextEditingController();
  late bool _onlySameCity;

  @override
  void initState() {
    super.initState();
    _onlySameCity =
        widget.job.city != null && widget.job.city!.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _msgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(LucideIcons.megaphone, color: Colors.indigo, size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Push-рассылка мастерам',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Уведомление получат только активные и одобренные мастера, зарегистрированные в категории «${job.categoryName ?? "Услуга"}»${job.subcategoryName != null ? " (${job.subcategoryName})" : ""}.',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade700,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _msgController,
              maxLines: 3,
              maxLength: 250,
              decoration: InputDecoration(
                labelText: 'Текст сообщения (необязательно)',
                hintText: 'Оставьте пустым для стандартного текста с ценой и адресом...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (job.city != null && job.city!.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _onlySameCity,
                activeColor: Colors.indigo,
                title: Text(
                  'Только мастерам из г. ${job.city}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onChanged: (val) =>
                    setState(() => _onlySameCity = val ?? false),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(
            context,
            _BroadcastFormResult(
              customMessage: _msgController.text,
              onlySameCity: _onlySameCity,
            ),
          ),
          icon: const Icon(LucideIcons.send, size: 16),
          label: const Text('Отправить Push'),
        ),
      ],
    );
  }
}

// ==========================================
// LIVE SLA TIMER & STALE-JOB ALERT BANNER
// ==========================================
class _SlaAlertBanner extends StatefulWidget {
  final JobModel job;
  final VoidCallback? onBroadcastTap;
  final VoidCallback? onAssignTap;

  const _SlaAlertBanner({
    required this.job,
    this.onBroadcastTap,
    this.onAssignTap,
  });

  @override
  State<_SlaAlertBanner> createState() => _SlaAlertBannerState();
}

class _SlaAlertBannerState extends State<_SlaAlertBanner> {
  Timer? _timer;
  late Duration _elapsed;

  @override
  void initState() {
    super.initState();
    _elapsed = DateTime.now().difference(widget.job.createdAt.toLocal());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _elapsed = DateTime.now().difference(widget.job.createdAt.toLocal());
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant _SlaAlertBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.job.createdAt != widget.job.createdAt) {
      _elapsed = DateTime.now().difference(widget.job.createdAt.toLocal());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    final hStr = hours.toString().padLeft(2, '0');
    final mStr = minutes.toString().padLeft(2, '0');
    final sStr = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hStr:$mStr:$sStr' : '$mStr:$sStr';
  }

  @override
  Widget build(BuildContext context) {
    final mins = _elapsed.inMinutes;
    final isCritical = mins >= 30;
    final isWarning = mins >= 15 && mins < 30;

    final Color bgColor = isCritical
        ? Colors.red.shade50
        : (isWarning ? Colors.amber.shade50 : Colors.blue.shade50);
    final Color borderColor = isCritical
        ? Colors.red.shade300
        : (isWarning ? Colors.amber.shade300 : Colors.blue.shade200);
    final Color textColor = isCritical
        ? Colors.red.shade900
        : (isWarning ? Colors.amber.shade900 : Colors.blue.shade900);

    final String headline = isCritical
        ? 'Нарушение SLA! Заказ без мастера более 30 мин'
        : (isWarning
              ? 'Внимание SLA: клиент ждет назначения более 15 мин'
              : 'Ожидание назначения исполнителя');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: isCritical ? 1.5 : 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isCritical ? LucideIcons.flame : LucideIcons.clock,
                color: textColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  headline,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  _formatDuration(_elapsed),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (widget.job.lastBroadcastAt != null) ...[
            const SizedBox(height: 6),
            Text(
              'Последняя Push-рассылка: ${DateFormat('HH:mm').format(widget.job.lastBroadcastAt!.toLocal())}',
              style: TextStyle(
                fontSize: 12,
                color: textColor.withValues(alpha: 0.8),
              ),
            ),
          ],
          if (isWarning || isCritical) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isCritical
                          ? Colors.red
                          : Colors.amber.shade800,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: widget.onBroadcastTap,
                    icon: const Icon(LucideIcons.megaphone, size: 15),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Push-рассылка',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textColor,
                      side: BorderSide(color: borderColor),
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: widget.onAssignTap,
                    icon: const Icon(LucideIcons.user_check, size: 15),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Выбрать вручную',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ==========================================
// FULL-SCREEN ZOOMABLE PHOTO GALLERY VIEWER
// ==========================================
class _FullScreenGalleryViewer extends StatefulWidget {
  final String title;
  final List<String> photos;
  final int initialIndex;

  const _FullScreenGalleryViewer({
    required this.title,
    required this.photos,
    required this.initialIndex,
  });

  @override
  State<_FullScreenGalleryViewer> createState() =>
      _FullScreenGalleryViewerState();
}

class _FullScreenGalleryViewerState extends State<_FullScreenGalleryViewer> {
  late PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${widget.title} (${_currentIndex + 1}/${widget.photos.length})',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.photos.length,
        onPageChanged: (idx) => setState(() => _currentIndex = idx),
        itemBuilder: (context, index) {
          return InteractiveViewer(
            minScale: 0.8,
            maxScale: 5.0,
            child: Center(
              child: Image.network(
                widget.photos[index],
                fit: BoxFit.contain,
                loadingBuilder: (ctx, child, progress) {
                  if (progress == null) return child;
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  );
                },
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(
                    LucideIcons.image_off,
                    color: Colors.white54,
                    size: 48,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ==========================================
// BOTTOM SHEET WIDGET: CATEGORY-FILTERED WORKER ASSIGNMENT
// ==========================================
class _AssignWorkerBottomSheet extends ConsumerStatefulWidget {
  final JobModel job;
  final WorkerSelectCallback onWorkerSelected;

  const _AssignWorkerBottomSheet({
    required this.job,
    required this.onWorkerSelected,
  });

  @override
  ConsumerState<_AssignWorkerBottomSheet> createState() =>
      _AssignWorkerBottomSheetState();
}

class _AssignWorkerBottomSheetState
    extends ConsumerState<_AssignWorkerBottomSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<String> _buildRequiredBadges() {
    final List<String> badges = [];
    if (widget.job.categoryName != null &&
        widget.job.categoryName!.trim().isNotEmpty) {
      badges.add(widget.job.categoryName!.trim());
    }
    if (widget.job.subcategoryName != null &&
        widget.job.subcategoryName!.trim().isNotEmpty) {
      for (final sub in widget.job.subcategoryName!.split(',')) {
        final trimmed = sub.trim();
        if (trimmed.isNotEmpty && !badges.contains(trimmed)) {
          badges.add(trimmed);
        }
      }
    }
    return badges;
  }

  @override
  Widget build(BuildContext context) {
    final workersAsync = ref.watch(availableWorkersForJobProvider(widget.job));
    final requiredBadges = _buildRequiredBadges();

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Подходящие исполнители',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.refresh_cw, size: 18),
                    tooltip: 'Обновить список',
                    onPressed: () => ref.invalidate(
                      availableWorkersForJobProvider(widget.job),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            if (requiredBadges.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Фильтр по специализации заказа:',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: requiredBadges.map((badge) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.blue.shade200),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.check_check,
                                size: 13,
                                color: Colors.blue.shade700,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                badge,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: TextField(
                controller: _searchController,
                onChanged: (val) =>
                    setState(() => _searchQuery = val.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Поиск по имени, телефону или городу...',
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey.shade200),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),

            Expanded(
              child: workersAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.circle_exclamation_point,
                          color: Colors.red,
                          size: 36,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Ошибка загрузки исполнителей: ${ApiException.fromDioException(e).message}',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => ref.invalidate(
                            availableWorkersForJobProvider(widget.job),
                          ),
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (List<AssignableWorkerModel> workers) {
                  final filtered = _searchQuery.isEmpty
                      ? workers
                      : workers.where((w) {
                          final nameMatch = w.name.toLowerCase().contains(
                            _searchQuery,
                          );
                          final phoneMatch = (w.mobile ?? '')
                              .toLowerCase()
                              .contains(_searchQuery);
                          final cityMatch = (w.city ?? '')
                              .toLowerCase()
                              .contains(_searchQuery);
                          return nameMatch || phoneMatch || cityMatch;
                        }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.user_x,
                              size: 48,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              workers.isEmpty
                                  ? 'Нет активных подтвержденных исполнителей, зарегистрированных во всех категориях и подкатегориях этого заказа.'
                                  : 'По вашему запросу исполнители не найдены.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    controller: scrollController,
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final worker = filtered[index];
                      final hasAvatar =
                          worker.avatarUrl != null &&
                          worker.avatarUrl!.trim().isNotEmpty;
                      final blockedForCashJob =
                          widget.job.isCashJob && worker.isCashBlocked;

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: CircleAvatar(
                          radius: 24,
                          backgroundColor: Colors.blueGrey.shade50,
                          backgroundImage: hasAvatar
                              ? ResizeImage(
                                  NetworkImage(worker.avatarUrl!),
                                  width: 100,
                                )
                              : null,
                          onBackgroundImageError: hasAvatar ? (_, __) {} : null,
                          child: !hasAvatar
                              ? const Icon(LucideIcons.user)
                              : null,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                worker.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.star_rounded,
                              size: 16,
                              color: Colors.amber,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              worker.rating.toStringAsFixed(1),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (worker.mobile != null &&
                                    worker.mobile!.isNotEmpty)
                                  worker.mobile!,
                                if (worker.city != null &&
                                    worker.city!.isNotEmpty)
                                  worker.city!,
                                if (worker.hasVehicle) 'Есть авто',
                              ].join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            if (blockedForCashJob) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Наличные заблокированы (долг)',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.red.shade700,
                                ),
                              ),
                            ],
                            if (worker.categoryNames.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                worker.categoryNames.join(', '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.blue.shade700,
                                ),
                              ),
                            ],
                          ],
                        ),
                        trailing: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: blockedForCashJob
                                ? Colors.grey.shade400
                                : Colors.blue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: blockedForCashJob
                              ? null
                              : () => widget.onWorkerSelected(worker.id),
                          child: const Text('Выбрать'),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// ==========================================
// BOTTOM SHEET WIDGET: AUDIT LOGS
// ==========================================
class _AuditLogsBottomSheet extends ConsumerWidget {
  final JobModel job;
  final StatusTranslator statusTranslator;

  const _AuditLogsBottomSheet({
    required this.job,
    required this.statusTranslator,
  });

  Color _colorFromTone(String? tone, String eventType, String? newStatus) {
    switch (tone?.trim().toLowerCase()) {
      case 'success':
        return const Color(0xFF16A34A);
      case 'danger':
        return const Color(0xFFDC2626);
      case 'warning':
        return const Color(0xFFEA580C);
      case 'info':
        return const Color(0xFF2563EB);
      case 'accent':
        return const Color(0xFF7C3AED);
      case 'neutral':
        return Colors.grey.shade500;
      default:
        return _getEventColor(eventType, newStatus);
    }
  }

  Color _detailColorFromTone(String tone) {
    switch (tone.trim().toLowerCase()) {
      case 'success':
        return const Color(0xFF16A34A);
      case 'danger':
        return const Color(0xFFDC2626);
      case 'warning':
        return const Color(0xFFB45309);
      case 'info':
        return Colors.indigo;
      case 'accent':
        return const Color(0xFF7C3AED);
      default:
        return const Color(0xFF0F172A);
    }
  }

  Color _getEventColor(String rawEventType, String? newStatus) {
    final eventType = rawEventType.trim().toUpperCase();
    final status = newStatus?.trim().toUpperCase();

    if (status == 'COMPLETED' ||
        eventType == 'JOB_COMPLETED_BY_WORKER' ||
        eventType == 'JOB_PAID_BY_CUSTOMER' ||
        eventType == 'PAYMENT_CONFIRMED' ||
        eventType == 'PAYMENT_CAPTURED' ||
        eventType == 'PAYMENT_SUCCEEDED' ||
        eventType == 'CASH_CONFIRMED' ||
        eventType == 'CASH_PAYMENT_CONFIRMED' ||
        eventType == 'CUSTOMER_CONFIRMED_CASH_PAYMENT' ||
        eventType == 'WORKER_PAYOUT_COMPLETED' ||
        eventType == 'PAYOUT_COMPLETED' ||
        eventType == 'B2B_INVOICE_PAID' ||
        eventType == 'JOB_DISPUTE_RESOLVED_BY_ADMIN' ||
        eventType == 'ADMIN_RESOLVED_CASH_DISPUTE' ||
        eventType == 'CASH_DISPUTE_RESOLVED_BY_ADMIN') {
      return const Color(0xFF16A34A);
    }

    if (status == 'CANCELLED' ||
        status == 'REFUSED' ||
        eventType == 'JOB_REJECTED_BY_WORKER' ||
        eventType == 'JOB_REFUSED_BY_WORKER' ||
        eventType == 'JOB_DECLINED_BY_WORKER' ||
        eventType == 'JOB_CANCELLED_BY_CUSTOMER' ||
        eventType == 'JOB_CANCELED_BY_CUSTOMER' ||
        eventType == 'JOB_CANCELLED_BY_ADMIN' ||
        eventType == 'JOB_CANCELED_BY_ADMIN' ||
        eventType == 'ADMIN_PAYMENT_REFUNDED' ||
        eventType == 'PAYMENT_REFUNDED' ||
        eventType == 'PAYMENT_FAILED' ||
        eventType == 'PAYMENT_CANCELED' ||
        eventType == 'PAYMENT_CANCELLED' ||
        eventType == 'WORKER_PAYOUT_FAILED' ||
        eventType == 'JOB_DELETED_BY_ADMIN') {
      return const Color(0xFFDC2626);
    }

    if (status == 'DISPUTED' ||
        eventType.contains('DISPUTE') ||
        eventType == 'CUSTOMER_CASH_CONFIRM_REQUIRED' ||
        eventType == 'WORKER_UNASSIGNED_BY_ADMIN' ||
        eventType == 'WORKER_REVOKED_BY_ADMIN' ||
        eventType == 'JOB_PAYMENT_REVERTED_BY_ADMIN' ||
        eventType == 'CASH_COMMISSION_REVERSED' ||
        eventType == 'REVIEW_APPEALED') {
      return const Color(0xFFEA580C);
    }

    if (eventType == 'JOB_BROADCAST_SENT_BY_ADMIN' ||
        eventType == 'JOB_SLA_BROADCAST_SENT' ||
        eventType == 'B2B_INVOICE_CREATED' ||
        eventType.startsWith('REVIEW_')) {
      return Colors.indigo;
    }

    if (status == 'ACCEPTED' ||
        eventType == 'WORKER_ASSIGNED_BY_ADMIN' ||
        eventType == 'JOB_ASSIGNED_BY_ADMIN' ||
        eventType == 'JOB_ACCEPTED_BY_WORKER' ||
        eventType == 'CUSTOMER_SELECTED_CASH_PAYMENT' ||
        eventType == 'JOB_CASH_PAYMENT_SELECTED' ||
        eventType == 'WORKER_CONFIRMED_CASH_RECEIVED' ||
        eventType == 'WORKER_CONFIRMED_CASH_PAYMENT' ||
        eventType == 'WORKER_CASH_CONFIRMED' ||
        eventType == 'PAYMENT_INITIATED' ||
        eventType == 'JOB_PAYMENT_INITIATED' ||
        eventType == 'SAFE_DEAL_INITIATED' ||
        eventType == 'WORKER_PAYOUT_INITIATED') {
      return const Color(0xFF2563EB);
    }

    if (status == 'ONGOING' ||
        eventType == 'JOB_STARTED_BY_WORKER' ||
        eventType == 'JOB_PRICE_NEGOTIATED_BY_ADMIN' ||
        eventType == 'JOB_BUDGET_UPDATED_BY_WORKER' ||
        eventType == 'JOB_BUDGET_UPDATED_BY_ADMIN' ||
        eventType == 'JOB_UPDATED_BY_CUSTOMER' ||
        eventType == 'JOB_EDITED_BY_CUSTOMER' ||
        eventType == 'JOB_UPDATED_BY_ADMIN') {
      return const Color(0xFF7C3AED);
    }

    return Colors.grey.shade500;
  }

  String _formatEventName(String rawEventType) {
    final eventType = rawEventType.trim().toUpperCase();
    switch (eventType) {
      // Job Lifecycle
      case 'JOB_CREATED':
      case 'JOB_CREATED_BY_CUSTOMER':
        return 'Заказ создан клиентом';
      case 'JOB_CREATED_BY_ADMIN':
        return 'Заказ создан администратором';
      case 'JOB_UPDATED_BY_CUSTOMER':
      case 'JOB_EDITED_BY_CUSTOMER':
        return 'Заказ отредактирован клиентом';
      case 'JOB_UPDATED_BY_ADMIN':
        return 'Заказ отредактирован администратором';
      case 'JOB_STATUS_CHANGED_BY_ADMIN':
        return 'Статус изменен администратором';
      case 'JOB_PRICE_NEGOTIATED_BY_ADMIN':
      case 'JOB_BUDGET_UPDATED_BY_ADMIN':
        return 'Стоимость изменена администратором';
      case 'JOB_BUDGET_UPDATED_BY_WORKER':
        return 'Стоимость согласована мастером';
      case 'JOB_BROADCAST_SENT_BY_ADMIN':
        return 'Отправлена Push-рассылка мастерам';
      case 'JOB_SLA_BROADCAST_SENT':
        return 'Автоматическая рассылка заказа мастерам';

      // Worker Assignment & Execution
      case 'WORKER_ASSIGNED_BY_ADMIN':
      case 'JOB_ASSIGNED_BY_ADMIN':
        return 'Назначен исполнитель администратором';
      case 'WORKER_UNASSIGNED_BY_ADMIN':
      case 'WORKER_REVOKED_BY_ADMIN':
        return 'Исполнитель снят администратором';
      case 'JOB_ACCEPTED_BY_WORKER':
        return 'Заказ принят мастером в работу';
      case 'JOB_STARTED_BY_WORKER':
        return 'Мастер приступил к выполнению заказа';
      case 'JOB_REJECTED_BY_WORKER':
      case 'JOB_REFUSED_BY_WORKER':
      case 'JOB_DECLINED_BY_WORKER':
        return 'Мастер отказался от заказа';
      case 'JOB_COMPLETED_BY_WORKER':
        return 'Работа завершена мастером (загружен фотоотчет)';

      // Cancellation & Deletion
      case 'JOB_CANCELLED_BY_CUSTOMER':
      case 'JOB_CANCELED_BY_CUSTOMER':
        return 'Заказ отменен клиентом';
      case 'JOB_CANCELLED_BY_ADMIN':
      case 'JOB_CANCELED_BY_ADMIN':
        return 'Заказ отменен администратором';
      case 'JOB_CANCELLED':
      case 'JOB_CANCELED':
        return 'Заказ отменен';
      case 'JOB_DELETED_BY_ADMIN':
        return 'Заказ удален администратором';

      // Disputes
      case 'JOB_DISPUTED_BY_CUSTOMER':
        return 'Клиент открыл спор по заказу';
      case 'JOB_DISPUTED_BY_WORKER':
        return 'Мастер открыл спор по заказу';
      case 'JOB_DISPUTED_BY_ADMIN':
        return 'Заказ переведен в спор администратором';
      case 'JOB_DISPUTE_RESOLVED_BY_ADMIN':
      case 'ADMIN_DISPUTE_RESOLVED':
        return 'Спор по заказу урегулирован администратором';
      case 'CUSTOMER_OPENED_CASH_DISPUTE':
      case 'ADMIN_CASH_DISPUTE':
        return 'Клиент открыл спор по оплате наличными';
      case 'ADMIN_RESOLVED_CASH_DISPUTE':
      case 'CASH_DISPUTE_RESOLVED_BY_ADMIN':
      case 'CASH_DISPUTE_RESOLVED':
        return 'Спор по наличной оплате решен администратором';

      // Card, B2B & Refund Payments
      case 'PAYMENT_INITIATED':
      case 'JOB_PAYMENT_INITIATED':
      case 'SAFE_DEAL_INITIATED':
        return 'Инициирована онлайн-оплата картой';
      case 'JOB_PAID_BY_CUSTOMER':
      case 'PAYMENT_CONFIRMED':
      case 'PAYMENT_CAPTURED':
      case 'PAYMENT_SUCCEEDED':
        return 'Онлайн-оплата успешно подтверждена';
      case 'PAYMENT_AUTHORIZED':
        return 'Средства заморожены на карте клиента';
      case 'PAYMENT_FAILED':
        return 'Ошибка при оплате картой';
      case 'PAYMENT_CANCELED':
      case 'PAYMENT_CANCELLED':
        return 'Платеж отменен';
      case 'JOB_PAYMENT_REVERTED_BY_ADMIN':
        return 'Статус оплаты возвращен в ожидание администратором';
      case 'ADMIN_PAYMENT_REFUNDED':
        return 'Администратор оформил возврат средств клиенту';
      case 'PAYMENT_REFUNDED':
      case 'REFUND_COMPLETED':
        return 'Возврат средств клиенту выполнен';
      case 'REFUND_INITIATED':
        return 'Инициирован возврат средств клиенту';
      case 'B2B_INVOICE_CREATED':
        return 'Выставлен счет на оплату (B2B)';
      case 'B2B_INVOICE_PAID':
        return 'Счет на оплату (B2B) оплачен';

      // Cash Payments & Commission
      case 'CUSTOMER_SELECTED_CASH_PAYMENT':
      case 'JOB_CASH_PAYMENT_SELECTED':
        return 'Клиент выбрал оплату наличными';
      case 'WORKER_CONFIRMED_CASH_RECEIVED':
      case 'WORKER_CONFIRMED_CASH_PAYMENT':
      case 'WORKER_CASH_CONFIRMED':
        return 'Мастер подтвердил получение наличных';
      case 'CUSTOMER_CASH_CONFIRM_REQUIRED':
        return 'Запрошено подтверждение оплаты наличными у клиента';
      case 'CUSTOMER_CONFIRMED_CASH_PAYMENT':
      case 'CASH_CONFIRMED':
      case 'CASH_PAYMENT_CONFIRMED':
        return 'Клиент подтвердил передачу наличных';
      case 'CASH_COMMISSION_DEBITED':
        return 'Списана комиссия платформы за наличный заказ';
      case 'CASH_COMMISSION_REVERSED':
        return 'Комиссия за наличный заказ возвращена мастеру';

      // Worker Payouts
      case 'WORKER_PAYOUT_INITIATED':
        return 'Инициирована выплата мастеру';
      case 'WORKER_PAYOUT_COMPLETED':
      case 'PAYOUT_COMPLETED':
        return 'Выплата мастеру выполнена';
      case 'PAYOUT_RELEASED_BY_ADMIN':
        return 'Выплата мастеру разблокирована администратором';
      case 'WORKER_PAYOUT_FAILED':
        return 'Ошибка выплаты мастеру';

      // Reviews & Moderation
      case 'REVIEW_SUBMITTED':
      case 'REVIEW_CREATED':
        return 'Оставлен отзыв по заказу';
      case 'REVIEW_EDITED':
        return 'Отзыв отредактирован автором';
      case 'REVIEW_SOFT_DELETED':
      case 'REVIEW_DELETED':
        return 'Отзыв удален';
      case 'REVIEW_REPLIED_BY_WORKER':
        return 'Мастер ответил на отзыв';
      case 'REVIEW_REPLIED_BY_ADMIN':
        return 'Опубликован официальный ответ Klinciti';
      case 'REVIEW_APPEALED':
        return 'Подана жалоба на отзыв';
      case 'REVIEW_APPEAL_RESOLVED':
        return 'Жалоба на отзыв рассмотрена администратором';
      case 'REVIEW_MODERATED_BY_ADMIN':
        return 'Отзыв обновлен модератором';

      default:
        return 'Системное событие ($eventType)';
    }
  }

  String _translatePaymentStatus(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'PENDING':
        return 'Ожидает оплаты';
      case 'AUTHORIZED':
        return 'Заморожено (холд)';
      case 'PAID':
      case 'CAPTURED':
      case 'CONFIRMED':
      case 'SUCCEEDED':
        return 'Оплачен картой';
      case 'CASH_DUE':
        return 'Ожидает наличные';
      case 'CASH_CONFIRMED':
        return 'Оплачен наличными';
      case 'DISPUTED':
        return 'Спор по оплате';
      case 'REFUNDED':
        return 'Возвращен';
      case 'PARTIALLY_REFUNDED':
        return 'Частичный возврат';
      case 'FAILED':
        return 'Ошибка оплаты';
      case 'CANCELED':
      case 'CANCELLED':
        return 'Отменен';
      default:
        return raw;
    }
  }

  String _translatePaymentMethod(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'CASH':
        return 'Наличные';
      case 'CARD':
        return 'Банковская карта';
      case 'B2B_INVOICE':
        return 'Счет для юрлица (B2B)';
      default:
        return raw;
    }
  }

  String _translateResolution(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'CONFIRM_PAID':
        return 'Оплата наличными подтверждена';
      case 'REVERSE_COMMISSION':
        return 'Комиссия возвращена мастеру';
      case 'UPHOLD_HIDE':
        return 'Жалоба удовлетворена — отзыв скрыт';
      case 'UPHOLD_EXCLUDE_RATING':
        return 'Жалоба удовлетворена — исключен из рейтинга';
      case 'DISMISS_KEEP':
        return 'Жалоба отклонена — отзыв оставлен';
      default:
        return raw;
    }
  }

  String? _formatAmount(Map<String, dynamic> payload) {
    final rawRub =
        payload['newBudget'] ??
        payload['agreedBudget'] ??
        payload['refundAmount'] ??
        payload['amountRub'] ??
        payload['amount'];
    if (rawRub != null && rawRub.toString().trim().isNotEmpty) {
      final numVal = double.tryParse(rawRub.toString().trim());
      if (numVal != null) {
        return numVal == numVal.roundToDouble()
            ? '${numVal.toStringAsFixed(0)} ₽'
            : '${numVal.toStringAsFixed(2)} ₽';
      }
      return '${rawRub.toString().trim()} ₽';
    }

    final rawKopeks = payload['amountKopeks'] ?? payload['refundAmountKopeks'];
    if (rawKopeks != null) {
      final kopeks = int.tryParse(rawKopeks.toString().trim());
      if (kopeks != null && kopeks > 0) {
        final rub = kopeks / 100;
        return kopeks % 100 == 0
            ? '${rub.toStringAsFixed(0)} ₽'
            : '${rub.toStringAsFixed(2)} ₽';
      }
    }
    return null;
  }

  String? _nonEmptyString(dynamic value) {
    final s = value?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  List<Widget> _buildFallbackDetailLines({
    required String normalizedType,
    required Map<String, dynamic> payload,
    required bool isCreationEvent,
    required String? assignedName,
  }) {
    final oldStatus = _nonEmptyString(payload['oldStatus']);
    final newStatus = _nonEmptyString(payload['newStatus']);
    final paymentStatus = _nonEmptyString(
      payload['newPaymentStatus'] ?? payload['paymentStatus'],
    );
    final paymentMethod = _nonEmptyString(payload['paymentMethod']);
    final resolution = _nonEmptyString(payload['resolution']);
    final amountLabel = _formatAmount(payload);
    final sentCount = _nonEmptyString(payload['sentCount']);
    final photosCount = _nonEmptyString(payload['completionPhotosCount']);
    final reason = _nonEmptyString(
      payload['reason'] ??
          payload['disputeReason'] ??
          payload['cashDisputeReason'],
    );
    final note = _nonEmptyString(
      payload['note'] ?? payload['commentary'] ?? payload['comment'],
    );

    final isRefundEvent = normalizedType.contains('REFUND');
    final amountPrefix = isRefundEvent
        ? 'Сумма возврата'
        : (normalizedType == 'JOB_PRICE_NEGOTIATED_BY_ADMIN' ||
                  normalizedType == 'JOB_BUDGET_UPDATED_BY_ADMIN' ||
                  normalizedType == 'JOB_BUDGET_UPDATED_BY_WORKER'
              ? 'Согласованная цена'
              : 'Сумма');

    return <Widget>[
      if (isCreationEvent && job.customerName != null)
        _detailText('Заказчик: ${job.customerName}', color: Colors.blueGrey),
      if (oldStatus != null && newStatus != null)
        _detailText(
          'Статус: ${statusTranslator(oldStatus)} → ${statusTranslator(newStatus)}',
          fontWeight: FontWeight.w500,
        )
      else if (newStatus != null)
        _detailText(
          'Новый статус: ${statusTranslator(newStatus)}',
          fontWeight: FontWeight.w500,
        ),
      if (paymentStatus != null)
        _detailText(
          'Статус оплаты: ${_translatePaymentStatus(paymentStatus)}',
          fontWeight: FontWeight.w500,
        ),
      if (paymentMethod != null)
        _detailText(
          'Способ оплаты: ${_translatePaymentMethod(paymentMethod)}',
          color: Colors.blueGrey,
        ),
      if (amountLabel != null)
        _detailText(
          '$amountPrefix: $amountLabel',
          fontWeight: FontWeight.w600,
          color: isRefundEvent
              ? const Color(0xFFDC2626)
              : const Color(0xFF0F172A),
        ),
      if (resolution != null)
        _detailText(
          'Решение: ${_translateResolution(resolution)}',
          fontWeight: FontWeight.w600,
          color: const Color(0xFF0F172A),
        ),
      if (reason != null)
        _detailText('Причина: $reason', color: const Color(0xFFB45309)),
      if (note != null && note != reason)
        _detailText('Комментарий: $note', color: const Color(0xFF334155)),
      if (sentCount != null)
        _detailText(
          'Охвачено мастеров: $sentCount чел.',
          color: Colors.indigo,
          fontWeight: FontWeight.w600,
        ),
      if (photosCount != null)
        _detailText(
          'Прикреплено фото ПОСЛЕ: $photosCount шт.',
          color: const Color(0xFF16A34A),
          fontWeight: FontWeight.w600,
        ),
      if (assignedName != null)
        _detailText('Исполнитель: $assignedName', color: Colors.blueGrey),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(jobAuditLogsProvider(job.id));

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'История заказа',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: logsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Ошибка загрузки истории: ${ApiException.fromDioException(e).message}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                data: (logs) {
                  if (logs.isEmpty) {
                    return const Center(
                      child: Text(
                        'История пуста',
                        style: TextStyle(color: Colors.grey),
                      ),
                    );
                  }

                  return ListView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    itemCount: logs.length,
                    itemBuilder: (context, index) {
                      final log = logs[index];
                      final normalizedType = log.eventType.trim().toUpperCase();
                      final localDate = log.createdAt.isUtc
                          ? log.createdAt.toLocal()
                          : log.createdAt;
                      final timeStr = DateFormat('dd.MM.yyyy HH:mm')
                          .format(localDate);

                      final payload = log.payload;
                      final newStatus = _nonEmptyString(payload['newStatus']);
                      final workerAssignedId = _nonEmptyString(
                        payload['workerAssigned'] ?? payload['workerId'],
                      );

                      String? assignedName;
                      if (workerAssignedId != null) {
                        assignedName =
                            (workerAssignedId == job.workerId &&
                                job.workerName != null)
                            ? job.workerName
                            : 'ID: ${workerAssignedId.length >= 8 ? workerAssignedId.substring(0, 8) : workerAssignedId}...';
                      }

                      final isCreationEvent =
                          normalizedType == 'JOB_CREATED_BY_CUSTOMER' ||
                          normalizedType == 'JOB_CREATED';

                      // Prefer server-enriched title, tone & detail lines when present
                      final title = log.hasServerTitle
                          ? log.displayTitle!
                          : _formatEventName(normalizedType);
                      final dotColor = _colorFromTone(
                        log.displayTone,
                        normalizedType,
                        newStatus,
                      );

                      final List<Widget> detailLines;
                      if (log.displayDetails.isNotEmpty) {
                        final serverLabels = log.displayDetails
                            .map((d) => d.label.toLowerCase())
                            .toSet();
                        detailLines = <Widget>[
                          if (isCreationEvent &&
                              job.customerName != null &&
                              !serverLabels.contains('заказчик'))
                            _detailText(
                              'Заказчик: ${job.customerName}',
                              color: Colors.blueGrey,
                            ),
                          for (final line in log.displayDetails)
                            _detailText(
                              line.label.isNotEmpty
                                  ? '${line.label}: ${line.value}'
                                  : line.value,
                              color: _detailColorFromTone(line.tone),
                              fontWeight: line.tone != 'neutral'
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          if (assignedName != null &&
                              !serverLabels.contains('исполнитель'))
                            _detailText(
                              'Исполнитель: $assignedName',
                              color: Colors.blueGrey,
                            ),
                        ];
                      } else {
                        detailLines = _buildFallbackDetailLines(
                          normalizedType: normalizedType,
                          payload: payload,
                          isCreationEvent: isCreationEvent,
                          assignedName: assignedName,
                        );
                      }

                      final isLast = index == logs.length - 1;

                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    LucideIcons.circle_dot,
                                    color: dotColor,
                                    size: 16,
                                  ),
                                ),
                                if (!isLast)
                                  Expanded(
                                    child: Container(
                                      width: 2,
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      color: dotColor.withValues(alpha: 0.22),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  bottom: isLast ? 8.0 : 18.0,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      timeStr,
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 12,
                                      ),
                                    ),
                                    if (detailLines.isNotEmpty)
                                      Container(
                                        width: double.infinity,
                                        margin: const EdgeInsets.only(top: 8),
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            for (
                                              int i = 0;
                                              i < detailLines.length;
                                              i++
                                            ) ...[
                                              if (i > 0)
                                                const SizedBox(height: 4),
                                              detailLines[i],
                                            ],
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _detailText(
    String text, {
    Color color = const Color(0xFF0F172A),
    FontWeight fontWeight = FontWeight.normal,
  }) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        color: color,
        fontWeight: fontWeight,
        height: 1.35,
      ),
    );
  }
}
