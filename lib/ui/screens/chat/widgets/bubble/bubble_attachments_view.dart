import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../../../data/models/message.dart';
import '../../../../widgets/media_viewers/audio_player_bubble.dart';
import '../../../../widgets/media_viewers/document_attachment_tile.dart';
import '../../../../widgets/media_viewers/image_viewer_screen.dart';
import '../../../../widgets/media_viewers/video_player_screen.dart';
import '../../../../widgets/media_viewers/video_thumbnail_preview.dart';

class BubbleAttachmentsView extends StatelessWidget {
  final Message message;
  final bool isOutgoing;

  const BubbleAttachmentsView({
    super.key,
    required this.message,
    required this.isOutgoing,
  });

  static bool isImageAttachment(MessageAttachment att) {
    final lowerType = att.fileType.toLowerCase();
    final urlLower = att.dataUrl.toLowerCase();
    return lowerType == 'image' ||
        urlLower.endsWith('.png') ||
        urlLower.endsWith('.jpg') ||
        urlLower.endsWith('.jpeg') ||
        urlLower.endsWith('.gif') ||
        urlLower.endsWith('.webp');
  }

  static bool isVideoAttachment(MessageAttachment att) {
    final lowerType = att.fileType.toLowerCase();
    final urlLower = att.dataUrl.toLowerCase();
    return lowerType == 'video' ||
        urlLower.endsWith('.mp4') ||
        urlLower.endsWith('.mov') ||
        urlLower.endsWith('.avi') ||
        urlLower.endsWith('.mkv') ||
        urlLower.endsWith('.webm') ||
        urlLower.endsWith('.3gp');
  }

  static bool isAudioAttachment(MessageAttachment att) {
    final lowerType = att.fileType.toLowerCase();
    final urlLower = att.dataUrl.toLowerCase();
    return lowerType == 'audio' ||
        urlLower.endsWith('.mp3') ||
        urlLower.endsWith('.ogg') ||
        urlLower.endsWith('.wav') ||
        urlLower.endsWith('.m4a') ||
        urlLower.endsWith('.aac') ||
        urlLower.endsWith('.opus');
  }

