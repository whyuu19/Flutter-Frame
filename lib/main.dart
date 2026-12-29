import 'package:flutter/material.dart';

void main() {
  runApp(const FlutterFrameApp());
}

class FlutterFrameApp extends StatelessWidget {
  const FlutterFrameApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Frame',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101116),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8B7CFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const EditorScreen(),
    );
  }
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  static const _duration = 15.0;
  double _playhead = 2.4;
  bool _playing = false;
  int _selectedLayer = 0;
  String _activeTool = 'Transform';

  final List<_EditorLayer> _layers = [
    _EditorLayer(name: 'Text • Title', type: 'TEXT', start: 0, length: 5.5),
    _EditorLayer(name: 'Shape • Accent', type: 'SHAPE', start: 1.2, length: 7.0),
    _EditorLayer(name: 'Footage', type: 'VIDEO', start: 0, length: 15),
    _EditorLayer(name: 'Background', type: 'COLOR', start: 0, length: 15),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FLUTTER FRAME', style: TextStyle(fontSize: 13, letterSpacing: 1.8, fontWeight: FontWeight.w800)),
            Text('Untitled composition', style: TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Undo', onPressed: () {}, icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Redo', onPressed: () {}, icon: const Icon(Icons.redo)),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonal(onPressed: () => _showMessage('Export pipeline belum dipasang.'), child: const Text('Export')),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(flex: 5, child: _preview()),
            _transport(),
            Expanded(flex: 4, child: _timeline()),
            _toolBar(),
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF08090D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Center(
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF24233B), Color(0xFF101116), Color(0xFF32234A)],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                const Positioned(
                  left: 18,
                  bottom: 20,
                  child: Text('YOUR NEXT\\nFRAME STARTS HERE',
                    style: TextStyle(fontSize: 20, height: 1.05, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(6)),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: Text('PREVIEW • 16:9', style: TextStyle(fontSize: 9, letterSpacing: 1.1)),
                    ),
                  ),
                ),
                const Positioned(right: 18, bottom: 18, child: Icon(Icons.movie_creation_outlined, size: 28, color: Colors.white38)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _transport() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Text(_formatTime(_playhead), style: const TextStyle(fontFeatures: [] , fontSize: 12, fontWeight: FontWeight.w700)),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _playhead = 0),
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          IconButton.filled(
            onPressed: () => setState(() => _playing = !_playing),
            icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _playhead = _duration),
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const Spacer(),
          Text(_formatTime(_duration), style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }

  Widget _timeline() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF181A22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text('TIMELINE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _showMessage('Penambahan layer akan masuk pada tahap model project.'),
                icon: const Icon(Icons.add, size: 18),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _playhead = 0),
                icon: const Icon(Icons.my_location, size: 16),
              ),
            ],
          ),
          SizedBox(
            height: 22,
            child: Row(
              children: List.generate(6, (i) => Expanded(
                child: Text('${i * 3}s', style: const TextStyle(fontSize: 9, color: Colors.white38)),
              )),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Column(
                    children: _layers.asMap().entries.map((entry) {
                      final i = entry.key;
                      final layer = entry.value;
                      return Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _selectedLayer = i),
                          child: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 4),
                            decoration: BoxDecoration(
                              color: _selectedLayer == i ? Colors.white10 : Colors.transparent,
                              border: const Border(bottom: BorderSide(color: Colors.white10)),
                            ),
                            child: Text(layer.type, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800,
                              color: _selectedLayer == i ? const Color(0xFFB9AEFF) : Colors.white54)),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) => setState(() => _playhead = (details.localPosition.dx / width * _duration).clamp(0, _duration)),
                        onHorizontalDragUpdate: (details) => setState(() => _playhead = (_playhead + details.delta.dx / width * _duration).clamp(0, _duration)),
                        child: Stack(
                          children: [
                            Column(
                              children: _layers.asMap().entries.map((entry) {
                                final i = entry.key;
                                final layer = entry.value;
                                return Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white10))),
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: layer.length / _duration,
                                        child: FractionalTranslation(
                                          translation: Offset(layer.start / layer.length, 0),
                                          child: Container(
                                            margin: const EdgeInsets.symmetric(vertical: 5),
                                            decoration: BoxDecoration(
                                              color: _layerColor(i).withValues(alpha: _selectedLayer == i ? 0.95 : 0.55),
                                              borderRadius: BorderRadius.circular(5),
                                              border: _selectedLayer == i ? Border.all(color: Colors.white70) : null,
                                            ),
                                            alignment: Alignment.centerLeft,
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                            child: Text(layer.name, maxLines: 1, overflow: TextOverflow.clip,
                                              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600)),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            Positioned(
                              left: (width * (_playhead / _duration)).clamp(0, width - 1),
                              top: 0,
                              bottom: 0,
                              child: Container(width: 2, color: const Color(0xFFFF6F91)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolBar() {
    const tools = [
      ('Transform', Icons.open_with),
      ('Effects', Icons.auto_awesome),
      ('Keyframes', Icons.diamond_outlined),
      ('Text', Icons.title),
      ('Layers', Icons.layers_outlined),
    ];
    return Container(
      height: 72,
      decoration: const BoxDecoration(color: Color(0xFF181A22), border: Border(top: BorderSide(color: Colors.white10))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: tools.map((tool) {
          final selected = _activeTool == tool.$1;
          return InkWell(
            onTap: () => setState(() => _activeTool = tool.$1),
            child: SizedBox(
              width: 66,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(tool.$2, size: 20, color: selected ? const Color(0xFFB9AEFF) : Colors.white54),
                  const SizedBox(height: 5),
                  Text(tool.$1, style: TextStyle(fontSize: 9, color: selected ? Colors.white : Colors.white54)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Color _layerColor(int index) {
    const colors = [Color(0xFF8B7CFF), Color(0xFF4FB7B0), Color(0xFF4D83C7), Color(0xFF777B88)];
    return colors[index % colors.length];
  }

  String _formatTime(double seconds) {
    final whole = seconds.floor();
    final frames = ((seconds - whole) * 30).floor();
    return '${(whole ~/ 60).toString().padLeft(2, '0')}:${(whole % 60).toString().padLeft(2, '0')}:${frames.toString().padLeft(2, '0')}';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EditorLayer {
  const _EditorLayer({required this.name, required this.type, required this.start, required this.length});

  final String name;
  final String type;
  final double start;
  final double length;
}
