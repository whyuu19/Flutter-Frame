import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/data/content_bundle_repository.dart';
import 'package:flutter_frame/domain/content_bundle_model.dart';

void main() {
  late Directory dir;
  late ContentBundleRepository repo;
  setUp(() async { dir=await Directory.systemTemp.createTemp('ff-bundles-'); repo=ContentBundleRepository(directory:dir); });
  tearDown(() async { if(await dir.exists()) await dir.delete(recursive:true); });
  test('installs and lists offline bundle',() async {
    final item=ContentBundleManifest.builtIns.first;
    await repo.install(item);
    expect((await repo.listInstalled()).map((e)=>e.id),contains(item.id));
  });
  test('rejects executable payload and unsafe asset path',() {
    final item=ContentBundleManifest(id:'unsafe-bundle',name:'Unsafe',
      family:ContentBundleFamily.effects,version:'1.0.0',description:'unsafe',
      license:'test',data:{'script':'run'},assetsBase64:{'../a.png':'aGVsbG8='});
    expect(item.validate(),isNotEmpty);
  });
  test('dependency prevents uninstall until dependent removed',() async {
    final base=ContentBundleManifest(id:'base-bundle',name:'Base',
      family:ContentBundleFamily.effects,version:'1.0.0',description:'base',license:'test');
    final dependent=ContentBundleManifest(id:'dependent-bundle',name:'Dependent',
      family:ContentBundleFamily.filters,version:'1.0.0',description:'uses base',
      license:'test',dependencies:['base-bundle']);
    await repo.install(base); await repo.install(dependent);
    await expectLater(repo.uninstall(base.id),throwsStateError);
    await repo.uninstall(dependent.id); await repo.uninstall(base.id);
  });
}
