import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:badgemagic/others/clipart_drawing_tools.dart';
import 'package:badgemagic/others/clipart_log.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:badgemagic/others/pixy/layout.dart';
import 'package:badgemagic/others/pixy/planner.dart';
import 'package:badgemagic/others/pixy/renderer.dart';
import 'package:llamadart/llamadart.dart';

// Android llama.cpp binaries are published for arm64 and x86_64.
final ClipartInference Function()? clipartInferenceFactory =
    sizeOf<IntPtr>() == 8 ? LocalClipartInference.new : null;

const _contextSize = 4096;
const _replyTokens = 512;

final clipartTools = List<ToolDefinition>.unmodifiable([
  for (final operation in ['add', 'erase']) ...[
    _DrawingTool(
      name: '${operation}_pixels',
      description: operation == 'add' ? 'Light pixels.' : 'Turn off pixels.',
      coordinates: 'Each point is [x,y].',
      tupleSize: 2,
    ),
    _DrawingTool(
      name: '${operation}_lines',
      description: operation == 'add'
          ? 'Draw straight lines including both endpoints.'
          : 'Erase straight lines including both endpoints.',
      coordinates: 'Each segment is [x1,y1,x2,y2].',
      tupleSize: 4,
    ),
  ],
]);

/// LFM3's template needs ToolParam. Extend its array schema with the actual
/// badge dimensions so the decoder can only emit valid coordinate tuples.
class _DrawingTool extends ToolDefinition {
  _DrawingTool({
    required super.name,
    required super.description,
    required String coordinates,
    required this.tupleSize,
  }) : super(parameters: [
          ToolParam.array('args',
              required: true,
              description: coordinates,
              itemType: ToolParam.array('tuple',
                  itemType: ToolParam.integer('coordinate'))),
        ]);

  final int tupleSize;

  @override
  Map<String, dynamic> toJsonSchema() {
    final schema = super.toJsonSchema();
    final args = schema['properties']['args'];
    args['minItems'] = 1;
    args['maxItems'] = tupleSize == 2 ? 32 : 16;
    args['items'] = <String, dynamic>{
      'type': 'array',
      'minItems': tupleSize,
      'maxItems': tupleSize,
      'prefixItems': [
        for (var i = 0; i < tupleSize; i++)
          {
            'type': 'integer',
            'minimum': 0,
            'maximum': i.isEven
                ? ClipartDrawingTools.width - 1
                : ClipartDrawingTools.height - 1,
          },
      ],
    };
    return schema;
  }
}

/// Only a complete native call can paint. Assistant prose is never executable.
ClipartReply clipartReply(LlamaCompletion result) {
  if (result.finishReason == LlamaFinishReason.length ||
      result.partialToolCalls.isNotEmpty) {
    throw const FormatException('Incomplete drawing response');
  }
  final text = result.text.trim();
  if (result.toolCalls.isEmpty) {
    if (result.finishReason == LlamaFinishReason.toolCalls ||
        (text.isEmpty && result.finishReason != LlamaFinishReason.stop)) {
      throw const FormatException('Missing drawing response');
    }
    return ClipartReply(text);
  }
  return ClipartReply(text,
      calls: List.unmodifiable([
        for (final call in result.toolCalls)
          (name: call.name, arguments: call.arguments),
      ]));
}

List<LlamaChatMessage> _batchMessages(ClipartBatch batch) => [
      LlamaChatMessage.withContent(role: LlamaChatRole.assistant, content: [
        if (batch.description.isNotEmpty) LlamaTextContent(batch.description),
        for (final exchange in batch.calls)
          LlamaToolCallContent(
            id: exchange.id,
            name: exchange.call.name,
            arguments: exchange.call.arguments,
            rawJson: jsonEncode(exchange.call.arguments),
          ),
      ]),
      for (final exchange in batch.calls)
        LlamaChatMessage.withContent(role: LlamaChatRole.tool, content: [
          LlamaToolResultContent(
            id: exchange.id,
            name: exchange.call.name,
            result: exchange.result,
          ),
        ]),
    ];

