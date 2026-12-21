import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class IdentityFailure implements Exception {
  const IdentityFailure(this.code);
  final String code;
}

const anonymousRequest = 'anonymous';
const uploadRequest = 'upload';
const practiceDraftRequest = 'practiceDraft';
const tutorReplyRequest = 'tutorReply';

class ApiTransport {
  ApiTransport(Uri origin, Future<String?> Function() token)
    : dio = Dio(
        BaseOptions(
          baseUrl: origin.replace(path: '/api/v1/').toString(),
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
          followRedirects: false,
          headers: {if (kIsWeb) 'X-Device-Web': '1'},
        ),
      ) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          try {
            if (request.extra[uploadRequest] == true) {
              request.sendTimeout = const Duration(seconds: 50);
              request.receiveTimeout = const Duration(seconds: 50);
            }
            if (request.extra[practiceDraftRequest] == true) {
              request.receiveTimeout = const Duration(seconds: 57);
            }
            if (request.extra[tutorReplyRequest] == true) {
              request.receiveTimeout = const Duration(seconds: 26);
            }
            if (request.extra[anonymousRequest] != true &&
                request.headers['Authorization'] == null) {
              final generation = _generation;
              final idToken = await token();
              if (idToken == null || generation != _generation) {
                throw const IdentityFailure('AUTH_REQUIRED');
              }
              request.headers['Authorization'] = 'Bearer $idToken';
              if (_workspaceGrant case final grant?) {
                request.headers['X-Workspace-Unlock'] = grant;
              }
            }
            handler.next(request);
          } on Object catch (error) {
            handler.reject(DioException(requestOptions: request, error: error));
          }
        },
      ),
    );
  }

  final Dio dio;
  final _writes = <String, String>{};
  String? _workspaceGrant;
  int _generation = 0;

  bool get workspaceUnlocked => _workspaceGrant != null;

  void setWorkspaceGrant(String? token) {
    _workspaceGrant = token;
    clear();
  }

  void clear() {
    _generation++;
    _writes.clear();
  }

  void close() => dio.close(force: true);

  Future<T> read<T>(Future<T> Function() request) async {
    final generation = _generation;
    try {
      final result = await request();
      if (generation != _generation) {
        throw const IdentityFailure('AUTH_REQUIRED');
      }
      return result;
    } on DioException catch (failure) {
      if (generation != _generation) {
        throw const IdentityFailure('AUTH_REQUIRED');
      }
      if (failure.error case final IdentityFailure auth) throw auth;
      final data = failure.response?.data;
      final value = data is List<int> ? _decodeError(data) : data;
      throw IdentityFailure(switch (value) {
        {'code': final String code} => code,
        _ => 'IDENTITY_UNAVAILABLE',
      });
    }
  }

  Future<T> write<T>(
    String operation,
    Future<T> Function(String) request, {
    Object? body,
    Set<String> retryableCodes = const {},
  }) async {
    final digest = sha256.convert(utf8.encode(jsonEncode(body)));
    final fingerprint = '$operation:$digest';
    final key = _writes.putIfAbsent(fingerprint, newRequestKey);
    try {
      final result = await read(() => request(key));
      if (_writes[fingerprint] == key) _writes.remove(fingerprint);
      return result;
    } on IdentityFailure catch (failure) {
      if (failure.code != 'IDENTITY_UNAVAILABLE' &&
          !retryableCodes.contains(failure.code) &&
          _writes[fingerprint] == key) {
        _writes.remove(fingerprint);
      }
      rethrow;
    }
  }

  static Object? _decodeError(List<int> data) {
    try {
      return jsonDecode(utf8.decode(data));
    } on FormatException {
      return null;
    }
  }
}

String newRequestKey() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
