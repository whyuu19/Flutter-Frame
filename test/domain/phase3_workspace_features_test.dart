import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frame/domain/project_model.dart';
import 'package:flutter_frame/domain/timeline_editing.dart';
import 'package:flutter_frame/domain/clip_attribute_model.dart';
import 'package:flutter_frame/domain/animation_effect_model.dart';

void main() {
  test('Shape style and effect graph persist through project schema v7', () {
    final project = EditorProject(
      id:'shape-project',name:'Shape',width:1080,height:1920,
      frameRateNumerator:30,durationFrames:300,
      tracks:const [TimelineTrack(id:'shape-track',name:'Shape',kind:TrackKind.shape,
        clips:[TimelineClip(id:'shape',startFrame:0,durationFrames:100,
          shapeType:'ellipse',shapeFillColor:0xFFFFD166,shapeStrokeWidth:3)])],
    );
    const graph = EffectGraph(nodes:[
      EffectGraphNode(id:'src',kind:EffectNodeKind.source),
      EffectGraphNode(id:'blur',kind:EffectNodeKind.blur,inputs:['src'],parameters:{'sigma':4}),
      EffectGraphNode(id:'out',kind:EffectNodeKind.output,inputs:['blur']),
    ],outputNodeId:'out');
    final updated=TimelineEditing.updateClipEffectGraph(project,
      trackId:'shape-track',clipId:'shape',effectGraph:graph);
    final restored=EditorProject.decode(updated.encode());
    expect(restored.tracks.single.clips.single.shapeType,'ellipse');
    expect(restored.tracks.single.clips.single.shapeFillColor,0xFFFFD166);
    expect(restored.tracks.single.clips.single.effectGraph.validate(),isEmpty);
    expect(restored.validate(),isEmpty);
  });

  test('Copy Paste Attributes preserves target identity, timing and content', () {
    const source=TimelineClip(id:'source',startFrame:10,durationFrames:50,
      text:'Source',fontFamily:'serif',fontSize:40,
      transform:TransformData(x:12,y:-8,scaleX:1.2,scaleY:1.2));
    const target=TimelineClip(id:'target',startFrame:100,durationFrames:25,text:'Target');
    final project=EditorProject(id:'attrs',name:'Attrs',width:1920,height:1080,
      frameRateNumerator:30,durationFrames:300,tracks:const [
        TimelineTrack(id:'a',name:'A',kind:TrackKind.text,clips:[source]),
        TimelineTrack(id:'b',name:'B',kind:TrackKind.text,clips:[target]),
      ]);
    final snapshot=ClipAttributeSnapshot.fromClip(TrackKind.text,source);
    final updated=TimelineEditing.pasteClipAttributes(project,trackId:'b',
      clipId:'target',attributes:snapshot);
    final result=updated.tracks.last.clips.single;
    expect(result.id,'target'); expect(result.startFrame,100);
    expect(result.durationFrames,25); expect(result.text,'Target');
    expect(result.fontFamily,'serif'); expect(result.transform.x,12);
    expect(updated.validate(),isEmpty);
  });

  test('multi-delete and duplicate do not overlap or change duration', () {
    final project=EditorProject(id:'multi',name:'Multi',width:1920,height:1080,
      frameRateNumerator:30,durationFrames:200,tracks:const [
        TimelineTrack(id:'lane',name:'Shapes',kind:TrackKind.shape,clips:[
          TimelineClip(id:'a',startFrame:0,durationFrames:50),
          TimelineClip(id:'b',startFrame:50,durationFrames:50),
          TimelineClip(id:'c',startFrame:120,durationFrames:50),
        ]),
      ]);
    final duplicate=TimelineEditing.duplicateClip(project,trackId:'lane',
      clipId:'b',newClipId:'b-copy');
    expect(duplicate.tracks.single.clips,hasLength(4));
    expect(duplicate.validate(),isEmpty);
    final deleted=TimelineEditing.deleteClips(duplicate,clipIds:{'a','c'});
    expect(deleted.tracks.single.clips.map((e)=>e.id).toSet(),
      containsAll({'b','b-copy'}));
    expect(deleted.validate(),isEmpty);
  });
}
