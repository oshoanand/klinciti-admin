import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/chat_sessions_provider.dart';
import 'profile_drawer.dart';

class MainScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const MainScaffold({super.key, required this.navigationShell});

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isDrawerOpen = false;

  void _unfocusActiveInput() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _setDrawerStateSafely(bool isOpened) {
    if (!mounted || _isDrawerOpen == isOpened) return;

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isDrawerOpen != isOpened) {
          setState(() => _isDrawerOpen = isOpened);
        }
      });
    } else {
      setState(() => _isDrawerOpen = isOpened);
    }
  }

  void _onTabClick(int index) {
    _unfocusActiveInput();

    // Tab 4 opens ProfileDrawer instead of navigating to a shell branch
    if (index == 4) {
      _scaffoldKey.currentState?.openDrawer();
      return;
    }

    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }

    final branchCount = widget.navigationShell.route.branches.length;
    if (index < 0 || index >= branchCount) return;

    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.navigationShell.currentIndex;
    final isAuth = ref.watch(isAuthenticatedProvider);
    final totalUnreadChats = isAuth
        ? ref.watch(totalUnreadChatCountProvider)
        : 0;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return PopScope(
      canPop: currentIndex == 0 && !_isDrawerOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _unfocusActiveInput();

        if (_isDrawerOpen ||
            (_scaffoldKey.currentState?.isDrawerOpen ?? false)) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (currentIndex != 0) {
          widget.navigationShell.goBranch(0);
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: const ProfileDrawer(),
        onDrawerChanged: _setDrawerStateSafely,
        body: widget.navigationShell,
        extendBody: true,
        bottomNavigationBar: isKeyboardOpen
            ? null
            : Container(
                margin: EdgeInsets.only(
                  bottom: bottomInset + 8,
                  left: 16,
                  right: 16,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 20,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _NavItem(
                          icon: LucideIcons.house,
                          label: 'Заказы',
                          isSelected: currentIndex == 0 && !_isDrawerOpen,
                          onTap: () => _onTabClick(0),
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: LucideIcons.users,
                          label: 'Клиенты',
                          isSelected: currentIndex == 1 && !_isDrawerOpen,
                          onTap: () => _onTabClick(1),
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: LucideIcons.chef_hat,
                          label: 'Работники',
                          isSelected: currentIndex == 2 && !_isDrawerOpen,
                          onTap: () => _onTabClick(2),
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: LucideIcons.message_circle_more,
                          label: 'Чат',
                          isSelected: currentIndex == 3 && !_isDrawerOpen,
                          badge: totalUnreadChats,
                          onTap: () => _onTabClick(3),
                        ),
                      ),
                      Expanded(
                        child: _NavItem(
                          icon: LucideIcons.user,
                          label: 'Профиль',
                          isSelected: _isDrawerOpen,
                          onTap: () => _onTabClick(4),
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

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final int badge;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? const Color(0xFFFF5543) : Colors.grey.shade500;
    final semanticLabel = badge > 0 ? '$label, непрочитанных: $badge' : label;

    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticLabel,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(icon, color: color, size: 24),
                    if (badge > 0)
                      Positioned(
                        right: -8,
                        top: -6,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 16,
                            minHeight: 16,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            badge > 99 ? '99+' : badge.toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    fontSize: 10,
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
