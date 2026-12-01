import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/router/route_names.dart';
import '../../../shared/widgets/global_error_widget.dart';
import '../providers/workers_provider.dart';

class WorkersDashboardScreen extends ConsumerWidget {
  const WorkersDashboardScreen({super.key});

  Future<void> _safeRefresh(WidgetRef ref) async {
    ref.invalidate(workerStatsProvider);
    try {
      await ref.read(workerStatsProvider.future);
    } catch (_) {
      // Error state is rendered by statsAsync.when
    }
  }

  Future<void> _navigateToFilteredList(
    BuildContext context,
    WidgetRef ref,
    String route,
  ) async {
    await context.push(route);
    if (context.mounted) {
      ref.invalidate(workerStatsProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(workerStatsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Управление мастерами',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(
              LucideIcons.refresh_cw,
              size: 18,
              color: Color(0xFF0F172A),
            ),
            tooltip: 'Обновить статистику',
            onPressed: () => _safeRefresh(ref),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: const Color(0xFF0F172A),
        onRefresh: () => _safeRefresh(ref),
        child: statsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: Color(0xFF0F172A)),
          ),
          error: (err, _) => LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: GlobalErrorWidget(
                  message: ApiException.fromDioException(err).message,
                  onRetry: () => _safeRefresh(ref),
                ),
              ),
            ),
          ),
          data: (stats) {
            return GridView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                mainAxisExtent: 162,
              ),
              children: [
                _buildGridCard(
                  title: 'Ждут модерации',
                  count: stats['PENDING_MODERATION'] ?? 0,
                  icon: LucideIcons.user_search,
                  color: Colors.orange,
                  onTap: () => _navigateToFilteredList(
                    context,
                    ref,
                    '${AppRoutes.workersList}?modStatus=PENDING',
                  ),
                ),
                _buildGridCard(
                  title: 'Активные',
                  count: stats['ACTIVE'] ?? 0,
                  icon: LucideIcons.user_check,
                  color: Colors.green,
                  onTap: () => _navigateToFilteredList(
                    context,
                    ref,
                    '${AppRoutes.workersList}?authStatus=ACTIVE&modStatus=APPROVED',
                  ),
                ),
                _buildGridCard(
                  title: 'Заблокированы',
                  count: stats['BLOCKED'] ?? 0,
                  icon: LucideIcons.user_x,
                  color: Colors.red,
                  onTap: () => _navigateToFilteredList(
                    context,
                    ref,
                    '${AppRoutes.workersList}?authStatus=BLOCKED',
                  ),
                ),
                _buildGridCard(
                  title: 'Отклонены',
                  count: stats['REJECTED'] ?? 0,
                  icon: LucideIcons.ban,
                  color: Colors.grey.shade700,
                  onTap: () => _navigateToFilteredList(
                    context,
                    ref,
                    '${AppRoutes.workersList}?modStatus=REJECTED',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildGridCard({
    required String title,
    required int count,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color),
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  count.toString(),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