  static bool hasEdgeToEdgeMedia(Message message) {
    return message.attachments.any(
      (a) => isImageAttachment(a) || isVideoAttachment(a),
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = message.attachments.where(isImageAttachment).toList();
    final others = message.attachments
        .where((a) => !isImageAttachment(a))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (images.length == 1)
          _buildSingleImage(context, images.first, [images.first.dataUrl], 0)
        else if (images.length > 1)
          _buildImageGrid(context, images),
        if (images.isNotEmpty && others.isNotEmpty) const SizedBox(height: 4),
        ...others.map((att) {
          final isVideo = isVideoAttachment(att);
          if (isVideo) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: _buildAttachment(context, att, isOutgoing: isOutgoing),
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            child: _buildAttachment(context, att, isOutgoing: isOutgoing),
          );
        }),
      ],
    );
  }

  Widget _buildSingleImage(
    BuildContext context,
    MessageAttachment att,
    List<String> allUrls,
    int index,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ImageViewerScreen.openGallery(
        context,
        imageUrls: allUrls,
        initialIndex: index,
        title: att.fileName,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 245,
          minHeight: 200,
          maxHeight: 200,
        ),
        child: CachedNetworkImage(
          imageUrl: att.dataUrl,
          height: 200,
          memCacheWidth: 800,
          fadeInDuration: const Duration(milliseconds: 100),
          fadeOutDuration: const Duration(milliseconds: 60),
          fit: BoxFit.cover,
          placeholder: (ctx, url) => Container(
            height: 200,
            color: Colors.black12,
            child: const Center(
              child: Icon(
                Icons.image_outlined,
                size: 32,
                color: Colors.white30,
              ),
            ),
          ),
          errorWidget: (ctx, url, error) => Container(
            height: 160,
            color: Colors.black12,
            child: const Center(
              child: Icon(Icons.broken_image_rounded, size: 36),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageGrid(BuildContext context, List<MessageAttachment> images) {
    final urls = images.map((a) => a.dataUrl).toList();
    final count = images.length;

    Widget buildTile(int idx, {required double height, int extraCount = 0}) {
      return _buildGridImageTile(
        context,
        images[idx],
        urls,
        idx,
        height: height,
        extraCount: extraCount,
      );
    }

    Widget grid;
    if (count == 2) {
      grid = Row(
        children: [
          Expanded(child: buildTile(0, height: 140)),
          const SizedBox(width: 2),
          Expanded(child: buildTile(1, height: 140)),
        ],
      );
    } else if (count == 3) {
      grid = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildTile(0, height: 130),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(child: buildTile(1, height: 90)),
              const SizedBox(width: 2),
              Expanded(child: buildTile(2, height: 90)),
            ],
          ),
        ],
      );
    } else {
      // 4 images (or more: 2x2 grid with +N overlay on the 4th tile)
      grid = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: buildTile(0, height: 105)),
              const SizedBox(width: 2),
              Expanded(child: buildTile(1, height: 105)),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(child: buildTile(2, height: 105)),
              const SizedBox(width: 2),
              Expanded(
                child: buildTile(
                  3,
                  height: 105,
                  extraCount: count > 4 ? count - 4 : 0,
                ),
              ),
            ],
          ),
        ],
      );
    }

    return SizedBox(width: 250, child: grid);
  }

  Widget _buildGridImageTile(
    BuildContext context,
    MessageAttachment att,
    List<String> allUrls,
    int index, {
    required double height,
    int extraCount = 0,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ImageViewerScreen.openGallery(
        context,
        imageUrls: allUrls,
        initialIndex: index,
        title: att.fileName,
      ),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: att.dataUrl,
              memCacheWidth: 500,
              fadeInDuration: const Duration(milliseconds: 100),
              fadeOutDuration: const Duration(milliseconds: 60),
              fit: BoxFit.cover,
              placeholder: (ctx, url) => Container(
                color: Colors.black12,
                child: const Center(
                  child: Icon(
                    Icons.image_outlined,
                    size: 24,
                    color: Colors.white30,
                  ),
                ),
              ),
              errorWidget: (ctx, url, error) => Container(
                color: Colors.black12,
                child: const Icon(Icons.broken_image_rounded, size: 24),
              ),
            ),
            if (extraCount > 0)
              Container(
                color: Colors.black54,
                alignment: Alignment.center,
                child: Text(
                  '+$extraCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoAttachment(
    BuildContext context,
    MessageAttachment att, {
    required bool isOutgoing,
  }) {
    return VideoThumbnailPreview(
      videoUrl: att.dataUrl,
      thumbUrl: att.thumbUrl,
      initialDurationSeconds: att.duration,
      onTap: () => VideoPlayerScreen.open(
        context,
        videoUrl: att.dataUrl,
        title: att.fileName,
      ),
    );
  }

  Widget _buildAttachment(
    BuildContext context,
    MessageAttachment att, {
    required bool isOutgoing,
  }) {
    if (isImageAttachment(att)) {
      return _buildSingleImage(context, att, [att.dataUrl], 0);
    }

    if (isVideoAttachment(att)) {
      return _buildVideoAttachment(context, att, isOutgoing: isOutgoing);
    }

    if (isAudioAttachment(att)) {
      return AudioPlayerBubble(
        audioUrl: att.dataUrl,
        isOutgoing: isOutgoing,
        fileName: att.fileName,
        initialDurationSeconds: att.duration,
        transcribedText: att.transcribedText,
      );
    }

    return DocumentAttachmentTile(
      fileUrl: att.dataUrl,
      fileName: att.fileName,
      fileSize: att.fileSize,
      fileType: att.fileType,
      isOutgoing: isOutgoing,
    );
  }
}
