import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ai_tutor/core/api/health_contract.dart';

void main() {
  test('health DTOs accept the values defined in the OpenAPI snapshot', () {
    final snapshot = jsonDecode(
      File('../contracts/openapi.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final schemas = snapshot['components']['schemas'] as Map<String, dynamic>;

    for (final (model, status) in [
      ('LiveStatus', HealthStatus.alive),
      ('ReadyStatus', HealthStatus.ready),
    ]) {
      final properties = schemas[model]['properties'] as Map<String, dynamic>;
      expect(properties.keys, ['status']);
      final wire = properties['status']['const'];
      expect(HealthResponse.fromJson({'status': wire}).status, status);
    }
    final properties = schemas['Problem']['properties'] as Map<String, dynamic>;
    final fixture = <String, Object?>{
      'code': properties['code']['const'],
      'message': 'Service is temporarily unavailable.',
      'request_id': 'fixture-request',
    };
    expect(properties.keys.toSet(), fixture.keys.toSet());
    final problem = ApiProblem.fromJson(fixture);
    expect(problem.code, 'SERVICE_NOT_READY');
    expect(problem.requestId, 'fixture-request');
  });

  test('invalid wire responses are rejected', () {
    expect(
      () => HealthResponse.fromJson({'status': 200}),
      throwsFormatException,
    );
    expect(
      () => ApiProblem.fromJson({'message': 'oops'}),
      throwsFormatException,
    );
  });
}
