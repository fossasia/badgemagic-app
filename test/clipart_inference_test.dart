import 'dart:convert';

import 'package:badgemagic/others/clipart_agent.dart';
import 'package:badgemagic/others/clipart_inference.dart';
import 'package:badgemagic/others/clipart_prompt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

void main() {
  final finish = clipartReply(const LlamaCompletion(
      text: 'Drawing complete.', finishReason: LlamaFinishReason.stop));

  LlamaToolCallContent nativeCall(
          String name, Map<String, dynamic> arguments) =>
      LlamaToolCallContent(
          id: 'call_0',
          name: name,
          arguments: arguments,
          rawJson: jsonEncode(arguments));

  ClipartReply call(String name, List<Object?> args, {String text = ''}) =>
      clipartReply(LlamaCompletion(
        text: text,
        toolCalls: [
          nativeCall(name, {'args': args})
        ],
        finishReason: LlamaFinishReason.toolCalls,
      ));

  late List<List<bool>> grid;
  late ClipartAgent agent;
  final trace = <String>[];
  setUp(() {
    trace.clear();
    grid = List.generate(11, (_) => List.filled(44, false));
    agent = ClipartAgent();
  });

  // Simulate the editor consuming one whole action before the next request.
  Future<List<ClipartPrompt>> draw(
      String text, List<ClipartReply> replies) async {
    final requests = <ClipartPrompt>[];
    final actions = agent.draw(
      text,
      trace: trace.add,
      snapshot: () => [
        for (final row in grid) [...row]
      ],
      generate: (prompt) async {
        requests.add(prompt);
        return replies[requests.length - 1];
      },
    );
    await for (final changes in actions) {
      expect(changes, isNotEmpty);
      for (final point in changes) {
        grid[point.y][point.x] = !grid[point.y][point.x];
      }
    }
    return requests;
  }

  test('a line connects visible dots without changing the endpoints', () async {
    grid[2][1] = grid[2][3] = true;
    final request = ClipartPrompt('Connect the two dots', grid);
    expect(request.system, contains('44x11'));
    expect(request.user, contains('02 .#.#.'));
    expect(request.user, contains('y=2 x=1,3'));
    expect(request.user, contains('Current request: Connect the two dots'));
    final requests = await draw('Connect the two dots', [
      call('add_lines', [
        [1, 2, 3, 2]
      ]),
      finish
    ]);
    expect(requests.last.turn.batches.single.calls.single.result,
        contains('Added 1 pixel.'));
    expect(grid[2].sublist(1, 4), [true, true, true]);
  });

  test('one sentence guides the current drawing without becoming a tool call',
      () async {
    const description = 'A thin stem with petals on the right.';
    final requests = await draw('flower', [
      call(
          'add_lines',
          [
            [0, 5, 30, 5]
          ],
          text: description),
      finish,
    ]);
    expect(requests.first.system, contains('Inspect the updated canvas'));
    expect(requests.first.system, isNot(contains('{"done"')));
    expect(requests.first.system, isNot(contains('starting with')));
    expect(requests.last.user, requests.first.user);
    expect(requests.last.user, isNot(contains(description)));
    final batch = requests.last.turn.batches.single;
    expect(batch.description, description);
    expect(batch.calls.single.result, contains('y=5 x=0..30'));
    expect(trace.last, 'step=2 stop=finish');
    expect(trace.join(), isNot(contains(description)));

    final next = (await draw('another', [finish])).single;
    expect(next.recent, isEmpty);
    expect(next.user, isNot(contains(description)));
    expect(next.turn.batches, isEmpty);
  });

  test('llamadart receives paired calls, actual canvases and kept replies',
      () async {
    const description = 'I will paint two points and join them.';
    final dots = call(
        'add_pixels',
        [
          [2, 5],
          [6, 5]
        ],
        text: description);
    final line = call('add_lines', [
      [2, 5, 6, 5]
    ]);
    final requests = await draw('join the dots', [dots, line, finish]);
    final first = await clipartMessages(requests.first, (_) async => 100);
    expect(first.map((m) => m.role.name), ['system', 'user']);
    final chat = await clipartMessages(requests.last, (_) async => 100);
    expect(chat.map((m) => m.role.name),
        ['system', 'user', 'assistant', 'tool', 'assistant', 'tool']);
    expect(chat.take(2).map((m) => m.toJson()), first.map((m) => m.toJson()));
    expect(chat[1].content, contains('Lit pixels: none'));
    expect(chat[1].content, isNot(contains('Just drawn')));
    expect(chat[2].toJson()['content'], description);
    for (final i in [2, 4]) {
      final call = chat[i].parts.whereType<LlamaToolCallContent>().single;
      final result = chat[i + 1].parts.single as LlamaToolResultContent;
      final original = (i == 2 ? dots : line).calls.single;
      expect(call.name, original.name);
      expect(call.arguments, original.arguments);
      expect(jsonDecode(call.rawJson), call.arguments);
      expect(call.id, isNotEmpty);
      expect(result.id, call.id);
      expect(result.name, call.name);
    }
    expect(chat[3].toJson()['tool_call_id'],
        isNot(chat[5].toJson()['tool_call_id']));
    expect(chat[3].content, contains('y=5 x=2,6'));
    expect(chat[5].content, contains('Added 3 pixels'));
    expect(chat[5].content, contains('y=5 x=2..6'));
    agent.remember(grid);
    final next = (await draw('now another', [finish])).single;
    final followUp = await clipartMessages(next, (_) async => 100);
    expect(followUp.take(chat.length).map((m) => m.toJson()),
        chat.map((m) => m.toJson()));
    expect(followUp[6].role, LlamaChatRole.assistant);
    expect(followUp[6].content, finish.text);
    expect(followUp.last.role, LlamaChatRole.user);
    expect(followUp.last.content, contains('now another'));
    expect(followUp.last.content, contains('y=5 x=2..6'));
    expect(followUp.last.content, isNot(contains('join the dots')));
  });

  test('one assistant reply runs in order and keeps all matched results',
      () async {
    final reply = clipartReply(LlamaCompletion(
      text: 'Two end points joined by a line.',
      toolCalls: [
        nativeCall('add_pixels', {
          'args': [
            [2, 5],
            [6, 5]
          ]
        }),
        nativeCall('add_lines', {
          'args': [
            [2, 5, 6, 5]
          ]
        }),
      ],
      finishReason: LlamaFinishReason.toolCalls,
    ));
    final requests = await draw('connect', [reply, finish]);
    expect(requests, hasLength(2));
    expect(requests.first.system, contains('multiple tool calls'));
    final chat = await clipartMessages(requests.last, (_) async => 100);
    expect(chat.map((m) => m.role.name),
        ['system', 'user', 'assistant', 'tool', 'tool']);
    expect(chat[2].parts.whereType<LlamaTextContent>().single.text, reply.text);
    final calls = chat[2].parts.whereType<LlamaToolCallContent>().toList();
    expect(calls.map((c) => c.name), ['add_pixels', 'add_lines']);
    expect(calls[0].id, isNot(calls[1].id));
    for (final (i, call) in calls.indexed) {
      final result = chat[i + 3].parts.single as LlamaToolResultContent;
      expect(result.id, call.id);
      expect(result.name, call.name);
      expect(call.arguments, reply.calls[i].arguments);
    }
    expect(chat[3].content, 'Added 2 pixels.');
    expect(chat[4].content, startsWith('Added 3 pixels.'));
    expect(chat[4].content, endsWith(ClipartPrompt.canvas(grid)));
    expect(grid[5].sublist(2, 7), everyElement(isTrue));

    agent.remember(grid);
    final next = (await draw('again', [finish])).single;
    final replay = await clipartMessages(next, (_) async => 100);
    expect(replay.take(chat.length).map((m) => m.toJson()),
        chat.map((m) => m.toJson()));
  });

  test('redundant calls cannot stop a later stroke in the same reply',
      () async {
    grid[0][0] = true;
    final dot = call('add_pixels', [
      [0, 0]
    ]);
    final next = call('add_pixels', [
      [1, 0]
    ]);
    final requests = await draw('one more', [
      dot,
      ClipartReply('', calls: [
        ...dot.calls,
        ...dot.calls,
        ...next.calls,
        ...dot.calls,
      ]),
      finish,
    ]);
    final calls = requests.last.turn.batches.last.calls;
    expect(calls, hasLength(4));
    expect(calls[2].result, 'Added 1 pixel.');
    expect(calls.last.result, contains('y=0 x=0..1'));
    expect(calls.last.result, isNot(contains('Do not repeat')));
    expect(trace.last, 'step=3 stop=finish');
  });

  test('context trimming never separates an assistant from its results',
      () async {
    ClipartReply pair(int x) => ClipartReply('', calls: [
          for (var i = x; i < x + 2; i++)
            (
              name: 'add_pixels',
              arguments: {
                'args': [
                  [i, 0]
                ]
              }
            ),
        ]);
    final requests = await draw('dots', [pair(0), pair(2), pair(4), finish]);
    final chat = await clipartMessages(
        requests.last, (messages) async => messages.length * 600);
    expect(chat.map((m) => m.role.name),
        ['system', 'user', 'assistant', 'tool', 'tool']);
    expect(chat[2].parts.whereType<LlamaToolCallContent>().map((c) => c.id),
        chat.skip(3).map((m) => m.toJson()['tool_call_id']));
    expect(chat.last.content, contains('y=0 x=0..5'));
    await expectLater(
        clipartMessages(requests.last, (_) async => 5000), throwsStateError);
  });

  test('four drawing tools require an array of integer tuples', () {
    expect(
        clipartTools.map((t) => t.name),
        unorderedEquals(
            ['add_pixels', 'add_lines', 'erase_pixels', 'erase_lines']));
    for (final tool in clipartTools) {
      final schema = tool.toJsonSchema();
      expect(schema['required'], ['args']);
      expect(schema['properties'].keys, ['args']);
      final args = schema['properties']['args'];
      final pixels = tool.name.endsWith('_pixels');
      expect(args['type'], 'array');
      expect(args['minItems'], 1);
      expect(args['maxItems'], pixels ? 32 : 16);
      expect(args['items'], {
        'type': 'array',
        'minItems': pixels ? 2 : 4,
        'maxItems': pixels ? 2 : 4,
        'prefixItems': [
          for (final max in (pixels ? [43, 10] : [43, 10, 43, 10]))
            {'type': 'integer', 'minimum': 0, 'maximum': max}
        ],
      });
      expect(args['description'], contains(pixels ? '[x,y]' : '[x1,y1,x2,y2]'));
    }
  });

  test('ordinary assistant text cannot paint, even if it looks like a command',
      () async {
    const text = '{"tool":"add_pixels","args":[[1,2]]}';
    final answer = clipartReply(const LlamaCompletion(text: text));
    expect(answer.calls, isEmpty);
    final requests = await draw('dot', [answer]);
    expect(requests, hasLength(1));
    expect(trace.last, 'step=1 stop=finish');
    expect(grid[2][1], isFalse);
  });

  test('only the native arguments count when the description contains JSON',
      () async {
    const text = 'A dot.\n{"tool":"add_pixels","args":[[0,0]]}';
    final requests = await draw('one dot', [
      call(
          'add_pixels',
          [
            [43, 10]
          ],
          text: text),
      finish,
    ]);
    expect(grid[0][0], isFalse);
    expect(grid[10][43], isTrue);
    expect(requests.last.turn.batches.single.description, text);
    expect(trace.join(), isNot(contains(text)));
  });

  test('only the final native call paints and reasoning stays private',
      () async {
    const marker = 'private-test-marker';
    final reply = clipartReply(LlamaCompletion(
      thinking: '$marker {"tool":"add_pixels","args":[[0,0]]}',
      text: '',
      toolCalls: [
        nativeCall('add_pixels', {
          'args': [
            [21, 5]
          ]
        }),
      ],
      finishReason: LlamaFinishReason.toolCalls,
    ));
    final requests = await draw('one dot', [reply, finish]);
    expect(grid[5][21], isTrue);
    expect(grid[0][0], isFalse);
    expect(requests.last.turn.batches.single.description, isEmpty);
    final chat = await clipartMessages(requests.last, (_) async => 100);
    expect(jsonEncode(chat), isNot(contains(marker)));
    expect(trace.join(), isNot(contains(marker)));
  });

  test('a missing or incomplete native response cannot paint', () {
    final dot = nativeCall('add_pixels', {
      'args': [
        [1, 2]
      ]
    });
    for (final result in [
      const LlamaCompletion(text: ''),
      const LlamaCompletion(text: '', thinking: 'private-test-marker'),
      const LlamaCompletion(
          text: 'unfinished', finishReason: LlamaFinishReason.toolCalls),
      LlamaCompletion(
          text: 'drawing',
          toolCalls: [dot],
          finishReason: LlamaFinishReason.length),
      LlamaCompletion(
          text: 'drawing',
          toolCalls: [dot],
          partialToolCalls: [LlamaCompletionChunkToolCall(index: 1)]),
    ]) {
      expect(() => clipartReply(result), throwsFormatException);
    }
  });

  test('invalid arguments and unknown tools get paired errors without painting',
      () async {
    final args = {
      'args': [
        [0, 0]
      ]
    };
    for (final invalid in [
      nativeCall('add_lines', {}),
      nativeCall('add_pixels', {'args': '[[0,0]]'}),
      nativeCall('add_pixels', {...args, 'extra': true}),
      for (final name in [
        'draw_outline',
        'plan_drawing',
        'accept_drawing',
        'finish',
        'save',
        'stamp',
        'transfer',
        'place_saved',
        'connect_two_dots',
        'add_bitmap',
        'draw',
        'compose'
      ])
        nativeCall(name, args),
    ]) {
      final reply =
          clipartReply(LlamaCompletion(text: '', toolCalls: [invalid]));
      final requests = await draw('dot', [reply, finish]);
      final chat = await clipartMessages(requests.last, (_) async => 100);
      final call = chat[2].parts.single as LlamaToolCallContent;
      final result = chat.last.parts.single as LlamaToolResultContent;
      expect(call.name, invalid.name);
      expect(call.arguments, invalid.arguments);
      expect(result.id, call.id);
      expect(result.name, invalid.name);
      expect(chat.last.content, startsWith('Tool failed.'));
      expect(chat.last.content, isNot(contains('already lit')));
      expect(chat.last.content, contains('Lit pixels: none'));
      expect(grid.expand((row) => row), everyElement(isFalse));
    }
  });

  test('the model can correct a failed call while valid siblings survive',
      () async {
    final reply = clipartReply(LlamaCompletion(text: '', toolCalls: [
      nativeCall('add_pixels', {
        'args': [
          [2, 5]
        ]
      }),
      nativeCall('add_lines', {
        'args': [
          [0, 0, 1, 0],
          [1, 0, 1, 11]
        ]
      }),
      nativeCall('add_pixels', {
        'args': [
          [6, 5]
        ]
      }),
    ]));
    final requests = await draw('join the dots', [
      reply,
      call('add_lines', [
        [2, 5, 6, 5]
      ]),
      finish,
    ]);
    final chat = await clipartMessages(requests[1], (_) async => 100);
    final calls = chat[2].parts.whereType<LlamaToolCallContent>();
    expect(chat.skip(3).map((m) => m.toJson()['tool_call_id']),
        calls.map((c) => c.id));
    expect(chat[3].content, 'Added 1 pixel.');
    expect(chat[4].content, contains('Expected x = 0..43 and y = 0..10'));
    expect(chat[5].content, contains('y=5 x=2,6'));
    expect(grid[0], everyElement(isFalse));
    expect(grid[5].sublist(2, 7), everyElement(isTrue));
    expect(requests.last.turn.batches.last.calls.single.result,
        startsWith('Added 3 pixels.'));
  });

  test('edits use the actual canvas, including prior strokes and erasures',
      () async {
    grid[3][2] = true;
    final requests = await draw('change this drawing', [
      call('add_lines', [
        [1, 3, 7, 3]
      ]),
      ClipartReply('', calls: [
        ...call('erase_lines', [
          [2, 3, 4, 3]
        ]).calls,
        ...call('erase_pixels', [
          [7, 3],
          [7, 3]
        ]).calls,
        ...call('add_pixels', [
          [2, 3],
          [2, 4]
        ]).calls,
      ]),
      finish,
    ]);
    final results = requests.last.turn.batches.last.calls;
    expect(results[0].result, 'Erased 3 pixels.');
    expect(results[1].result, 'Erased 1 pixel.');
    expect(results[2].result, startsWith('Added 2 pixels.'));
    expect(results[2].result, endsWith(ClipartPrompt.canvas(grid)));
    expect(
        grid[3].sublist(1, 8), [true, true, false, false, true, true, false]);
    expect(grid[4][2], isTrue);
    expect(agent.hasPartialPreview, isFalse);
  });

  test('repeated add and erase cycles stop with a partial preview', () async {
    final dot = call('add_pixels', [
      [0, 0]
    ]);
    final erase = call('erase_pixels', [
      [0, 0]
    ]);
    await draw('draw', [dot, erase, dot]);
    expect(trace.last, 'step=3 stop=no_progress');
    expect(agent.hasPartialPreview, isTrue);
    expect(grid[0][0], isTrue);
  });

  test('an unending series of new strokes is kept as partial work', () async {
    final requests = await draw('keep drawing', [
      for (var i = 0; i < 484; i++)
        call('add_pixels', [
          [i % 44, i ~/ 44]
        ]),
    ]);
    expect(requests.length, lessThan(484));
    expect(trace.last, 'stop=step_limit');
    expect(agent.hasPartialPreview, isTrue);
    agent.remember(grid);
    final next = (await draw('continue', [finish])).single;
    expect(next.recent.single.finish, isNull);
    expect(next.recent.single.batches.last.calls.last.result,
        endsWith(ClipartPrompt.canvas(grid)));
  });

  test('an unapplied stroke is never reported to the model as successful',
      () async {
    var steps = 0;
    final actions = agent.draw('add a pixel',
        snapshot: () => grid,
        generate: (_) async {
          steps++;
          return call('add_pixels', [
            [5, 6]
          ]);
        });
    await expectLater(actions.drain<void>(), throwsStateError);
    expect(steps, 1);
    agent.remember(grid);
    expect((await draw('next', [finish])).single.recent, isEmpty);
  });

  test('two invalid replies stop without endless correction requests',
      () async {
    final invalid = call('add_pixels', [
      [44, 5]
    ]);
    final requests = await draw('dot', [invalid, invalid]);
    expect(requests, hasLength(2));
    expect(trace.last, 'step=2 stop=no_progress');
    expect(grid.expand((row) => row), everyElement(isFalse));
  });

  test('the model can end a request without drawing or invoking a tool',
      () async {
    grid[3][2] = true;
    final requests = await draw('keep the dot', [finish]);
    expect(requests, hasLength(1));
    expect(trace.last, 'step=1 stop=finish');
    expect(grid[3][2], isTrue);
    expect(grid.expand((row) => row).where((on) => on), hasLength(1));
  });

  test('a native stop needs no text after a successful stroke', () async {
    final stop = clipartReply(
        const LlamaCompletion(text: '', finishReason: LlamaFinishReason.stop));
    await draw('horizontal line', [
      call('add_lines', [
        [0, 5, 43, 5]
      ]),
      stop,
    ]);
    expect(grid[5], everyElement(isTrue));
    expect(trace.last, 'step=2 stop=finish');
  });

  test('the agent validates every coordinate and batch before preview',
      () async {
    for (final invalid in [
      call('add_pixels', []),
      call('add_pixels', [
        [0, 0],
        [44, 10]
      ]),
      call('add_pixels', [
        [0, -1]
      ]),
      call('add_pixels', [
        [1.2, 0]
      ]),
      call('add_pixels', [
        [1, 2, 3, 4]
      ]),
      call('add_lines', [
        [1, 2, 3]
      ]),
      call('add_lines', [
        [0, 0, 43, 10],
        [0, 0, 1, 11]
      ]),
    ]) {
      final requests = await draw('dot', [invalid, finish]);
      final result = requests.last.turn.batches.single.calls.single.result;
      expect(result, startsWith('Tool failed.'));
      expect(result, contains('Correct the call'));
      expect(grid.expand((row) => row), everyElement(isFalse));
    }
  });

  test('a repeated stroke gets a paired correction before the model continues',
      () async {
    final dot = call('add_pixels', [
      [0, 0]
    ]);
    final requests = await draw('two dots', [
      dot,
      dot,
      call('add_pixels', [
        [2, 0]
      ]),
      finish,
    ]);
    final correction = requests[2];
    expect(correction.user, requests.first.user);
    final chat = await clipartMessages(correction, (_) async => 100);
    final repeated = chat[4].parts.whereType<LlamaToolCallContent>().single;
    final result = chat.last.parts.single as LlamaToolResultContent;
    expect(repeated.id, isNot(chat[3].toJson()['tool_call_id']));
    expect(result.id, repeated.id);
    expect(result.name, 'add_pixels');
    expect(chat.last.content, contains('Added 0 pixels'));
    expect(chat.last.content, contains('already lit (#)'));
    expect(chat.last.content, contains('Do not repeat'));
    expect(chat.last.content, contains('finish without a tool call'));
    expect(chat.last.content, contains('unlit (.) pixels'));
    expect(chat.last.content, contains('Current canvas:'));
    expect(chat.last.content, contains('00 #...'));
    expect(requests.last.turn.batches.last.calls.last.result,
        contains('Added 1 pixel.'));
    expect(grid[0].take(3), [true, false, true]);
    expect(trace.last, 'step=4 stop=finish');
  });

  test('progress resets the retry and equivalent strokes cannot loop forever',
      () async {
    grid[0][0] = true;
    final dot = call('add_pixels', [
      [0, 0]
    ]);
    final line = call('add_lines', [
      [0, 0, 2, 0]
    ]);
    final reversed = call('add_lines', [
      [2, 0, 0, 0]
    ]);
    final requests = await draw('a line', [dot, line, reversed, dot]);
    expect(requests, hasLength(4));
    expect(trace, contains('step=1 retry=no_progress'));
    expect(trace, contains('step=3 retry=no_progress'));
    expect(trace.last, 'step=4 stop=no_progress');
    expect(grid[0].take(3), everyElement(isTrue));
    expect(requests.last.turn.batches.last.calls.last.result,
        contains('y=0 x=0..2'));
  });

  test('diagnostics report changes and completion without prompts', () async {
    final add = call('add_pixels', [
      [2, 3]
    ]);
    await draw('private request @private_logo', [add, finish]);
    expect(trace, contains(startsWith('step=1 changed=1 ')));
    expect(trace.last, 'step=2 stop=finish');
    expect(trace.join(), isNot(contains('private')));
  });

  test('a run continues past six calls and stops at finish', () async {
    final requests = await draw('dots', [
      for (var x = 0; x < 32; x++)
        call('add_pixels', [
          [x, 0]
        ]),
      finish,
    ]);
    expect(requests, hasLength(33));
    final chat = await clipartMessages(
        requests.last, (messages) async => messages.length * 550);
    expect(chat.map((m) => m.role.name),
        ['system', 'user', 'assistant', 'tool', 'assistant', 'tool']);
    expect(chat[1].content, requests.first.user);
    expect(chat[3].content, contains('y=0 x=0'));
    expect(chat.last.content, contains('y=0 x=0..31'));
    expect(chat[4].parts.whereType<LlamaToolCallContent>().single.id,
        chat.last.toJson()['tool_call_id']);
    expect(grid[0].take(32), everyElement(isTrue));
    expect(grid[0][32], isFalse);
  });

  test('recent accepted prompts are bounded and a manual edit takes precedence',
      () async {
    for (var i = 0; i < 3; i++) {
      await draw('dot $i', [
        call('add_pixels', [
          [i, 0]
        ]),
        finish
      ]);
      agent.remember(grid);
    }
    final next = (await draw('another', [finish])).single;
    expect(next.recent.map((turn) => turn.user),
        [contains('dot 1'), contains('dot 2')]);
    expect(next.turn.batches, isEmpty);
    // Both earlier turns fit only if the thinking budget is ignored.
    final chat =
        await clipartMessages(next, (messages) async => messages.length * 375);
    expect(chat.map((m) => m.role.name),
        ['system', 'user', 'assistant', 'tool', 'assistant', 'user']);
    expect(chat[1].content, contains('dot 2'));
    expect(chat.last.content, next.user);
    expect(next.user, contains('y=0 x=0..2'));
    grid[10][43] = true;
    final edited = (await draw('another dot', [finish])).single;
    expect(edited.recent, isEmpty);
    expect(edited.user, contains('y=10 x=43'));
  });

  test('object names and lists always use inference, never a built-in design',
      () async {
    for (final text in [
      'Rocket',
      'house',
      'sun left, birds right',
      'heart and sun'
    ]) {
      final request = (await draw(text, [finish])).single;
      expect(request.user, contains(text));
      expect(request.system, ClipartPrompt('point at (3,7)', grid).system);
      for (final instruction in [
        'house',
        'pencil',
        'triangleRight',
        'draw_outline',
        'bounds',
        'plan_drawing'
      ]) {
        expect(request.system, isNot(contains(instruction)));
      }
      expect(request.system, isNot(contains('stamp')));
      expect(request.system, isNot(contains('place_saved')));
      expect(grid.expand((row) => row), everyElement(isFalse));
    }
  });

  test('lines can use all four edges of the wide display', () async {
    final request = ClipartPrompt('A tall building', grid);
    expect(request.system, contains('44x11'));
    expect(request.system, isNot(contains('11x11')));
    expect(request.system, isNot(contains('lying on their side')));
    await draw('outline', [
      call('add_lines', [
        [0, 0, 43, 0],
        [43, 0, 43, 10],
        [43, 10, 0, 10],
        [0, 10, 0, 0]
      ]),
      finish,
    ]);
    final pixels = grid.expand((row) => row).where((on) => on);
    expect(pixels, hasLength(2 * 44 + 2 * 9));
    expect(grid[0][0] && grid[10][43], isTrue);
  });

  test('only model coordinates affect the output for an object', () async {
    final reply = call('add_pixels', [
      [21, 0],
      [20, 4],
      [21, 4],
      [22, 4]
    ]);
    final requests = await draw('Rocket', [reply, finish]);
    expect(requests, hasLength(2));
    expect(requests.last.turn.batches.single.calls.single.result,
        contains('y=0 x=21'));
    expect(grid[5][21], isFalse);
    expect(grid[4].sublist(20, 23), [true, true, true]);
    expect(grid.expand((r) => r).where((p) => p), hasLength(4));
  });
}
