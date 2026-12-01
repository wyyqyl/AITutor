enum HealthStatus { alive, ready }

final class HealthResponse {
  const HealthResponse(this.status);

  factory HealthResponse.fromJson(Map<String, Object?> json) => switch (json) {
    {'status': 'alive'} => const HealthResponse(HealthStatus.alive),
    {'status': 'ready'} => const HealthResponse(HealthStatus.ready),
    _ => throw const FormatException('Invalid health status'),
  };

  final HealthStatus status;
}

final class ApiProblem {
  const ApiProblem(this.code, this.message, this.requestId);

  factory ApiProblem.fromJson(Map<String, Object?> json) => switch (json) {
    {
      'code': final String code,
      'message': final String message,
      'request_id': final String requestId,
    } =>
      ApiProblem(code, message, requestId),
    _ => throw const FormatException('Invalid error response'),
  };

  final String code;
  final String message;
  final String requestId;
}
