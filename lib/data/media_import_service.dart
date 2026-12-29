import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:media_metadata/media_metadata.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/project_model.dart';

/// Media import contract keeps picker/platform I/O replaceable in widget tests.
abstract interface class MediaImportService {
  Future<List<AssetReference>> pickAndImport({
    required String projectId,
    required TrackKind kind,
    required int frameRateNumerator,
    required int frameRateDenominator,
  });
}

/// Uses Android's native document picker (SAF), then copies the selected file
/// into app-private storage so project assets do not depend on temporary cache
/// files or broad shared-storage permissions.
class FileSystemMediaImportService implements MediaImportService {
  @override
  Future<List<AssetReference>> pickAndImport({
    required String projectId,
    required TrackKind kind,
    required int frameRateNumerator,
    required int frameRateDenominator,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(projectId)) {
      throw ArgumentError.value(projectId, 'projectId', 'Invalid project ID.');
    }
    if (frameRateNumerator <= 0 || frameRateDenominator <= 0) {
      throw ArgumentError('Project frame rate must be positive.');
    }

    final fileType = switch (kind) {
      TrackKind.video => FileType.video,
      TrackKind.image => FileType.image,
      TrackKind.audio => FileType.audio,
      _ => throw ArgumentError('Only video, image, and audio can be imported.'),
    };
    // file_picker v13 selects multiple files by default; the legacy
    // allowMultiple/withData arguments were removed in v13.
    final pickedFiles = await FilePicker.pickFiles(type: fileType);
    if (pickedFiles.isEmpty) return const [];

    final documents = await getApplicationDocumentsDirectory();
    final mediaDirectory = Directory(
      '${documents.path}/flutter_frame/media/$projectId',
    );
    await mediaDirectory.create(recursive: true);

    final imported = <AssetReference>[];
    for (var index = 0; index < pickedFiles.length; index++) {
      final picked = pickedFiles[index];
      final sourcePath = picked.path;
      if (sourcePath == null || sourcePath.isEmpty) {
        throw FileSystemException(
          'The selected media file has no readable local path.',
          picked.name,
        );
      }
      final extension = _safeExtension(picked.extension);
      final assetId =
          'asset_${DateTime.now().microsecondsSinceEpoch}_$index';
      final destination = File(
        '${mediaDirectory.path}/$assetId.$extension',
      );
      await File(sourcePath).copy(destination.path);
      final fileSizeBytes = await destination.length();

      Metadata? metadata;
      try {
        metadata = await MediaMetadata.read(
          destination.path,
          createThumbnail: kind == TrackKind.video,
        );
      } catch (_) {
        // Some uncommon codecs or image formats may not expose metadata.
        // Keep the imported file and fall back to basic name/size information.
      }

      final duration = metadata?.duration;
      final durationFrames = duration == null
          ? null
          : _durationToFrames(
              duration,
              frameRateNumerator,
              frameRateDenominator,
            );
      final imageMetadata = metadata?.imageMetadata;
      String? thumbnailUri;
      final thumbnailData = imageMetadata?.data;
      if (thumbnailData != null && thumbnailData.isNotEmpty) {
        final thumbnailExtension = _safeExtension(imageMetadata?.type);
        final thumbnail = File(
          '${mediaDirectory.path}/${assetId}_thumb.$thumbnailExtension',
        );
        await thumbnail.writeAsBytes(thumbnailData, flush: true);
        thumbnailUri = thumbnail.path;
      } else if (kind == TrackKind.image) {
        thumbnailUri = destination.path;
      }

      final width = kind == TrackKind.image
          ? imageMetadata?.width
          : metadata?.videoWidth;
      final height = kind == TrackKind.image
          ? imageMetadata?.height
          : metadata?.videoHeight;

      imported.add(
        AssetReference(
          id: assetId,
          uri: destination.path,
          kind: kind,
          displayName: picked.name,
          durationFrames: durationFrames,
          durationMilliseconds: duration?.inMilliseconds,
          width: width,
          height: height,
          fileSizeBytes: fileSizeBytes,
          mimeType: _mimeType(extension, kind),
          thumbnailUri: thumbnailUri,
          frameRate: metadata?.frameRate,
          sampleRate: metadata?.sampleRate,
          audioChannels: metadata?.audioChannels,
          codec: kind == TrackKind.video
              ? metadata?.videoCodec
              : metadata?.audioCodec,
        ),
      );
    }
    return imported;
  }

  int _durationToFrames(Duration duration, int numerator, int denominator) {
    final divisor = Duration.microsecondsPerSecond * denominator;
    final scaled = duration.inMicroseconds * numerator;
    final frames = (scaled + divisor ~/ 2) ~/ divisor;
    return frames < 1 ? 1 : frames;
  }

  String _safeExtension(String? extension) {
    final clean = (extension ?? '').replaceAll('.', '').toLowerCase();
    return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(clean) ? clean : 'bin';
  }

  String _mimeType(String extension, TrackKind kind) {
    const common = {
      'mp4': 'video/mp4',
      'm4v': 'video/x-m4v',
      'mov': 'video/quicktime',
      'mkv': 'video/x-matroska',
      'webm': 'video/webm',
      'avi': 'video/x-msvideo',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'png': 'image/png',
      'webp': 'image/webp',
      'heic': 'image/heic',
      'gif': 'image/gif',
      'mp3': 'audio/mpeg',
      'm4a': 'audio/mp4',
      'aac': 'audio/aac',
      'wav': 'audio/wav',
      'flac': 'audio/flac',
      'ogg': 'audio/ogg',
      'opus': 'audio/opus',
    };
    return common[extension] ?? switch (kind) {
      TrackKind.video => 'video/$extension',
      TrackKind.image => 'image/$extension',
      TrackKind.audio => 'audio/$extension',
      _ => 'application/octet-stream',
    };
  }
}
