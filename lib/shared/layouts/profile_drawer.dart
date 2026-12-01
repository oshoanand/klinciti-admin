import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/router/route_names.dart';
import '../../core/utils/phone_formatter.dart';
import '../../features/auth/providers/auth_provider.dart';

class ProfileDrawer extends ConsumerWidget {
  const ProfileDrawer({super.key});

  String _extractDisplayName(Map<String, dynamic>? user, String role) {
    if (user == null) {
      return role == 'SUPPORT' ? 'Поддержка' : 'Администратор';
    }

    final fullName = (user['name'] ?? '').toString().trim();
    if (fullName.isNotEmpty) return fullName;

    final first = (user['first_name'] ?? user['firstName'] ?? '')
        .toString()
        .trim();
    final last = (user['last_name'] ?? user['lastName'] ?? '')
        .toString()
        .trim();
    final combined = [first, last].where((s) => s.isNotEmpty).join(' ');
    if (combined.isNotEmpty) return combined;

    return role == 'SUPPORT' ? 'Поддержка' : 'Администратор';
  }

  String _roleLabel(String role, bool isAdmin) {
    if (role == 'SUPER_ADMIN') return 'Суперадмин';
    if (isAdmin) return 'Администратор';
    if (role == 'SUPPORT') return 'Поддержка';
    return 'Сотрудник';
  }

  void _closeAndPush(BuildContext context, String location) {
    FocusManager.instance.primaryFocus?.unfocus();
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(location);
  }

  Future<void> _confirmAndLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text(
          'Вы перестанете получать системные push-уведомления на это устройство до повторного входа.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // Capture controller and root context before popping the drawer
    final authController = ref.read(authControllerProvider);
    final navContext =
        rootNavigatorKey.currentContext ??
        Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();

    if (navContext.mounted) {
      await authController.logout(navContext);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final user = ref.watch(currentUserProvider);
    final role = ref.watch(currentAdminRoleProvider);
    final isAdmin = ref.watch(isSuperAdminProvider);
    final isSupport = role == 'SUPPORT';

    final String avatarUrl = (user?['image'] ?? user?['photo'] ?? '')
        .toString()
        .trim();
    final bool hasAvatar = avatarUrl.isNotEmpty;

    final String name = _extractDisplayName(user, role);
    final String? mobile = user?['mobile']?.toString().trim();
    final String? email = user?['email']?.toString().trim();

    final double drawerWidth = (MediaQuery.sizeOf(context).width * 0.85).clamp(
      260.0,
      360.0,
    );

    return Drawer(
      width: drawerWidth,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(16)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Compact top bar with close button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text(
                        'Меню',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, color: Color(0xFF64748B)),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  if (isAuthenticated) ...[
                    // ==========================================
                    // LOGGED IN HEADER (READ-ONLY AVATAR)
                    // ==========================================
                    Container(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 20, top: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A)
                                  .withValues(alpha: 0.08),
                              shape: BoxShape.circle,
                            ),
                            child: ClipOval(
                              child: hasAvatar
                                  ? Image.network(
                                      avatarUrl,
                                      width: 68,
                                      height: 68,
                                      cacheWidth: 160,
                                      cacheHeight: 160,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        LucideIcons.user,
                                        color: Color(0xFF0F172A),
                                        size: 28,
                                      ),
                                    )
                                  : const Icon(
                                      LucideIcons.user,
                                      color: Color(0xFF0F172A),
                                      size: 28,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (isAdmin
                                                ? const Color(0xFF0F172A)
                                                : const Color(0xFF2563EB))
                                            .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _roleLabel(role, isAdmin),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isAdmin
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFF2563EB),
                                    ),
                                  ),
                                ),
                                if (mobile != null && mobile.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    PhoneFormatter.format(mobile),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                                if (email != null && email.isNotEmpty)
                                  Text(
                                    email,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.grey,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ==========================================
                    // FINANCE, CASH & PAYMENTS SECTION
                    // ==========================================
                    if (isAdmin || isSupport) ...[
                      const _SectionHeader(title: 'Финансы и платежи'),
                      _MenuItem(
                        icon: LucideIcons.banknote,
                        iconColor: const Color(0xFFE0780F),
                        title: 'Наличные и комиссии',
                        subtitle: 'Долги исполнителей, прием оплат и споры',
                        onTap: () =>
                            _closeAndPush(context, AppRoutes.cashMonitor),
                      ),
                      if (isAdmin) ...[
                        _MenuItem(
                          icon: LucideIcons.sliders_horizontal,
                          iconColor: const Color(0xFF2563EB),
                          title: 'Настройки комиссий и блокировок',
                          subtitle: 'Ставки %, лимиты долга и дни просрочки',
                          onTap: () =>
                              _closeAndPush(context, AppRoutes.cashSettings),
                        ),
                        _MenuItem(
                          icon: LucideIcons.receipt_text,
                          iconColor: const Color(0xFF0F766E),
                          title: 'История платежей и транзакций',
                          subtitle: 'Реестр T-Bank, возвраты и статусы',
                          onTap: () => _closeAndPush(
                            context,
                            '${AppRoutes.finance}?tab=0',
                          ),
                        ),
                        _MenuItem(
                          icon: LucideIcons.landmark,
                          iconColor: const Color(0xFFD97706),
                          title: 'Управление финансами',
                          subtitle: 'График выплат, комиссия и Kill Switch',
                          onTap: () => _closeAndPush(
                            context,
                            '${AppRoutes.finance}?tab=1',
                          ),
                        ),
                      ],
                      const Divider(height: 28, color: Color(0xFFF1F5F9)),
                    ],

                    // ==========================================
                    // GENERAL MANAGEMENT SECTION
                    // ==========================================
                    const _SectionHeader(title: 'Управление'),
                    _MenuItem(
                      icon: LucideIcons.user_pen,
                      title: 'Редактировать профиль',
                      subtitle: 'Настройки и данные',
                      onTap: () =>
                          _closeAndPush(context, AppRoutes.profileEdit),
                    ),
                    if (isAdmin)
                      _MenuItem(
                        icon: LucideIcons.users,
                        title: 'Сотрудники',
                        subtitle: 'Управление админами и поддержкой',
                        onTap: () =>
                            _closeAndPush(context, AppRoutes.staffList),
                      ),
                    _MenuItem(
                      icon: LucideIcons.layout_list,
                      title: 'Категории',
                      subtitle: 'Управление услугами',
                      onTap: () => _closeAndPush(context, AppRoutes.categories),
                    ),

                    const Divider(height: 32, color: Color(0xFFF1F5F9)),
                    _MenuItem(
                      icon: LucideIcons.log_out,
                      title: 'Выйти',
                      subtitle: 'Завершить сеанс',
                      iconColor: Colors.red,
                      isDestructive: true,
                      onTap: () => _confirmAndLogout(context, ref),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 6),
      child: Text(
        title.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: Color(0xFF94A3B8),
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color iconColor;
  final bool isDestructive;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor = const Color(0xFF0F172A),
    this.isDestructive = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color effectiveColor = isDestructive ? Colors.red : iconColor;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: effectiveColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: effectiveColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                      color: isDestructive
                          ? Colors.red
                          : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                  ),
                ],
              ),
            ),
            if (!isDestructive) ...[
              const SizedBox(width: 4),
              const Icon(
                LucideIcons.chevron_right,
                size: 18,
                color: Color(0xFFCBD5E1),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
