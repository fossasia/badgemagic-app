import 'package:llamadart/llamadart.dart';

// Constrain the wire format and badge coordinates, never the vocabulary.
final sceneOutput =
    LlamaStructuredOutput<List<Map<String, dynamic>>>.jsonValueSchema(
  schema: const {
    'type': 'array',
    'minItems': 1,
    'maxItems': 8,
    'items': {
      'type': 'object',
      'properties': {
        'subject': {'type': 'string', 'minLength': 1, 'maxLength': 64},
        'x': {'type': 'integer', 'minimum': 0, 'maximum': 43},
        'y': {'type': 'integer', 'minimum': 0, 'maximum': 10},
        'height': {'type': 'integer', 'minimum': 1, 'maximum': 11},
      },
      'required': ['subject', 'x', 'y', 'height'],
      'additionalProperties': false,
    },
  },
  decoder: (value) => (value as List).cast<Map<String, dynamic>>(),
);

Future<List<Map<String, dynamic>>> planScene(
    LlamaEngine engine, String prompt) async {
  final reply = await engine.complete(
    [
      LlamaChatMessage.fromText(
          role: LlamaChatRole.system,
          text:
              "Convert the user's request into a JSON array, one entry per explicitly named object. "
              "Include each requested object, nothing else. Do not duplicate objects unless requested. "
              "Translate each subject to a short English noun phrase without positions or numbers. "
              "The 44x11 pixel display has center (22,5). Default height is 11 pixels. "
              "Position each object according to its own description. Left is x=6, right is x=37, otherwise x=22. "
              "Use exact coordinates and sizes if specified."),
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: prompt),
    ],
    responseFormat: sceneOutput.responseFormat,
    enableThinking: true,
    params: const GenerationParams(
        maxTokens: 512,
        temp: 0,
        penalty: 1,
        thinkingBudget: ThinkingBudget(maxTokens: 192)),
  );
  if (reply.finishReason != LlamaFinishReason.stop) {
    throw const FormatException('Incomplete scene plan');
  }
  return sceneOutput.parse(reply.text);
}
