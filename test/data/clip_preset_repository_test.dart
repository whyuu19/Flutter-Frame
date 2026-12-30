import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/clip_preset_repository.dart';
import 'package:flutter_frame/domain/clip_attribute_model.dart';
import 'package:flutter_frame/domain/project_model.dart';

void main() {
  test('favorites and recents persist against stable preset IDs',() async {
    final dir=await Directory.systemTemp.createTemp('ff-presets-');
    addTearDown(()=>dir.delete(recursive:true));
    final repo=ClipPresetRepository(directory:dir);
    const snapshot=ClipAttributeSnapshot(kind:TrackKind.shape,
      shapeType:'ellipse',shapeFillColor:0xFFFFD166);
    final preset=await repo.save('Sun shape',snapshot);
    await repo.setFavorite(preset.id,true); await repo.markRecent(preset.id);
    final restored=await repo.load();
    expect(restored.single.id,preset.id);
    expect(restored.single.favorite,isTrue);
    expect(restored.single.lastUsedAtMs,greaterThan(0));
    expect(restored.single.snapshot.shapeType,'ellipse');
  });
}
