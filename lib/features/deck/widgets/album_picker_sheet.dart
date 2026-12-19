import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/media_item.dart';

class AlbumPickerSheet extends StatelessWidget {
  const AlbumPickerSheet({
    required this.albums,
    required this.selectedAlbum,
    required this.onSelect,
    super.key,
  });

  final List<MediaAlbum> albums;
  final MediaAlbum? selectedAlbum;
  final ValueChanged<MediaAlbum> onSelect;

  static Future<MediaAlbum?> show(
    BuildContext context, {
    required List<MediaAlbum> albums,
    required MediaAlbum? selectedAlbum,
  }) {
    return showModalBottomSheet<MediaAlbum>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (context) => AlbumPickerSheet(
        albums: albums,
        selectedAlbum: selectedAlbum,
        onSelect: (album) => Navigator.of(context).pop(album),
      ),
    );
  }

  IconData _iconFor(AlbumCategory category) {
    return switch (category) {
      AlbumCategory.all => Icons.photo_library_outlined,
      AlbumCategory.screenshots => Icons.screenshot_rounded,
      AlbumCategory.whatsapp => Icons.chat_bubble_outline_rounded,
      AlbumCategory.camera => Icons.camera_alt_outlined,
      AlbumCategory.other => Icons.folder_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: AppColors.border),
          left: BorderSide(color: AppColors.border),
          right: BorderSide(color: AppColors.border),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(22, 18, 22, 12),
              child: Text(
                'Choose Deck',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const Divider(color: AppColors.borderSubtle),
            if (albums.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                child: Text(
                  'No photo albums found on this device.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: albums.length,
                  separatorBuilder: (_, _) => const Divider(
                    color: AppColors.borderSubtle,
                    indent: 66,
                  ),
                  itemBuilder: (context, index) {
                    final album = albums[index];
                    final isSelected = selectedAlbum?.id == album.id;
                    return InkWell(
                      onTap: () => onSelect(album),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.textPrimary
                                    : AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.textPrimary
                                      : AppColors.border,
                                ),
                              ),
                              child: Icon(
                                _iconFor(album.category),
                                size: 19,
                                color: isSelected
                                    ? AppColors.background
                                    : AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    album.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${album.assetCount} items',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isSelected)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.keep,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
