import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:image_picker/image_picker.dart';

class AdminPackagePhotosPicker extends StatelessWidget {
  static const int maxPhotos = 5;

  final List<String> photoUrls;
  final int uploadingCount;
  final bool enabled;
  final Future<void> Function(List<XFile> files) onFilesPicked;
  final ValueChanged<int> onRemoveAt;
  final ValueChanged<int> onMakeCover;

  const AdminPackagePhotosPicker({
    super.key,
    required this.photoUrls,
    required this.uploadingCount,
    required this.enabled,
    required this.onFilesPicked,
    required this.onRemoveAt,
    required this.onMakeCover,
  });

  int get _remainingSlots =>
      (maxPhotos - photoUrls.length - uploadingCount).clamp(0, maxPhotos);

  void _showPickerError(BuildContext context, String message) {
    if (!context.mounted) return;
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

  Future<void> _pickFromGallery(BuildContext context) async {
    final slots = _remainingSlots;
    if (!enabled || slots <= 0) return;

    final picker = ImagePicker();
    try {
      // image_picker enforces `limit >= 2` on pickMultiImage; use single pick when 1 slot remains.
      if (slots == 1) {
        final single = await picker.pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        );
        if (single == null) return;
        await onFilesPicked([single]);
        return;
      }

      final picked = await picker.pickMultiImage(
        limit: slots,
        requestFullMetadata: false,
      );
      if (picked.isEmpty) return;
      await onFilesPicked(picked.take(slots).toList());
    } on PlatformException catch (e) {
      if (!context.mounted) return;
      final isDenied = (e.code).toLowerCase().contains('denied');
      _showPickerError(
        context,
        isDenied
            ? 'Нет доступа к галерее. Разрешите доступ в настройках устройства.'
            : 'Не удалось открыть галерею (${e.message ?? e.code})',
      );
    } catch (_) {
      if (!context.mounted) return;
      _showPickerError(context, 'Не удалось выбрать фотографии');
    }
  }

  Future<void> _pickFromCamera(BuildContext context) async {
    if (!enabled || _remainingSlots <= 0) return;

    final picker = ImagePicker();
    try {
      final photo = await picker.pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );
      if (photo == null) return;
      await onFilesPicked([photo]);
    } on PlatformException catch (e) {
      if (!context.mounted) return;
      final isDenied = (e.code).toLowerCase().contains('denied');
      _showPickerError(
        context,
        isDenied
            ? 'Нет доступа к камере. Разрешите доступ в настройках устройства.'
            : 'Камера недоступна (${e.message ?? e.code})',
      );
    } catch (_) {
      if (!context.mounted) return;
      _showPickerError(context, 'Не удалось сделать фотографию');
    }
  }

  Future<void> _showSourceChooser(BuildContext context) async {
    if (!enabled || _remainingSlots <= 0) return;
    final parentContext = context;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  LucideIcons.image,
                  color: Color(0xFF0F172A),
                ),
                title: const Text(
                  'Выбрать из галереи',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('Можно добавить ещё $_remainingSlots фото'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  _pickFromGallery(parentContext);
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  LucideIcons.camera,
                  color: Color(0xFF0F172A),
                ),
                title: const Text(
                  'Сделать фото камерой',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  _pickFromCamera(parentContext);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFullScreenPreview(BuildContext context, int initialIndex) {
    if (photoUrls.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => _PhotoGalleryPreviewDialog(
        photoUrls: photoUrls,
        initialIndex: initialIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canAddMore = enabled && _remainingSlots > 0;
    final totalOccupied = photoUrls.length + uploadingCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Необязательно • до $maxPhotos фото (первое станет обложкой)',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$totalOccupied/$maxPhotos',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 112,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              if (canAddMore)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Material(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () => _showSourceChooser(context),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 104,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFCBD5E1),
                            width: 1.3,
                          ),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              LucideIcons.plus,
                              size: 22,
                              color: Color(0xFF0F172A),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Добавить\nфото',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF334155),
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Uploaded thumbnails
              for (int i = 0; i < photoUrls.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _PhotoThumbnailTile(
                    url: photoUrls[i],
                    isCover: i == 0,
                    enabled: enabled,
                    onTap: () => _openFullScreenPreview(context, i),
                    onRemove: () => onRemoveAt(i),
                    onMakeCover: () => onMakeCover(i),
                  ),
                ),

              // In-flight direct MinIO upload placeholders
              for (int j = 0; j < uploadingCount; j++)
                Container(
                  width: 112,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Загрузка...',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhotoThumbnailTile extends StatelessWidget {
  final String url;
  final bool isCover;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onMakeCover;

  const _PhotoThumbnailTile({
    required this.url,
    required this.isCover,
    required this.enabled,
    required this.onTap,
    required this.onRemove,
    required this.onMakeCover,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isCover
                    ? const Color(0xFF059669)
                    : const Color(0xFFE2E8F0),
                width: isCover ? 2 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12.5),
              child: Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: 320,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const ColoredBox(
                    color: Color(0xFFF1F5F9),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                },
                errorBuilder: (_, __, ___) => const ColoredBox(
                  color: Color(0xFFF1F5F9),
                  child: Icon(LucideIcons.image, color: Color(0xFF94A3B8)),
                ),
              ),
            ),
          ),
        ),

        // Cover badge or "Make cover" pill
        Positioned(
          left: 6,
          bottom: 6,
          child: isCover
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Обложка',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                )
              : Material(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    onTap: enabled ? onMakeCover : null,
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.star, size: 11, color: Colors.amber),
                          SizedBox(width: 3),
                          Text(
                            'Главное',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),

        // Remove button
        if (enabled)
          Positioned(
            right: 5,
            top: 5,
            child: Material(
              color: Colors.black.withValues(alpha: 0.65),
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onRemove,
                customBorder: const CircleBorder(),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(LucideIcons.x, size: 13, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PhotoGalleryPreviewDialog extends StatefulWidget {
  final List<String> photoUrls;
  final int initialIndex;

  const _PhotoGalleryPreviewDialog({
    required this.photoUrls,
    required this.initialIndex,
  });

  @override
  State<_PhotoGalleryPreviewDialog> createState() =>
      _PhotoGalleryPreviewDialogState();
}

class _PhotoGalleryPreviewDialogState
    extends State<_PhotoGalleryPreviewDialog> {
  late final PageController _pageCtrl;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.photoUrls.length - 1);
    _pageCtrl = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageCtrl,
              itemCount: widget.photoUrls.length,
              onPageChanged: (idx) => setState(() => _currentIndex = idx),
              itemBuilder: (_, idx) => InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: Image.network(
                    widget.photoUrls[idx],
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      LucideIcons.image,
                      size: 48,
                      color: Colors.white54,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_currentIndex + 1} / ${widget.photoUrls.length}${_currentIndex == 0 ? " • Обложка" : ""}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Material(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).pop(),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(
                          LucideIcons.x,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
