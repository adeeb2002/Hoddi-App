import 'dart:io';

import 'package:flutter/material.dart';

import '../core/image_storage.dart';

/// عارض صور ذكي يدعم الصور المحلية أولاً ثم الكاش ثم الروابط السحابية (ImgBB)
class AppImage extends StatelessWidget {
  final String? localPath;
  final String? remoteUrl;
  final double width;
  final double height;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;
  final double fallbackIconSize;

  const AppImage({
    super.key,
    this.localPath,
    this.remoteUrl,
    this.width = 60,
    this.height = 60,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.fallbackIcon = Icons.checkroom_rounded,
    this.fallbackIconSize = 28,
  });

  bool get hasLocalFile =>
      localPath != null &&
      localPath!.trim().isNotEmpty &&
      File(localPath!).existsSync();

  bool get hasRemoteUrl =>
      remoteUrl != null &&
      remoteUrl!.trim().isNotEmpty &&
      remoteUrl!.trim().startsWith('http');

  bool get hasAnyImage => hasLocalFile || hasRemoteUrl;

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (hasLocalFile) {
      child = Image.file(
        File(localPath!),
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else if (hasRemoteUrl) {
      final cachedFile = LocalImageStorage.getCachedFileSync(remoteUrl);
      if (cachedFile != null) {
        child = Image.file(
          cachedFile,
          width: width,
          height: height,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _networkWidget(context, remoteUrl!),
        );
      } else {
        LocalImageStorage.cacheRemoteImage(remoteUrl!);
        child = _networkWidget(context, remoteUrl!);
      }
    } else {
      child = _fallback(context);
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: Container(
        width: width,
        height: height,
        color: Theme.of(context)
            .colorScheme
            .primaryContainer
            .withValues(alpha: 0.45),
        child: child,
      ),
    );
  }

  Widget _networkWidget(BuildContext context, String url) {
    return Image.network(
      url,
      width: width,
      height: height,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: loadingProgress.expectedTotalBytes != null
                  ? loadingProgress.cumulativeBytesLoaded /
                      loadingProgress.expectedTotalBytes!
                  : null,
            ),
          ),
        );
      },
      errorBuilder: (_, _, _) => _fallback(context),
    );
  }

  Widget _fallback(BuildContext context) {
    return Center(
      child: Icon(
        fallbackIcon,
        size: fallbackIconSize,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

/// نافذة معاينة الصورة بالحجم الكامل (محلية أو كاش أو سحابية من ImgBB)
void showImagePreviewDialog(
  BuildContext context, {
  String? localPath,
  String? remoteUrl,
  String? title,
}) {
  final hasLocal = localPath != null &&
      localPath.trim().isNotEmpty &&
      File(localPath).existsSync();
  final hasRemote = remoteUrl != null &&
      remoteUrl.trim().isNotEmpty &&
      remoteUrl.trim().startsWith('http');
  if (!hasLocal && !hasRemote) return;

  final cached = hasRemote ? LocalImageStorage.getCachedFileSync(remoteUrl) : null;

  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null && title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
          Flexible(
            child: hasLocal
                ? Image.file(File(localPath), fit: BoxFit.contain)
                : (cached != null
                    ? Image.file(cached, fit: BoxFit.contain)
                    : Image.network(
                        remoteUrl!,
                        fit: BoxFit.contain,
                        loadingBuilder: (ctx, child, progress) {
                          if (progress == null) return child;
                          return const Padding(
                            padding: EdgeInsets.all(32),
                            child: CircularProgressIndicator(),
                          );
                        },
                      )),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    ),
  );
}
