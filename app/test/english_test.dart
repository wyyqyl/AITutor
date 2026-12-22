import 'dart:async';
import 'dart:typed_data';

import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/core/session/identity_session.dart';
import 'package:ai_tutor/features/tasks/data/models/task_models.dart';
import 'package:ai_tutor/features/tasks/data/repositories/task_repository.dart';
import 'package:ai_tutor/features/tasks/data/services/task_api.dart';
import 'package:ai_tutor/features/tasks/presentation/view_models/english_view_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _turn = EnglishTurn(
  promptId: 'prompt',
  revision: 4,
  position: 1,
  total: 3,
  stage: 'ready',
  modality: 'sentence',
  context: 'write',
  prompt: 'Write about your journey.',
);

class _Rounds implements TaskRepository {
  final pending = Completer<EnglishTurn>();
  int submitted = 0;
  @override
  Future<EnglishTurn> english(
    String child,
    String assignment,
    EnglishAction body,
  ) async {
    if (body.action == 'open') return _turn;
    submitted++;
    expect(body.revision, 4);
    expect(body.promptId, 'prompt');
    return pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'Passage audio sends the playback settings with the opaque prompt',
    () async {
      final transport = ApiTransport(
        Uri.parse('https://family.invalid'),
        () async => 'fixture',
      );
      addTearDown(transport.close);
      final repo = ApiTaskRepository(transport, TaskApi(transport.dio));
      transport.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(
              options.uri.path,
              '/api/v1/children/child/tasks/a/english/prompt/audio',
            );
            expect(options.uri.queryParameters, {
              'voice': 'uk',
              'readings': '3',
              'rate': '0.6',
            });
            expect(options.headers['Idempotency-Key'], isNotEmpty);
            handler.resolve(
              Response(
                requestOptions: options,
                data: Uint8List(44),
                statusCode: 200,
              ),
            );
          },
        ),
      );
      expect(
        await repo.englishAudio(
          'child',
          'a',
          'prompt',
          voice: 'uk',
          readings: 3,
          rate: 0.6,
        ),
        hasLength(44),
      );
    },
  );
  test(
    'a lost reply reuses the submission key and retains the untrimmed answer',
    () async {
      final transport = ApiTransport(
        Uri.parse('https://family.invalid'),
        () async => 'fixture',
      );
      addTearDown(transport.close);
      final repo = ApiTaskRepository(transport, TaskApi(transport.dio));
      final requests = <RequestOptions>[];
      transport.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if (requests.length == 1) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.receiveTimeout,
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                data: _turn.toJson(),
                statusCode: 200,
              ),
            );
          },
        ),
      );
      const body = EnglishAction(
        action: 'submit',
        promptId: 'prompt',
        revision: 4,
        response: ' We go home ',
      );
      await expectLater(
        repo.english('child', 'a', body),
        throwsA(isA<IdentityFailure>()),
      );
      expect(await repo.english('child', 'a', body), _turn);
      expect(requests.last.uri.path, '/api/v1/children/child/tasks/a/english');
      expect(requests.last.data, body.toJson());
      expect(requests.first.headers['Idempotency-Key'], isNotNull);
      expect(
        requests.last.headers['Idempotency-Key'],
        requests.first.headers['Idempotency-Key'],
      );
      expect(requests.last.data.containsKey('target'), isFalse);
    },
  );

  test('pending submissions block double taps and an identity switch invalidates late feedback', () async {
    final session = IdentitySession(() async => throw StateError('unused'))
      ..signedIn((isParent: false, childId: 'child'));
    addTearDown(session.dispose);
    final repo = _Rounds();
    final container = ProviderContainer.test(
      overrides: [taskRepositoryProvider.overrideWith((_) async => repo)],
    );
    final provider = englishRoundProvider(session, 'child', 'a');
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    expect((await container.read(provider.future)).turn, _turn);
    final model = container.read(provider.notifier);
    final first = model.send('submit', response: 'We go home.');
    expect(await model.send('submit', response: 'Duplicate'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(repo.submitted, 1);
    session.signedIn((isParent: false, childId: 'sibling'));
    repo.pending.complete(_turn.copyWith(target: 'Private', stage: 'feedback'));
    expect(await first, isFalse);
    expect(container.read(provider).value!.turn.target, isNull);
  });
}
