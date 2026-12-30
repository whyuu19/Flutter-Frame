import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:media_metadata/media_metadata.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/project_model.dart';

class PickedMediaFile {
  const PickedMediaFile({
    required this.name,
    required this.path,
    this.extension,
  });

  final String name;
  final String? path;
  final String? extension;
}

typedef MediaFilesPicker = Future<List<PickedMediaFile>> Function({
  required FileType type,
});

typedef MediaMetadataReader = Future<Metadata?> Function(
  String path, {
  required bool createThumbnail,
});

typedef DocumentsDirectoryProvider = Future<Directory> Function();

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
  FileSystemMediaImportService({
    MediaFilesPicker? picker,
    MediaMetadataReader? metadataReader,
    DocumentsDirectoryProvider? documentsDirectoryProvider,
  })  : _picker = picker ?? _pickFromPlatform,
        _metadataReader = metadataReader ?? _readPlatformMetadata,
        _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final MediaFilesPicker _picker;
  final MediaMetadataReader _metadataReader;
  final DocumentsDirectoryProvider _documentsDirectoryProvider;

  static Future<List<PickedMediaFile>> _pickFromPlatform({
    required FileType type,
  }) async {
    final files = await FilePicker.pickFiles(type: type);
    return files
        .map(
          (file) => PickedMediaFile(
            name: file.name,
            path: file.path,
            extension: file.extension,
          ),
        )
        .toList();
  }

  static Future<Metadata?> _readPlatformMetadata(
    String path, {
    required bool createThumbnail,
  }) =>
      MediaMetadata.read(path, createThumbnail: createThumbnail);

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
    // file_picker v13 returns a list from pickFiles(); multi-select is
    // enabled by default and allowMultiple is no longer a parameter.
    // Android uses the system document picker, not broad storage access.
    final pickedFiles = await _picker(type: fileType);
    if (pickedFiles.isEmpty) return const [];

    final documents = await _documentsDirectoryProvider();
    final mediaDirectory = Directory(
      documents.path + '/flutter_frame/media/' + projectId,
    );
    final directoryExisted = await mediaDirectory.exists();
    final createdFiles = <File>[];

    try {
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
        final idBase =
            'asset_' + DateTime.now().microsecondsSinceEpoch.toString() +
            '_' + index.toString();
        var assetId = idBase;
        var collision = 0;
        while (await File(
          mediaDirectory.path + '/' + assetId + '.' + extension,
        ).exists()) {
          collision++;
          assetId = idBase + '_' + collision.toString();
        }

        final destination = File(
          mediaDirectory.path + '/' + assetId + '.' + extension,
        );
        // Register the target before copying so a partial copy is also removed
        // if the underlying filesystem reports an error.
        createdFiles.add(destination);
        await File(sourcePath).copy(destination.path);
        final fileSizeBytes = await destination.length();

        Metadata? metadata;
        try {
          metadata = await _metadataReader(
            destination.path,
            createThumbnail: kind == TrackKind.video,
          );
        } catch (_) {
          // Unsupported codecs/formats must not block importing the source.
          // Keep the original and fall back to its name and file size.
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
        final thumbnailData = imageMetadata?.data;
        String? thumbnailUri;

        if (kind == TrackKind.image) {
          // The metadata plugin exposes a standalone image's own bytes.
          // Reuse the imported image instead of writing a duplicate copy.
          thumbnailUri = destination.path;
        } else if (thumbnailData != null && thumbnailData.isNotEmpty) {
          final thumbnailExtension = _safeExtension(imageMetadata?.type);
          final thumbnail = File(
            mediaDirectory.path + '/' + assetId + '_thumb.' +
                thumbnailExtension,
          );
          createdFiles.add(thumbnail);
          await thumbnail.writeAsBytes(thumbnailData, flush: true);
          thumbnailUri = thumbnail.path;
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
            mimeType: _mimeType(extension),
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
    } catch (_) {
      // Treat one picker session as a single import batch. Never leave copied
      // files behind without project asset references if a later item fails.
      for (final file in createdFiles.reversed) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Preserve the original import error; cleanup is best-effort.
        }
      }
      if (!directoryExisted) {
        try {
          if (await mediaDirectory.exists() &&
              await mediaDirectory.list().isEmpty) {
            await mediaDirectory.delete();
          }
        } catch (_) {
          // Parent storage folders may remain; they are safe to reuse.
        }
      }
      rethrow;
    }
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

  String _mimeType(String extension) {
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
    return common[extension] ?? 'application/octet-stream';
  }
}
