import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/user_device_info.dart';
import '../../providers/user_device_provider.dart';

Future<void> showUserDevicesBottomSheet(
  BuildContext context, {
  required String userId,
  required String userName,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => UserDevicesBottomSheet(userId: userId, userName: userName),
  );
}

class UserDevicesBottomSheet extends ConsumerWidget {
  final String userId;
  final String userName;

  const UserDevicesBottomSheet({
    super.key,
    required this.userId,
    required this.userName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reportAsync = ref.watch(userDeviceReportProvider(userId));

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Icon(Icons.devices_rounded, color: Color(0xFF0F172A)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Устройства и входы',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Обновить',
                      icon: const Icon(Icons.refresh_rounded),
                      onPressed: () =>
                          ref.invalidate(userDeviceReportProvider(userId)),
                    ),
                    IconButton(
                      tooltip: 'Закрыть',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: reportAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (err, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 40,
                            color: Color(0xFFDC2626),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Не удалось загрузить данные об устройствах',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => ref.invalidate(
                              userDeviceReportProvider(userId),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Повторить'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (report) => _ReportContent(
                    report: report,
                    scrollController: scrollController,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReportContent extends StatelessWidget {
  final UserDeviceReport report;
  final ScrollController scrollController;

  const _ReportContent({required this.report, required this.scrollController});

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        // 1. Summary KPIs
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Устройств',
                value: '${report.uniqueDevicesCount}',
                icon: Icons.smartphone_rounded,
                accent: report.uniqueDevicesCount > 3
                    ? const Color(0xFFD97706)
                    : const Color(0xFF2563EB),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'IP-адресов',
                value: '${report.uniqueIpsCount}',
                icon: Icons.public_rounded,
                accent: const Color(0xFF475569),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _StatTile(
                label: 'Push-токены',
                value: '${report.activePushDevicesCount}',
                icon: Icons.notifications_active_outlined,
                accent: const Color(0xFF059669),
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // 2. Unique Devices List
        const _SectionHeader(title: 'Зафиксированные устройства'),
        const SizedBox(height: 8),
        if (report.devices.isEmpty)
          const _EmptyCard(
            text: 'Данные об устройствах еще не поступали (пользователь не входил и не создавал заявки после обновления).',
          )
        else
          ...report.devices.map(
            (device) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DeviceCard(
                device: device,
                isLatest: report.latestDevice?.key == device.key,
                isRegistration: report.registrationDevice?.key == device.key,
              ),
            ),
          ),

        // 3. Active Push Endpoints (FCM metadata)
        if (report.pushEndpoints.isNotEmpty) ...[
          const SizedBox(height: 10),
          const _SectionHeader(title: 'Активные Push-устройства (FCM)'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: report.pushEndpoints.map((ep) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _platformIcon(ep.deviceType.toLowerCase()),
                      size: 15,
                      color: const Color(0xFF334155),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${ep.deviceType} · ${_appContextRu(ep.appContext)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (ep.updatedAt != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        _formatDateTime(ep.updatedAt!),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
        ],

        // 4. Enrich-on-Read Timeline
        const SizedBox(height: 18),
        const _SectionHeader(title: 'История входов и действий'),
        const SizedBox(height: 8),
        if (report.recentEvents.isEmpty)
          const _EmptyCard(text: 'События аудита отсутствуют.')
        else
          ...report.recentEvents.map(
            (ev) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _EventTile(event: ev),
            ),
          ),
      ],
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final UserDeviceEntry device;
  final bool isLatest;
  final bool isRegistration;

  const _DeviceCard({
    required this.device,
    required this.isLatest,
    required this.isRegistration,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isLatest ? const Color(0xFF93C5FD) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: const Color(0xFFEFF6FF),
                child: Icon(
                  _platformIcon(device.platform),
                  size: 19,
                  color: const Color(0xFF1D4ED8),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.model ?? device.label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if (device.osVersion != null)
                      Text(
                        device.osVersion!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                  ],
                ),
              ),
              if (device.appVersion != null)
                _Badge(
                  text: 'v${device.appVersion}',
                  bg: const Color(0xFFF1F5F9),
                  fg: const Color(0xFF334155),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (isLatest)
                const _Badge(
                  text: 'Последнее',
                  bg: Color(0xFFDBEAFE),
                  fg: Color(0xFF1D4ED8),
                ),
              if (isRegistration)
                const _Badge(
                  text: 'Регистрация',
                  bg: Color(0xFFDCFCE7),
                  fg: Color(0xFF15803D),
                ),
              if (device.appContext != null)
                _Badge(
                  text: _appContextRu(device.appContext!),
                  bg: const Color(0xFFF3E8FF),
                  fg: const Color(0xFF6B21A8),
                ),
              _Badge(
                text: 'Событий: ${device.eventsCount}',
                bg: const Color(0xFFF1F5F9),
                fg: const Color(0xFF475569),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (device.lastIp != null)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: device.lastIp!));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('IP ${device.lastIp} скопирован'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.lan_outlined,
                          size: 14,
                          color: Color(0xFF64748B),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          device.lastIp!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF334155),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.copy_rounded,
                          size: 12,
                          color: Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                ),
              const Spacer(),
              if (device.lastSeenAt != null)
                Text(
                  _formatDateTime(device.lastSeenAt!),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF64748B),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  final UserAuditEvent event;

  const _EventTile({required this.event});

  @override
  Widget build(BuildContext context) {
    final toneColor = _toneColor(event.displayTone);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: toneColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  event.displayTitle,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              if (event.createdAt != null)
                Text(
                  _formatDateTime(event.createdAt!),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF64748B),
                  ),
                ),
            ],
          ),
          if (event.displayDetails.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...event.displayDetails.map(
              (line) => Padding(
                padding: const EdgeInsets.only(top: 2, left: 16),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${line.label}: ',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      TextSpan(
                        text: line.value,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: accent),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Color(0xFF334155),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;

  const _Badge({required this.text, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final String text;
  const _EmptyCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
      ),
    );
  }
}

IconData _platformIcon(String platform) {
  switch (platform) {
    case 'android':
      return Icons.android_rounded;
    case 'ios':
      return Icons.phone_iphone_rounded;
    case 'web':
      return Icons.language_rounded;
    default:
      return Icons.devices_other_rounded;
  }
}

String _appContextRu(String ctx) {
  switch (ctx) {
    case 'CUSTOMER':
      return 'Клиент';
    case 'WORKER':
      return 'Исполнитель';
    case 'ADMINISTRATOR':
      return 'Админ';
    default:
      return ctx;
  }
}

Color _toneColor(String tone) {
  switch (tone) {
    case 'success':
      return const Color(0xFF16A34A);
    case 'danger':
      return const Color(0xFFDC2626);
    case 'warning':
      return const Color(0xFFD97706);
    case 'info':
      return const Color(0xFF2563EB);
    case 'accent':
      return const Color(0xFF7C3AED);
    default:
      return const Color(0xFF64748B);
  }
}

String _formatDateTime(DateTime dt) {
  final local = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year} ${two(local.hour)}:${two(local.minute)}';
}
