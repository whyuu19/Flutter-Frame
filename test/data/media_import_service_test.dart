import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_metadata/media_metadata.dart';
import 'package:flutter_frame/data/media_import_service.dart';
import 'package:flutter_frame/domain/project_model.dart';

void main() {
  late Directory temporaryRoot;
  late Directory documentsDirectory;

  setUp(() async {
    temporaryRoot = await Directory.systemTemp.createTemp(
      'flutter_frame_import_test_',
    );
    documentsDirectory = Directory(temporaryRoot.path + '/documents');
    await documentsDirectory.create(recursive: true);
  });

  tearDown(() async {
    if (await temporaryRoot.exists()) {
      await temporaryRoot.delete(recursive: true);
    }
  });

  test('copies video into project storage and persists metadata thumbnail',
      () async {
    final source = File(temporaryRoot.path + '/source.mp4');
    await source.writeAsBytes([1, 2, 3, 4]);

    var requestedType = FileType.any;
    var requestedThumbnail = false;
    final service = FileSystemMediaImportService(
      picker: ({required type}) async {
        requestedType = type;
        return [
          PlatformFile(
            name: 'source.mp4',
            size: 4,
            path: source.path,
            extension: 'mp4',
          ),
        ];
      },
      metadataReader: (path, {required createThumbnail}) async {
        expect(await File(path).exists(), isTrue);
        requestedThumbnail = createThumbnail;
        return Metadata(
          duration: const Duration(seconds: 2),
          videoWidth: 1280,
          videoHeight: 720,
          frameRate: 30,
          videoCodec: 'H264',
          imageMetadata: ImageMetadata(
            data: Uint8List.fromList([9, 8, 7]),
            type: 'jpeg',
            width: 320,
            height: 180,
            isGenerated: true,
          ),
        );
      },
      documentsDirectoryProvider: () async => documentsDirectory,
    );

    final imported = await service.pickAndImport(
      projectId: 'project_1',
      kind: TrackKind.video,
      frameRateNumerator: 30,
      frameRateDenominator: 1,
    );

    expect(requestedType, FileType.video);
    expect(requestedThumbnail, isTrue);
    expect(imported, hasLength(1));
    final asset = imported.single;
    expect(asset.kind, TrackKind.video);
    expect(asset.durationFrames, 60);
    expect(asset.durationMilliseconds, 2000);
    expect(asset.width, 1280);
    expect(asset.height, 720);
    expect(asset.frameRate, 30);
    expect(asset.codec, 'H264');
    expect(asset.fileSizeBytes, 4);
    expect(asset.mimeType, 'video/mp4');
    expect(
      asset.uri,
      startsWith(
        documentsDirectory.path + '/flutter_frame/media/project_1/',
      ),
    );
    expect(await File(asset.uri).readAsBytes(), [1, 2, 3, 4]);
    expect(asset.thumbnailUri, isNotNull);
    expect(await File(asset.thumbnailUri!).readAsBytes(), [9, 8, 7]);
  });

  test('uses the imported image as its thumbnail without duplicating it',
      () async {
    final source = File(temporaryRoot.path + '/still.png');
    await source.writeAsBytes([1, 2, 3, 4, 5]);

    final service = FileSystemMediaImportService(
      picker: ({required type}) async {
        expect(type, FileType.image);
        return [
          PlatformFile(
            name: 'still.png',
            size: 5,
            path: source.path,
            extension: 'png',
          ),
        ];
      },
      metadataReader: (path, {required createThumbnail}) async {
        expect(createThumbnail, isFalse);
        return Metadata(
          imageMetadata: ImageMetadata(
            data: Uint8List.fromList([1, 2, 3, 4, 5]),
            type: 'png',
            width: 1920,
            height: 1080,
          ),
        );
      },
      documentsDirectoryProvider: () async => documentsDirectory,
    );

    final imported = await service.pickAndImport(
      projectId: 'project_1',
      kind: TrackKind.image,
      frameRateNumerator: 30,
      frameRateDenominator: 1,
    );

    final asset = imported.single;
    expect(asset.width, 1920);
    expect(asset.height, 1080);
    expect(asset.thumbnailUri, asset.uri);
    final files = await Directory(
      documentsDirectory.path + '/flutter_frame/media/project_1',
    ).list().toList();
    expect(files, hasLength(1));
  });

  test('preserves audio duration, sample rate, channels, and codec', () async {
    final source = File(temporaryRoot.path + '/music.mp3');
    await source.writeAsBytes([4, 3, 2, 1]);

    final service = FileSystemMediaImportService(
      picker: ({required type}) async {
        expect(type, FileType.audio);
        return [
          PlatformFile(
            name: 'music.mp3',
            size: 4,
            path: source.path,
            extension: 'mp3',
          ),
        ];
      },
      metadataReader: (path, {required createThumbnail}) async {
        expect(createThumbnail, isFalse);
        return Metadata(
          duration: const Duration(seconds: 3),
          sampleRate: 48000,
          audioChannels: 2,
          audioCodec: 'MP3',
        );
      },
      documentsDirectoryProvider: () async => documentsDirectory,
    );

    final imported = await service.pickAndImport(
      projectId: 'project_1',
      kind: TrackKind.audio,
      frameRateNumerator: 30,
      frameRateDenominator: 1,
    );

    final asset = imported.single;
    expect(asset.durationFrames, 90);
    expect(asset.durationMilliseconds, 3000);
    expect(asset.sampleRate, 48000);
    expect(asset.audioChannels, 2);
    expect(asset.codec, 'MP3');
    expect(asset.thumbnailUri, isNull);
  });

  test('rolls back earlier copies when a later item in the batch fails',
      () async {
    final validSource = File(temporaryRoot.path + '/first.mp4');
    await validSource.writeAsBytes([1, 2, 3]);
    final missingSource = File(temporaryRoot.path + '/missing.mp4');

    final service = FileSystemMediaImportService(
      picker: ({required type}) async => [
        PlatformFile(
          name: 'first.mp4',
          size: 3,
          path: validSource.path,
          extension: 'mp4',
        ),
        PlatformFile(
          name: 'missing.mp4',
          size: 3,
          path: missingSource.path,
          extension: 'mp4',
        ),
      ],
      metadataReader: (path, {required createThumbnail}) async => null,
      documentsDirectoryProvider: () async => documentsDirectory,
    );

    await expectLater(
      service.pickAndImport(
        projectId: 'project_1',
        kind: TrackKind.video,
        frameRateNumerator: 30,
        frameRateDenominator: 1,
      ),
      throwsA(isA<FileSystemException>()),
    );

    final mediaDirectory = Directory(
      documentsDirectory.path + '/flutter_frame/media/project_1',
    );
    expect(await mediaDirectory.exists(), isFalse);
  });

  test('cancelled picker does not create project media storage', () async {
    final service = FileSystemMediaImportService(
      picker: ({required type}) async => const [],
      documentsDirectoryProvider: () async => documentsDirectory,
    );

    final imported = await service.pickAndImport(
      projectId: 'project_1',
      kind: TrackKind.video,
      frameRateNumerator: 30,
      frameRateDenominator: 1,
    );

    expect(imported, isEmpty);
    expect(
      await Directory(documentsDirectory.path + '/flutter_frame').exists(),
      isFalse,
    );
  });
}
