// lib/screens/fibroid_mapping/fibroid_mapping_screen.dart
// Interactive fibroid mapping on a cut-section uterus. The 3D scene is a
// three.js page (assets/fibroid_mapping/index.html) served from the app's own
// assets over a local HTTP server, so it works fully offline. The page builds
// the uterus and fibroids from our existing models: the normal uterus plus the
// fibroid shapes extracted from the intramural/submucosal/subserosal/cervical
// models. The uterine wall expands around each fibroid.

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/model_3d_service.dart';
import '../../widgets/viewer_status_chip.dart';

class FibroidMappingScreen extends StatefulWidget {
  const FibroidMappingScreen({super.key});

  @override
  State<FibroidMappingScreen> createState() => _FibroidMappingScreenState();
}

class _FibroidType {
  final String id;
  final String label;
  final String figo;
  final Color color;
  const _FibroidType(this.id, this.label, this.figo, this.color);
}

const _types = <_FibroidType>[
  _FibroidType('submucosal', 'Submucosal', 'FIGO 0-2', Color(0xFFF472B6)),
  _FibroidType('intramural', 'Intramural', 'FIGO 3-4', Color(0xFFA78BFA)),
  _FibroidType('subserosal', 'Subserosal', 'FIGO 5-7', Color(0xFF60A5FA)),
  _FibroidType('cervical', 'Cervical', 'FIGO 8', Color(0xFFFBBF24)),
];

_FibroidType _typeOf(String id) =>
    _types.firstWhere((t) => t.id == id, orElse: () => _types[1]);

class _FibroidMappingScreenState extends State<FibroidMappingScreen> {
  static const _prefKeyLastMap = 'fibroid_map_last_v1';
  static const _bg = Color(0xFF0F172A);
  static const _card = Color(0xFF1E293B);
  static const _border = Color(0xFF334155);

  HttpServer? _server;
  WebViewController? _controller;
  bool _ready = false;
  String? _status = 'Opening fibroid mapping...';

  List<Map<String, dynamic>> _fibroids = [];
  int? _selectedId;
  bool _canUndo = false;

  String _newType = 'auto';
  double _newSize = 2.0;
  double? _selSizeDraft; // slider value while the user is dragging it
  bool _showLabels = false;

  // 'front' (coronal) or 'side' (mid-sagittal); each view has its own map.
  String _view = 'front';
  Map<String, int> _counts = const {'front': 0, 'side': 0};
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _server?.close(force: true);
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Local server: serves the page, three.js, the Draco decoder and the models
  // straight from the asset bundle (no internet needed).
  // ---------------------------------------------------------------------------
  static const _routes = <String, String>{
    '/three/': 'assets/three/',
    '/draco/': 'assets/draco/',
    '/models/': 'assets/fibroid_mapping/',
  };

  String? _assetFor(String path) {
    if (path == '/' || path == '/index.html') return 'assets/fibroid_mapping/index.html';
    if (path.contains('..')) return null;
    for (final e in _routes.entries) {
      if (path.startsWith(e.key)) return e.value + path.substring(e.key.length);
    }
    return null;
  }

  String _contentType(String asset) {
    if (asset.endsWith('.html')) return 'text/html; charset=utf-8';
    if (asset.endsWith('.js')) return 'application/javascript; charset=utf-8';
    if (asset.endsWith('.wasm')) return 'application/wasm';
    if (asset.endsWith('.glb')) return 'model/gltf-binary';
    return 'application/octet-stream';
  }