/// Never separate a tool result from its call. Drop older kept turns first,
/// then intermediate steps, retaining the request and latest observation.
Future<List<LlamaChatMessage>> clipartMessages(
  ClipartPrompt request,
  Future<int> Function(List<LlamaChatMessage>) countTokens,
) async {
  final recent = [
    for (final turn in request.recent)
      [
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: turn.user),
        for (final batch in turn.batches) ..._batchMessages(batch),
        LlamaChatMessage.fromText(
            role: LlamaChatRole.assistant,
            text: turn.finish ?? 'Partial preview kept.'),
      ],
  ];
  final batches = request.turn.batches.map(_batchMessages).toList();
  while (true) {
    final messages = [
      LlamaChatMessage.fromText(
          role: LlamaChatRole.system, text: request.system),
      for (final turn in recent) ...turn,
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: request.user),
      for (final batch in batches) ...batch,
    ];
    if (await countTokens(messages) <= _contextSize - _replyTokens) {
      return messages;
    }
    if (recent.isNotEmpty) {
      recent.removeAt(0);
    } else if (batches.length > 1) {
      // Retain the initial drawing intent while there is room.
      batches.removeAt(batches.length > 2 ? 1 : 0);
    } else {
      throw StateError('The drawing request exceeds the model context');
    }
  }
}

/// One engine per open editor. Only the download service supplies the path.
class LocalClipartInference implements ClipartInference {
  LocalClipartInference({PixyRenderer? renderer})
      : _renderer = renderer ?? PixyRenderer();
  final PixyRenderer _renderer;

  // Both Dart and native error logs are disabled by default in llamadart.
  static final _logging = LlamaLogging.configure(
    level: LlamaLogLevel.error,
    handler: (record) => ClipartLog.error(
        'llamadart', record.error ?? record.message, record.stackTrace),
  );

  LlamaEngine? _engine;
  bool _disposed = false;

  @override
  Future<ClipartReply> generate(String modelPath, ClipartPrompt request) async {
    await _logging;
    if (_disposed) throw StateError('Editor closed');
    // Leave CPU time for the UI, including Stop, on smaller devices.
    final threads = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);
    final timer = Stopwatch()..start();
    if (_engine == null) ClipartLog.trace('loading model cpuThreads=$threads');
    final engine = _engine ??
        await LlamaEngine.load(
          LlamaModel(ModelSource.path(modelPath)),
          params: ModelParams(
            device: ComputeDevice.cpu,
            contextSize: _contextSize,
            numberOfThreads: threads,
            numberOfThreadsBatch: threads,
            batchSize: 256,
            microBatchSize: 128,
          ),
        );
    // Stop can arrive while the native isolate is still loading the file.
    if (_disposed) {
      await engine.dispose();
      throw StateError('Request cancelled');
    }
    if (_engine == null) {
      ClipartLog.trace('model loaded ms=${timer.elapsedMilliseconds}');
      timer.reset();
    }
    _engine = engine;
    if (!request.pixelTools) {
      final plan =
          (await planScene(engine, request.text)).map(Sprite.fromJson).toList();
      if (_disposed) throw StateError('Request cancelled');
      ClipartLog.trace(
          'plan ms=${timer.elapsedMilliseconds} sprites=${plan.length}');
      timer.reset();
      final tiles = await _renderer.render(
          File(modelPath).parent.path, plan, request.grid);
      if (_disposed) throw StateError('Request cancelled');
      ClipartLog.trace('sprites ms=${timer.elapsedMilliseconds}');
      return ClipartReply.scene({for (final tile in tiles) ...tile.points});
    }

    // Let the model reason about the request before the first stroke. On
    // subsequent turns avoid repeating the same text until the token limit.
    final think = request.turn.batches.isEmpty;
    final messages = await clipartMessages(request, (chat) async {
      final template = await engine.chatTemplate(chat,
          tools: clipartTools, parallelToolCalls: true, enableThinking: think);
      return template.tokenCount ??
          (await engine.tokenize(template.prompt)).length;
    });
    if (_disposed) throw StateError('Request cancelled');
    final result = await engine.complete(messages,
        tools: clipartTools,
        parallelToolCalls: true,
        enableThinking: think,
        params: GenerationParams(
          maxTokens: _replyTokens,
          temp: 0,
          penalty: think ? 1 : 1.12,
          thinkingBudget: think ? const ThinkingBudget(maxTokens: 192) : null,
        ));
    ClipartLog.trace('completion ms=${timer.elapsedMilliseconds} '
        'tokens=${result.usage?.promptTokens}/${result.usage?.completionTokens} '
        'reason=${result.finishReason?.name} textLength=${result.text.length} '
        'thought=${result.thinking.isNotEmpty} nativeCalls=${result.toolCalls.length}');
    return clipartReply(result);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _renderer.close();
    final engine = _engine;
    _engine = null;
    engine?.cancelGeneration();
    await engine?.dispose();
  }
}
