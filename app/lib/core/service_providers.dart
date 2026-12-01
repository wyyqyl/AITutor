import 'package:ai_tutor/core/api/api_transport.dart';
import 'package:ai_tutor/features/auth/data/services/firebase_identity_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'service_config.dart';

part 'service_providers.g.dart';

@Riverpod(keepAlive: true)
Future<ServiceConfig> serviceConfig(Ref ref) async {
  try {
    return await ServiceConfig.load();
  } on FormatException {
    throw const IdentityFailure('SERVICE_CONFIGURATION_REQUIRED');
  }
}

@Riverpod(keepAlive: true)
Future<IdentityCredentials> identityCredentials(Ref ref) async {
  final credentials = FirebaseIdentityService(
    await ref.watch(serviceConfigProvider.future),
  );
  ref.onDispose(credentials.dispose);
  return credentials;
}

@Riverpod(keepAlive: true)
Future<ApiTransport> apiTransport(Ref ref) async {
  final config = ref.watch(serviceConfigProvider.future);
  final credentials = ref.watch(identityCredentialsProvider.future);
  final transport = ApiTransport((await config).api, (await credentials).token);
  ref.onDispose(transport.close);
  return transport;
}
