import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Flow;
import 'package:flutter/services.dart';

import 'benchmark.dart';
import 'golden.dart';
import 'ink.dart';
import 'ink_canvas.dart';
import 'metrics.dart';
import 'workspace.dart';

void main() => runApp(const HandwritingLab());

class HandwritingLab extends StatelessWidget {
  const HandwritingLab({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Handwriting Lab',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF14665C)),
      scaffoldBackgroundColor: const Color(0xFFF2F6F3),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: const LabScreen(),
  );
}

class LabScreen extends StatefulWidget {
  const LabScreen({super.key});
  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  final _benchmark = Benchmark();
  final _modelStatus = <String, String>{};
  var _golden = <GoldenCase>[];
  var _captures = <String, List<Stroke>>{};
  var _ink = <Stroke>[];
  var _rows = <EvaluationRow>[];
  var _flow = Flow.all;
  var _cascadeLanguage = 'en-US';
  String? _caseId;
  String? _busy;
  var _tab = 0;
  var _finger = false;
  var _canvasVersion = 0;

  GoldenCase? get _sample =>
      _golden.where((sample) => sample.id == _caseId).firstOrNull;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_benchmark.close());
    super.dispose();
  }

  Future<void> _operation(
    String message,
    Future<void> Function() action,
  ) async {
    if (!mounted || _busy != null) return;
    setState(() => _busy = message);
    try {
      await action();
    } catch (error) {
      if (mounted) _notice(_errorText(error));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  String _errorText(Object error) => error is PlatformException
      ? '${error.code}: ${error.message ?? ''}'
      : error.toString();

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _load() => _operation('Cargando casos…', () async {
    final cases = readGolden(
      await rootBundle.loadString('assets/golden-set.json'),
    );
    final stored = await CaptureStore.load();
    if (!mounted) return;
    _golden = cases;
    _captures = {
      for (final sample in cases)
        if (sample.strokes.isNotEmpty) sample.id: sample.strokes,
      ...stored,
    };
    await _refreshModels();
  });

  Future<void> _refreshModels() async {
    final states = <String, String>{};
    for (final language in ['en-US', 'es-MX']) {
      try {
        states[language] = await _benchmark.ml.isInstalled(language)
            ? 'Instalado'
            : 'Por descargar';
      } catch (error) {
        states[language] = _errorText(error);
      }
    }
    for (final bundle in ModelBundle.values) {
      try {
        await bundle.paths();
        states[bundle.name] = 'Archivos instalados';
      } catch (error) {
        states[bundle.name] = _errorText(error);
      }
    }
    if (mounted) setState(() => _modelStatus.addAll(states));
  }

  void _selectCase(String? id) {
    setState(() {
      _caseId = id;
      _ink = List.of(_captures[id] ?? const []);
      _canvasVersion++;
    });
  }

  Future<void> _assign() => _operation('Guardando captura…', () async {
    final id = _caseId;
    if (id == null || _ink.isEmpty) return;
    final next = {..._captures, id: List<Stroke>.unmodifiable(_ink)};
    await CaptureStore.save(next);
    if (!mounted) return;
    _captures = next;
    _notice('Captura guardada para $id.');
  });

  Future<String?> _pickFile([List<String>? extensions]) async {
    final result = await FilePicker.platform.pickFiles(
      type: extensions == null ? FileType.any : FileType.custom,
      allowedExtensions: extensions,
      withData: false,
    );
    return result?.files.single.path;
  }

  Future<bool> _export(String filename, String text) async {
    final result = await FilePicker.platform.saveFile(
      fileName: filename,
      type: FileType.any,
      bytes: Uint8List.fromList(utf8.encode(text)),
    );
    return result != null;
  }

  Future<void> _exportInk({required bool all}) =>
      _operation('Exportando JSON…', () async {
        String contents;
        if (all) {
          contents = captureJson(_golden, _captures);
        } else if (_sample case final sample?) {
          contents = const JsonEncoder.withIndent(
            '  ',
          ).convert(sample.toJson(_ink));
        } else {
          contents = const JsonEncoder.withIndent(
            '  ',
          ).convert({'strokes': encodeStrokes(_ink)});
        }
        if (await _export(all ? 'golden-set.json' : 'trazos.json', contents) &&
            mounted) {
          _notice('JSON exportado.');
        }
      });

  Future<void> _importInk() => _operation('Importando JSON…', () async {
    final path = await _pickFile(['json']);
    if (path == null) return;
    final source = await File(path).readAsString();
    final imported = jsonDecode(source) as Map<String, dynamic>;
    if (imported.containsKey('cases')) {
      final known = _golden.map((sample) => sample.id).toSet();
      final next = {..._captures};
      var count = 0;
      for (final sample in readGolden(source)) {
        if (known.contains(sample.id) && sample.strokes.isNotEmpty) {
          next[sample.id] = sample.strokes;
          count++;
        }
      }
      if (count == 0) {
        throw const FormatException(
          'El archivo no incluye capturas de los casos conocidos.',
        );
      }
      await CaptureStore.save(next);
      if (!mounted) return;
      _captures = next;
      _selectCase(_caseId);
      _notice('$count capturas importadas.');
      return;
    }
    final ink = readStrokes(imported['strokes']);
    final id = imported['id'];
    final knownCase = id is String && _golden.any((sample) => sample.id == id);
    if (knownCase && ink.isNotEmpty) {
      final next = {..._captures, id: ink};
      await CaptureStore.save(next);
      if (!mounted) return;
      _captures = next;
      _caseId = id;
    }
    if (!mounted) return;
    setState(() {
      if (id is String && !knownCase) _caseId = null;
      _ink = List.of(ink);
      _canvasVersion++;
    });
    _notice('Trazos importados.');
  });

  Future<void> _download(String language) => _operation(
    'Descargando $language…',
    () async {
      try {
        if (!await _benchmark.ml.download(language) ||
            !await _benchmark.ml.isInstalled(language)) {
          throw StateError('Descarga incompleta para $language.');
        }
        if (mounted) setState(() => _modelStatus[language] = 'Instalado');
      } catch (error) {
        if (mounted) setState(() => _modelStatus[language] = _errorText(error));
        rethrow;
      }
    },
  );

  Future<void> _install(ModelBundle bundle, String name) =>
      _operation('Importando $name…', () async {
        final path = await _pickFile();
        if (path == null) return;
        await _benchmark.releaseBundle(bundle);
        await bundle.install(name, path);
        await _refreshModels();
        if (mounted) _notice('$name instalado.');
      });

  Future<void> _evaluate({required bool allCases}) =>
      _operation('Preparando evaluación…', () async {
        final flows = _benchmark.plan(_flow, _cascadeLanguage);
        final List<({GoldenCase? sample, List<Stroke> ink})> inputs = allCases
            ? [
                for (final sample in _golden)
                  (sample: sample, ink: _captures[sample.id] ?? const []),
              ]
            : [(sample: _sample, ink: List.of(_ink))];
        setState(() {
          _rows = [];
          _tab = 1;
        });
        var completed = 0;
        // Keep one image runner's sessions in memory at a time. Benchmarks run
        // sequentially so engine contention does not distort timing.
        for (final model in flows) {
          try {
            for (final input in inputs) {
              if (!mounted) return;
              setState(
                () => _busy =
                    '${model.name} · ${input.sample?.id ?? 'Lienzo'} · '
                    '${++completed}/${flows.length * inputs.length}',
              );
              final row = await _benchmark.run(model, input.ink, input.sample);
              if (mounted) setState(() => _rows.add(row));
            }
          } finally {
            await _benchmark.finishTrial(model);
          }
        }
      });

  @override
  Widget build(BuildContext context) {
    final disabled = _busy != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Handwriting Lab')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_busy case final message?) ...[
              const LinearProgressIndicator(),
              Padding(padding: const EdgeInsets.all(8), child: Text(message)),
            ],
            Expanded(
              child: switch (_tab) {
                0 => _capturePage(disabled),
                1 => _evaluationPage(disabled),
                _ => _modelsPage(disabled),
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.edit_outlined),
            label: 'Lienzo',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            label: 'Evaluar',
          ),
          NavigationDestination(
            icon: Icon(Icons.memory_outlined),
            label: 'Modelos',
          ),
        ],
      ),
    );
  }

  Widget _capturePage(bool disabled) {
    final sample = _sample;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _caseId ?? '',
                  key: ValueKey(_caseId),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Escritura libre'),
                    ),
                    for (final sample in _golden)
                      DropdownMenuItem(
                        value: sample.id,
                        child: Text(
                          '${sample.id} · ${sample.write}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: disabled
                      ? null
                      : (value) => _selectCase(value == '' ? null : value),
                ),
              ),
              const SizedBox(width: 10),
              Column(
                children: [
                  const Text('Dedo'),
                  Switch(
                    value: _finger,
                    onChanged: disabled
                        ? null
                        : (value) => setState(() => _finger = value),
                  ),
                ],
              ),
            ],
          ),
          if (sample != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                sample.confusion,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          Expanded(
            child: InkCanvas(
              key: ValueKey(_canvasVersion),
              strokes: _ink,
              finger: _finger,
              enabled: !disabled,
              onStroke: (stroke) => setState(() => _ink = [..._ink, stroke]),
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Deshacer trazo',
                icon: const Icon(Icons.undo),
                onPressed: disabled || _ink.isEmpty
                    ? null
                    : () => setState(
                        () => _ink = _ink.sublist(0, _ink.length - 1),
                      ),
              ),
              IconButton(
                tooltip: 'Borrar todo',
                icon: const Icon(Icons.delete_outline),
                onPressed: disabled || _ink.isEmpty
                    ? null
                    : () => setState(() {
                        _ink = [];
                        _canvasVersion++;
                      }),
              ),
              PopupMenuButton<String>(
                enabled: !disabled,
                tooltip: 'Archivos de trazos',
                onSelected: (choice) {
                  if (choice == 'import') {
                    unawaited(_importInk());
                  } else {
                    unawaited(_exportInk(all: choice == 'all'));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'import',
                    child: Text('Cargar trazos desde JSON'),
                  ),
                  PopupMenuItem(
                    value: 'current',
                    enabled: _ink.isNotEmpty,
                    child: const Text('Guardar trazos como JSON'),
                  ),
                  const PopupMenuItem(
                    value: 'all',
                    child: Text('Exportar golden set con capturas'),
                  ),
                ],
              ),
              const Spacer(),
              if (sample != null)
                Flexible(
                  flex: 4,
                  child: FilledButton.tonal(
                    onPressed: disabled || _ink.isEmpty ? null : _assign,
                    child: Text('Guardar ${sample.id}'),
                  ),
                ),
            ],
          ),
          FilledButton.icon(
            onPressed: disabled || _ink.isEmpty
                ? null
                : () => _evaluate(allCases: false),
            icon: const Icon(Icons.play_arrow),
            label: Text(
              _flow == Flow.all ? 'Correr todos' : 'Probar ${_flow.label}',
            ),
          ),
        ],
      ),
    );
  }

  Widget _evaluationPage(bool disabled) {
    final grouped = <String, List<EvaluationRow>>{};
    for (final row in _rows) {
      (grouped[row.model] ??= []).add(row);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        DropdownButtonFormField<Flow>(
          initialValue: _flow,
          decoration: const InputDecoration(labelText: 'Flujo'),
          items: [
            for (final flow in Flow.values)
              DropdownMenuItem(
                value: flow,
                child: Text('${flow.letter} · ${flow.label}'),
              ),
          ],
          onChanged: disabled ? null : (flow) => setState(() => _flow = flow!),
        ),
        if ([
          Flow.pp,
          Flow.cascade,
          Flow.cascadeBoth,
          Flow.manual,
          Flow.all,
        ].contains(_flow))
          DropdownButtonFormField<PpImageProfile>(
            initialValue: _benchmark.ppProfile,
            decoration: const InputDecoration(labelText: 'Preprocesamiento PP'),
            items: [
              for (final profile in PpImageProfile.values)
                DropdownMenuItem(value: profile, child: Text(profile.label)),
            ],
            onChanged: disabled
                ? null
                : (profile) => setState(() => _benchmark.ppProfile = profile!),
          ),
        if (_flow.usesCascade || _flow == Flow.all) ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _cascadeLanguage,
            decoration: const InputDecoration(
              labelText: 'Idioma de la cascada',
            ),
            items: const [
              DropdownMenuItem(value: 'en-US', child: Text('en-US')),
              DropdownMenuItem(value: 'es-MX', child: Text('es-MX')),
            ],
            onChanged: disabled
                ? null
                : (language) => setState(() => _cascadeLanguage = language!),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          '${_captures.length}/${_golden.length} casos con captura guardada',
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: disabled || _captures.isEmpty
                  ? null
                  : () => _evaluate(allCases: true),
              child: const Text('Evaluar set'),
            ),
            OutlinedButton(
              onPressed: disabled || _ink.isEmpty
                  ? null
                  : () => _evaluate(allCases: false),
              child: const Text('Evaluar lienzo'),
            ),
            TextButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('CSV'),
              onPressed: disabled || _rows.isEmpty
                  ? null
                  : () => _operation('Exportando CSV…', () async {
                      if (await _export(
                            'benchmark-v2.csv',
                            resultsCsv(_rows),
                          ) &&
                          mounted) {
                        _notice('CSV exportado.');
                      }
                    }),
            ),
          ],
        ),
        TextButton.icon(
          icon: const Icon(Icons.download),
          label: const Text('JSON de evaluación'),
          onPressed: disabled || _rows.isEmpty
              ? null
              : () => _operation('Exportando JSON…', () async {
                  await _export('benchmark-v2.json', resultsJson(_rows));
                }),
        ),
        for (final entry in grouped.entries)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(entry.key),
            subtitle: Text(_rate(entry.value)),
            onTap: () => _showCategories(entry.key, entry.value),
          ),
        if (_rows.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                'Caso',
                'Modelo',
                'Top-1',
                'Top-5',
                'CER',
                'ms',
                'Exacto',
                'Estado',
              ].map((title) => DataColumn(label: Text(title))).toList(),
              rows: [
                for (final row in _rows)
                  DataRow(
                    cells: [
                      DataCell(Text(row.sample?.id ?? 'Libre')),
                      DataCell(Text(row.model)),
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            row.top1 ?? '—',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        onTap: () => _showRow(row),
                      ),
                      DataCell(
                        Text(
                          row.candidates.length == 1
                              ? 'Top-1 único · ${_yes(row.top5)}'
                              : _yes(row.top5),
                        ),
                        onTap: () => _showRow(row),
                      ),
                      DataCell(Text(row.cer?.toStringAsFixed(3) ?? '—')),
                      DataCell(Text(row.latencyMs?.toString() ?? '—')),
                      DataCell(Text(_yes(row.exact))),
                      DataCell(Text(row.status), onTap: () => _showRow(row)),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  String _yes(bool? value) => value == null ? '—' : (value ? 'Sí' : 'No');

  String _rate(List<EvaluationRow> rows) {
    final counts = coverage(rows);
    return '${counts['exactos']} literales · ${counts['estructurales']} estructurales'
        ' / ${counts['aplicables']} aplicables · ${counts['fallidos']} fallidos';
  }

  void _showCategories(String name, List<EvaluationRow> rows) {
    final byCategory = <String, List<EvaluationRow>>{};
    for (final row in rows) {
      (byCategory[row.sample?.category ?? 'Libre'] ??= []).add(row);
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final entry in byCategory.entries)
                ListTile(
                  title: Text(entry.key),
                  subtitle: Text(_rate(entry.value)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  void _showRow(EvaluationRow row) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${row.sample?.id ?? 'Escritura libre'} · ${row.model}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (row.reference case final reference?)
                SelectableText('Referencia: $reference'),
              if (row.detail case final detail?) SelectableText(detail),
              Text(
                row.candidates.length == 1
                    ? 'Top-1 único'
                    : row.candidates.isEmpty
                    ? row.status
                    : 'Candidatos',
              ),
              for (final (index, candidate) in row.candidates.indexed)
                SelectableText(
                  '${index + 1}. ${candidate.source ?? row.model} · ${candidate.text}',
                ),
              if (row.tokenIds case final ids?)
                SelectableText('Tokens de salida: $ids'),
              for (final candidate in row.candidates)
                if (candidate.tokenIds case final ids?)
                  SelectableText(
                    '${candidate.source ?? row.model} · tokens: $ids',
                  ),
              Text(
                'Latencia ${row.latencyMs ?? '—'} ms · Exacto ${_yes(row.exact)}',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Widget _modelsPage(bool disabled) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
    children: [
      for (final language in ['en-US', 'es-MX'])
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('ML Kit $language'),
          subtitle: Text(_modelStatus[language] ?? 'Consultando…'),
          trailing: TextButton(
            onPressed: disabled || _modelStatus[language] == 'Instalado'
                ? null
                : () => _download(language),
            child: const Text('Descargar'),
          ),
        ),
      for (final bundle in ModelBundle.values) ...[
        const Divider(),
        Text(bundle.label, style: Theme.of(context).textTheme.titleLarge),
        Text(_modelStatus[bundle.name] ?? 'Consultando…'),
        for (final name in bundle.files.keys)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(name),
            trailing: TextButton(
              onPressed: disabled ? null : () => _install(bundle, name),
              child: const Text('Importar'),
            ),
          ),
      ],
    ],
  );
}
