import 'package:flutter/material.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_exceptions.dart';
import '../../core/router/route_names.dart';
import '../../core/utils/phone_formatter.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/cleaning_packages/providers/admin_cleaning_provider.dart';
import '../../features/reviews/providers/admin_reviews_provider.dart';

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

  bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  void _closeDrawer(BuildContext context) {
    Scaffold.maybeOf(context)?.closeDrawer();
  }

  void _closeAndPush(BuildContext context, String location) {
    FocusManager.instance.primaryFocus?.unfocus();
    final router = GoRouter.of(context);
    _closeDrawer(context);
    router.push(location);
  }

  Future<void> _confirmAndLogout(BuildContext context, WidgetRef ref) async {
    final authController = ref.read(authControllerProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        var isLoggingOut = false;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return PopScope(
              canPop: !isLoggingOut,
              child: AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                title: const Text(
                  'Выйти из аккаунта?',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                content: const Text(
                  'Вы перестанете получать системные push-уведомления на это устройство до повторного входа.',
                ),
                actions: [
                  TextButton(
                    onPressed: isLoggingOut
                        ? null
                        : () => Navigator.of(ctx).pop(),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isLoggingOut
                        ? null
                        : () async {
                            setDialogState(() => isLoggingOut = true);
                            try {
                              await authController.logout();
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                setDialogState(() => isLoggingOut = false);
                              }
                              final msg = e is ApiException
                                  ? e.message
                                  : 'Не удалось завершить сессию. Попробуйте снова.';
                              messenger
                                ?..clearSnackBars()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(msg),
                                    backgroundColor: const Color(0xFFDC2626),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                            }
                          },
                    child: isLoggingOut
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Выйти'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAuthenticated = ref.watch(isAuthenticatedProvider);
    final user = ref.watch(currentUserProvider);
    final role = ref.watch(currentAdminRoleProvider).trim().toUpperCase();
    final isAdmin = ref.watch(isSuperAdminProvider);
    final canManagePackages = ref.watch(adminCanManagePackagesProvider);
    final isSupport = role == 'SUPPORT';
    final canAccessOps = isAuthenticated && (isAdmin || isSupport);

    final int reviewActionCount = canAccessOps
        ? ref.watch(
            adminReviewStatsProvider.select(
              (a) => a.valueOrNull?.actionRequiredCount ?? 0,
            ),
          )
        : 0;

    final int? activePackagesCount = (isAuthenticated && canManagePackages)
        ? ref.watch(
            adminCleaningPackagesProvider.select(
              (a) => a.valueOrNull?.where((p) => p.isActive).length,
            ),
          )
        : null;

    final int rosterSlaAttentionCount = canAccessOps
        ? ref.watch(
            adminCleaningRostersProvider.select(
              (a) =>
                  a.valueOrNull
                      ?.where((v) => v.isSlaUrgent || v.isDisputed)
                      .length ??
                  0,
            ),
          )
        : 0;

    final int disputedRostersCount = canAccessOps
        ? ref.watch(
            adminCleaningRostersProvider.select(
              (a) => a.valueOrNull?.where((v) => v.isDisputed).length ?? 0,
            ),
          )
        : 0;

    final String avatarUrl = (user?['image'] ?? user?['photo'] ?? '')
        .toString()
        .trim();
    final bool hasAvatar = _isValidHttpUrl(avatarUrl);

    final String name = _extractDisplayName(user, role);
    final String? mobile = user?['mobile']?.toString().trim();
    final String? email = user?['email']?.toString().trim();

    final double topInset = MediaQuery.paddingOf(context).top;
    final double drawerWidth = (MediaQuery.sizeOf(context).width * 0.86).clamp(
      272.0,
      360.0,
    );

    const drawerRadius = BorderRadius.horizontal(right: Radius.circular(22));

    final List<Widget> cleaningPackageItems = [
      if (canManagePackages)
        _MenuItem(
          icon: LucideIcons.calendar_days,
          iconColor: const Color(0xFF059669),
          title: 'Пакеты уборки (Тарифы)',
          subtitle: 'Недельные и месячные планы, скидки и чек-листы',
          badgeText: activePackagesCount != null
              ? '$activePackagesCount актив.'
              : null,
          badgeColor: const Color(0xFFDCFCE7),
          badgeTextColor: const Color(0xFF15803D),
          onTap: () => _closeAndPush(
            context,
            AppRoutes.cleaningPackagesTabPath(openRosters: false),
          ),
        ),
      if (canManagePackages || isSupport)
        _MenuItem(
          icon: LucideIcons.clipboard_list,
          iconColor: rosterSlaAttentionCount > 0
              ? const Color(0xFFDC2626)
              : const Color(0xFF0284C7),
          title: 'Графики уборок и SLA',
          subtitle: disputedRostersCount > 0
              ? 'Открытых споров: $disputedRostersCount • Назначение мастеров'
              : 'Назначение мастеров, замены и эскроу-выплаты',
          badgeCount: rosterSlaAttentionCount,
          onTap: () => _closeAndPush(
            context,
            AppRoutes.cleaningPackagesTabPath(openRosters: true),
          ),
        ),
    ];

    final List<Widget> financeItems = [
      if (isAdmin || isSupport)
        _MenuItem(
          icon: LucideIcons.banknote,
          iconColor: const Color(0xFFEA580C),
          title: 'Наличные и комиссии',
          subtitle: 'Долги исполнителей, прием оплат и споры',
          onTap: () => _closeAndPush(context, AppRoutes.cashMonitor),
        ),
      if (isAdmin) ...[
        _MenuItem(
          icon: LucideIcons.sliders_horizontal,
          iconColor: const Color(0xFF2563EB),
          title: 'Комиссии и блокировки',
          subtitle: 'Ставки %, лимиты долга и сроки просрочки',
          onTap: () => _closeAndPush(context, AppRoutes.cashSettings),
        ),
        _MenuItem(
          icon: LucideIcons.receipt_text,
          iconColor: const Color(0xFF0F766E),
          title: 'Платежи и транзакции',
          subtitle: 'Реестр T-Bank, возвраты и статусы',
          onTap: () => _closeAndPush(context, '${AppRoutes.finance}?tab=0'),
        ),
        _MenuItem(
          icon: LucideIcons.landmark,
          iconColor: const Color(0xFFD97706),
          title: 'Управление финансами',
          subtitle: 'График выплат, комиссия и Kill Switch',
          onTap: () => _closeAndPush(context, '${AppRoutes.finance}?tab=1'),
        ),
      ],
    ];

    final List<Widget> managementItems = [
      if (isAdmin || isSupport)
        _MenuItem(
          icon: LucideIcons.star,
          iconColor: const Color(0xFFD97706),
          title: 'Модерация отзывов',
          subtitle: 'Оценки, жалобы, ответы и правила',
          badgeCount: reviewActionCount,
          onTap: () => _closeAndPush(context, AppRoutes.adminReviews),
        ),
      _MenuItem(
        icon: LucideIcons.user_pen,
        iconColor: const Color(0xFF334155),
        title: 'Редактировать профиль',
        subtitle: 'Личные настройки и данные',
        onTap: () => _closeAndPush(context, AppRoutes.profileEdit),
      ),
      if (isAdmin) ...[
        _MenuItem(
          icon: LucideIcons.layout_list,
          iconColor: const Color(0xFF4F46E5),
          title: 'Категории',
          subtitle: 'Управление услугами',
          onTap: () => _closeAndPush(context, AppRoutes.categories),
        ),
        _MenuItem(
          icon: LucideIcons.users,
          iconColor: const Color(0xFF0284C7),
          title: 'Сотрудники',
          subtitle: 'Управление админами и поддержкой',
          onTap: () => _closeAndPush(context, AppRoutes.staffList),
        ),
      ],
    ];

    return Drawer(
      width: drawerWidth,
      backgroundColor: const Color(0xFFF8FAFC),
      shape: const RoundedRectangleBorder(borderRadius: drawerRadius),
      child: ClipRRect(
        borderRadius: drawerRadius,
        child: Column(
          children: [
            // ============================================================
            // FULL-BLEED COMPACT TOP BAR + PROFILE HEADER (NO UPPER GAP)
            // ============================================================
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                18,
                topInset + 8,
                12,
                isAuthenticated ? 18 : 10,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Material(
                        color: Colors.white.withValues(alpha: 0.1),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _closeDrawer(context),
                          child: const Padding(
                            padding: EdgeInsets.all(7),
                            child: Icon(
                              LucideIcons.x,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isAuthenticated) ...[
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                              width: 1.5,
                            ),
                          ),
                          child: ClipOval(
                            child: Container(
                              color: Colors.white.withValues(alpha: 0.1),
                              child: hasAvatar
                                  ? Image.network(
                                      avatarUrl,
                                      width: 54,
                                      height: 54,
                                      cacheWidth: 162,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        LucideIcons.user,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                                    )
                                  : const Icon(
                                      LucideIcons.user,
                                      color: Colors.white,
                                      size: 26,
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16.5,
                                  letterSpacing: -0.2,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isAdmin
                                      ? const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.18)
                                      : const Color(0xFF34D399)
                                            .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color:
                                        (isAdmin
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF34D399))
                                            .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  _roleLabel(role, isAdmin),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isAdmin
                                        ? const Color(0xFFBAE6FD)
                                        : const Color(0xFFA7F3D0),
                                  ),
                                ),
                              ),
                              if (mobile != null && mobile.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  PhoneFormatter.format(mobile),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFCBD5E1),
                                    fontSize: 12.5,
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
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            // ============================================================
            // SCROLLABLE GROUPED NAVIGATION CARDS
            // ============================================================
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                children: [
                  if (isAuthenticated) ...[
                    if (cleaningPackageItems.isNotEmpty) ...[
                      const _SectionHeader(title: 'Пакеты и графики'),
                      _MenuCardGroup(children: cleaningPackageItems),
                      const SizedBox(height: 18),
                    ],
                    if (financeItems.isNotEmpty) ...[
                      const _SectionHeader(title: 'Финансы и платежи'),
                      _MenuCardGroup(children: financeItems),
                      const SizedBox(height: 18),
                    ],
                    const _SectionHeader(title: 'Управление'),
                    _MenuCardGroup(children: managementItems),
                  ],
                ],
              ),
            ),

            // ============================================================
            // PINNED LOGOUT FOOTER
            // ============================================================
            if (isAuthenticated)
              Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                    child: Material(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _confirmAndLogout(context, ref),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.log_out,
                                size: 19,
                                color: Color(0xFFDC2626),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Выйти из аккаунта',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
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
      padding: const EdgeInsets.only(left: 6, bottom: 8),
      child: Text(
        title.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
          color: Color(0xFF64748B),
        ),
      ),
    );
  }
}

class _MenuCardGroup extends StatelessWidget {
  final List<Widget> children;

  const _MenuCardGroup({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          children: [
            for (int i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                const Divider(
                  height: 1,
                  indent: 62,
                  endIndent: 14,
                  color: Color(0xFFF1F5F9),
                ),
            ],
          ],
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
  final int badgeCount;
  final String? badgeText;
  final Color? badgeColor;
  final Color? badgeTextColor;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconColor = const Color(0xFF0F172A),
    this.badgeCount = 0,
    this.badgeText,
    this.badgeColor,
    this.badgeTextColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final String? resolvedBadge = badgeCount > 0
        ? (badgeCount > 99 ? '99+' : '$badgeCount')
        : (badgeText != null && badgeText!.trim().isNotEmpty
              ? badgeText!.trim()
              : null);

    final Color resolvedBadgeBg = badgeCount > 0
        ? const Color(0xFFDC2626)
        : (badgeColor ?? const Color(0xFFF1F5F9));

    final Color resolvedBadgeFg = badgeCount > 0
        ? Colors.white
        : (badgeTextColor ?? const Color(0xFF334155));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              if (resolvedBadge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: resolvedBadgeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    resolvedBadge,
                    style: TextStyle(
                      color: resolvedBadgeFg,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              const Icon(
                LucideIcons.chevron_right,
                size: 17,
                color: Color(0xFFCBD5E1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
