import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/assistant_page.dart';

class ChatApi extends Fake implements Api {
  final requests = <Map>[];
  final responses = <Completer<dynamic>>[];
  String? cancelled;
  @override
  Future<dynamic> request(String method, String path, [Object? body]) {
    expect(path, '/assistant/chat');
    final item = body as Map;
    requests.add(item);
    final response = Completer<dynamic>();
    responses.add(response);
    return response.future;
  }

  @override
  Future<void> cancelChat(String id) async {
    cancelled = id;
  }
}

void main() {
  testWidgets(
      'symptom handoff is an editable draft and is not sent automatically',
      (tester) async {
    final api = ChatApi();
    const draft = "I'm experiencing headache and nausea for 2 days.";
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AssistantPage(api: api, initialDraft: draft),
      ),
    ));
    await tester.pump();

    expect(find.text(draft), findsOneWidget);
    expect(api.requests, isEmpty);
    expect(find.byTooltip('Send message'), findsOneWidget);
  });

  testWidgets('follow-up context excludes patient data and retry/cancel work',
      (tester) async {
    final api = ChatApi();
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: AssistantPage(api: api))));
    Future<void> send(String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
    }

    await send('Hello');
    api.responses[0]
        .complete({'reply': 'Nice to meet you.', 'topic': 'GENERAL'});
    await tester.pumpAndSettle();
    await send('What is my latest measurement?');
    expect(api.requests.last['history'],
        ['User: Hello', 'Assistant [GENERAL]: Nice to meet you.']);
    api.responses[1].complete({'reply': 'private-marker', 'topic': 'HEALTH'});
    await tester.pumpAndSettle();
    await send('And yesterday?');
    expect(api.requests.last['history'].toString(),
        isNot(contains('private-marker')));
    expect(api.requests.last['history'].last, 'Assistant [HEALTH]: ');
    api.responses[2].completeError(const ApiException('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(api.requests.last['history'], api.requests[2]['history']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.cancelled, api.requests.last['requestId']);
    api.responses.last.complete({'reply': 'stale reply', 'topic': 'GENERAL'});
    await tester.pumpAndSettle();
    expect(find.text('stale reply'), findsNothing);
  });

  test('local model failures have distinct user-facing messages', () {
    expect(requestError(503, '/assistant/chat'), contains('Ollama'));
    expect(requestError(502, '/assistant/chat'), contains('usable answer'));
    expect(requestError(504, '/assistant/chat'), contains('too long'));
  });
}