  Future<void> _start() async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen((request) async {
        final asset = _assetFor(Uri.decodeComponent(request.uri.path));
        try {
          if (asset == null) throw const FileSystemException('not found');
          final data = await rootBundle.load(asset);
          request.response.headers.set('Content-Type', _contentType(asset));
          request.response.headers.set('Access-Control-Allow-Origin', '*');
          request.response.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        } catch (_) {
          request.response.statusCode = 404;
        }
        try {
          await request.response.close();
        } catch (_) {}
      });

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF0A1628))
        ..setNavigationDelegate(NavigationDelegate(
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? true) {
              _setStatus('Load error ${e.errorCode}: ${e.description}');
            }
          },
        ))
        ..addJavaScriptChannel('MapBridge', onMessageReceived: (m) => _onMessage(m.message))
        ..loadRequest(Uri.parse('http://127.0.0.1:${server.port}/'));
      if (mounted) setState(() => _controller = controller);
    } catch (e) {
      _setStatus('Could not start fibroid mapping: $e');
    }
  }

  void _setStatus(String? s) {
    if (mounted) setState(() => _status = s);
  }

  Future<void> _js(String code) async {
    try {
      await _controller?.runJavaScript(code);
    } catch (e) {
      debugPrint('FibroidMapping JS error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Messages from the page
  // ---------------------------------------------------------------------------
  Future<void> _onMessage(String raw) async {
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (msg['event']) {
      case 'status':
        _setStatus(msg['text'] as String?);
        break;
      case 'viewReady':
        if (mounted) {
          setState(() {
            _switching = false;
            _status = null;
          });
        }
        break;
      case 'error':
        _setStatus('Error: ${msg['message']}');
        break;
      case 'ready':
        if (!mounted) return;
        setState(() {
          _ready = true;
          _status = null;
        });
        await _js("FM.setNewType('$_newType'); FM.setNewSize($_newSize); FM.setLabels($_showLabels);");
        final prefs = await SharedPreferences.getInstance();
        final last = prefs.getString(_prefKeyLastMap);
        if (last != null && last.isNotEmpty) {
          await _js('FM.loadState(${jsonEncode(last)});');
        }
        break;
      case 'state':
        if (!mounted) return;
        final list = (msg['fibroids'] as List? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        setState(() {
          _fibroids = list;
          _selectedId = (msg['selected'] as num?)?.toInt();
          _canUndo = msg['canUndo'] == true;
          if (msg['view'] is String) _view = msg['view'] as String;
          final c = msg['counts'];
          if (c is Map) {
            _counts = {
              'front': (c['front'] as num?)?.toInt() ?? 0,
              'side': (c['side'] as num?)?.toInt() ?? 0,
            };
          }
        });
        final rawState = msg['raw'] as String?;
        if (rawState != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_prefKeyLastMap, rawState);
        }
        break;
      case 'notice':
        if (mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(msg['text'] as String? ?? ''),
            backgroundColor: const Color(0xFFB45309),
            duration: const Duration(seconds: 3),
          ));
        }
        break;
      case 'snapshot':
        await _saveSnapshot(msg['data'] as String? ?? '');
        break;
    }
  }

  Map<String, dynamic>? get _selected {
    for (final f in _fibroids) {
      if ((f['id'] as num?)?.toInt() == _selectedId) return f;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------
  Future<void> _confirmClear() async {
    if (_fibroids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141E38),
        title: const Text('Clear all fibroids?', style: TextStyle(color: Colors.white)),
        content: const Text('You can undo this.', style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Clear', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok == true) await _js('FM.clearAll();');
  }

  Future<void> _saveSnapshot(String b64) async {
    if (b64.isEmpty) return;
    try {
      final bytes = base64Decode(b64);
      final baseDir = await Model3DService.instance.getCacheDirectory();
      // Same folder as the Gynaecology viewers' "Saved images".
      final dir = Directory('$baseDir/annotations/gynaecology');
      if (!await dir.exists()) await dir.create(recursive: true);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final viewName = _view == 'side' ? 'side' : 'front';
      await File('${dir.path}/Fibroid_map_${viewName}_$ts.png').writeAsBytes(bytes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Fibroid map saved (Saved images in Gynaecology models)'),
          backgroundColor: Colors.green,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0d1f3c),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Fibroid Mapping', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: 'Undo',
            onPressed: _ready && _canUndo ? () => _js('FM.undo();') : null,
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear all',
            onPressed: _ready && _fibroids.isNotEmpty ? _confirmClear : null,
          ),
          IconButton(
            icon: Icon(
              _showLabels ? Icons.label : Icons.label_off_outlined,
              color: _showLabels ? Colors.green : null,
            ),
            tooltip: _showLabels ? 'Hide labels' : 'Show labels',
            onPressed: _ready
                ? () {
                    setState(() => _showLabels = !_showLabels);
                    _js('FM.setLabels($_showLabels);');
                  }
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.center_focus_strong_outlined),
            tooltip: 'Reset view',
            onPressed: _ready ? () => _js('FM.resetView();') : null,
          ),
          IconButton(
            icon: const Icon(Icons.camera_alt_outlined),
            tooltip: 'Save image',
            onPressed: _ready ? () => _js('FM.snapshot();') : null,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: Stack(
                children: [
                  if (_controller != null)
                    WebViewWidget(
                      controller: _controller!,
                      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                        Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
                      },
                    ),
                  if (_status != null)
                    Positioned(
                      left: 12,
                      bottom: 12,
                      right: 12,
                      child: IgnorePointer(child: ViewerStatusChip(text: _status!)),
                    ),
                ],
              ),
            ),
            Container(
              width: 300,
              decoration: const BoxDecoration(
                color: _bg,
                border: Border(left: BorderSide(color: _border)),
              ),
              child: _buildPanel(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanel() {
    final sel = _selected;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildViewSwitch(),
        const SizedBox(height: 16),
        _sectionTitle('Add fibroid'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _typeChip('auto', 'Auto', null, _newType == 'auto', (v) => _setNewType(v)),
            for (final t in _types) _typeChip(t.id, t.label, t.color, _newType == t.id, (v) => _setNewType(v)),
          ],
        ),
        const SizedBox(height: 10),
        _sizeRow('New size', _newSize, (v) {
          setState(() => _newSize = v);
          _js('FM.setNewSize($v);');
        }),
        Text(
          _newType == 'auto'
              ? 'Tap the uterus to place. Auto picks the type from where you tap: cavity, wall, outer surface (or just outside it), or cervix.'
              : 'Tap the uterus to place a ${_typeOf(_newType).label.toLowerCase()} fibroid.',
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.35),
        ),
        const SizedBox(height: 6),
        const Text(
          'Drag a fibroid to move it. Drag elsewhere to rotate; pinch to zoom.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 11.5, height: 1.35),
        ),
        if (sel != null) ...[
          const SizedBox(height: 16),
          _buildSelectedCard(sel),
        ],
        const SizedBox(height: 16),
        _sectionTitle('Fibroids, ${_view == 'side' ? 'side' : 'front'} view (${_fibroids.length})'),
        const SizedBox(height: 6),
        if (_fibroids.isEmpty)
          const Text('None placed yet.', style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5))
        else
          for (final f in _fibroids) _fibroidRow(f),
        const SizedBox(height: 12),
        Text(
          _view == 'side'
              ? 'Mid-sagittal (side) section: A = anterior, P = posterior. Front and side are separate maps. Sizes are shown on a 7.5 cm uterus.'
              : 'Coronal section viewed from the front: R = patient\'s right. Front and side are separate maps. Sizes are shown on a 7.5 cm uterus.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 11, height: 1.35),
        ),
      ],
    );
  }

  Widget _buildViewSwitch() {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        segments: [
          ButtonSegment(
            value: 'front',
            icon: const Icon(Icons.crop_portrait, size: 16),
            label: Text('Front (${_counts['front'] ?? 0})'),
          ),
          ButtonSegment(
            value: 'side',
            icon: const Icon(Icons.flip, size: 16),
            label: Text('Side (${_counts['side'] ?? 0})'),
          ),
        ],
        selected: {_view},
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          backgroundColor: _card,
          foregroundColor: const Color(0xFFCBD5E1),
          selectedBackgroundColor: const Color(0xFF2563EB),
          selectedForegroundColor: Colors.white,
          side: const BorderSide(color: _border),
        ),
        onSelectionChanged: (!_ready || _switching)
            ? null
            : (sel) {
                final v = sel.first;
                if (v == _view) return;
                setState(() {
                  _switching = true;
                  _view = v;
                });
                _js("FM.setView('$v');");
              },
      ),
    );
  }

  void _setNewType(String v) {
    setState(() => _newType = v);
    _js("FM.setNewType('$v');");
  }

  Widget _buildSelectedCard(Map<String, dynamic> sel) {
    final type = _typeOf(sel['type'] as String);
    final cm = (sel['cm'] as num).toDouble();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2563EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Selected: #${sel['n']}  ${type.label}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18, color: Color(0xFF94A3B8)),
                tooltip: 'Deselect',
                visualDensity: VisualDensity.compact,
                onPressed: () => _js('FM.select(null);'),
              ),
            ],
          ),
          Text('${sel['figo']}  ·  ${sel['region']}',
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in _types)
                _typeChip(t.id, t.label, t.color, sel['type'] == t.id, (v) => _js("FM.setSelectedType('$v');")),
            ],
          ),
          const SizedBox(height: 8),
          _sizeRow(
            'Size',
            _selSizeDraft ?? cm,
            (v) {
              setState(() => _selSizeDraft = v);
              _js('FM.setSelectedSize($v);');
            },
            onEnd: (_) => setState(() => _selSizeDraft = null),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _js('FM.deleteSelected();'),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove fibroid'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFCA5A5),
                side: const BorderSide(color: Color(0xFF7F1D1D)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fibroidRow(Map<String, dynamic> f) {
    final type = _typeOf(f['type'] as String);
    final id = (f['id'] as num).toInt();
    final selected = id == _selectedId;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _js('FM.select($id);'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1E3A8A).withOpacity(0.45) : _card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? const Color(0xFF2563EB) : _border),
        ),
        child: Row(
          children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: type.color, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('#${f['n']}  ${type.label}  ·  ${(f['cm'] as num).toStringAsFixed(1)} cm',
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('${f['figo']}  ·  ${f['region']}',
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Text(
        t,
        style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 14, fontWeight: FontWeight.w700),
      );

  Widget _typeChip(String id, String label, Color? color, bool selected, ValueChanged<String> onTap) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, color: selected ? Colors.white : const Color(0xFFCBD5E1))),
      selected: selected,
      onSelected: _ready ? (_) => onTap(id) : null,
      avatar: color == null
          ? null
          : Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      selectedColor: const Color(0xFF2563EB),
      backgroundColor: _card,
      side: BorderSide(color: selected ? const Color(0xFF2563EB) : _border),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
  }

  Widget _sizeRow(String label, double value, ValueChanged<double> onChanged, {ValueChanged<double>? onEnd}) {
    final v = value.clamp(0.5, 10.0);
    return Row(
      children: [
        SizedBox(
          width: 74,
          child: Text('$label\n${v.toStringAsFixed(1)} cm',
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12, height: 1.3)),
        ),
        Expanded(
          child: Slider(
            value: v,
            min: 0.5,
            max: 10.0,
            divisions: 95,
            onChanged: _ready ? onChanged : null,
            onChangeEnd: onEnd,
          ),
        ),
      ],
    );
  }
}
