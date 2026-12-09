import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Public FlutterFire app settings. Server credentials are configured separately.
class ServiceConfig {
  const ServiceConfig._(
    this.firebase,
    this.api,
    this.googleWebClient,
    this.webPushKey,
  );

  final FirebaseOptions firebase;
  final Uri api;
  final String? googleWebClient;
  final String? webPushKey;

  static Future<ServiceConfig> load() async {
    final String asset;
    try {
      asset = await rootBundle.loadString('assets/firebase.json');
    } on FlutterError {
      throw const FormatException('Export the app Firebase configuration.');
    }
    return ServiceConfig.fromJson(
      jsonDecode(asset),
      platform: defaultTargetPlatform,
      webUri: kIsWeb ? Uri.base : null,
    );
  }

  factory ServiceConfig.fromJson(
    Object? document, {
    required TargetPlatform platform,
    Uri? webUri,
  }) {
    const invalid = FormatException(
      'The Firebase client configuration is incomplete.',
    );
    if (document is! Map<String, dynamic>) throw invalid;
    final target = switch ((webUri, platform)) {
      (Uri(), _) => 'web',
      (_, TargetPlatform.android) => 'android',
      (_, TargetPlatform.iOS) => 'ios',
      _ => throw const FormatException(
        'This Firebase platform is unavailable.',
      ),
    };
    final selected = document[target];
    if (selected is! Map<String, dynamic>) throw invalid;
    final project = _requiredString(document['projectId']);
    final sender = _requiredString(document['messagingSenderId']);
    final appId = _requiredString(selected['appId']);
    if (project.startsWith('demo-') ||
        !appId.startsWith('1:$sender:$target:')) {
      throw invalid;
    }

    return ServiceConfig._(
      FirebaseOptions(
        projectId: project,
        messagingSenderId: sender,
        authDomain: _requiredString(document['authDomain']),
        appId: appId,
        apiKey: _requiredString(selected['apiKey']),
        iosBundleId: target == 'ios' ? 'bid.stephen.aitutor' : null,
        iosClientId: _optionalString(selected['clientId']),
      ),
      _apiOrigin(
        webUri?.origin ??
            _optionalString(document['apiOrigin']) ??
            'http://localhost:8780',
      ),
      _optionalString(document['googleWebClientId']),
      _optionalString(document['webPushKey']),
    );
  }

  static String? _optionalString(Object? value) => switch (value) {
    null => null,
    String value when value.trim().isNotEmpty => value,
    _ => throw const FormatException(
      'The Firebase client configuration is incomplete.',
    ),
  };

  static String _requiredString(Object? value) =>
      _optionalString(value) ??
      (throw const FormatException(
        'The Firebase client configuration is incomplete.',
      ));

  static Uri _apiOrigin(String origin) {
    final uri = Uri.tryParse(origin);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                (const ['localhost', '127.0.0.1', '::1'].contains(uri.host) ||
                    _privateIpv4(uri.host)))) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Use an HTTPS origin, localhost, or a private IPv4 address.',
      );
    }
    return uri;
  }

  static bool _privateIpv4(String host) {
    try {
      final address = Uri.parseIPv4Address(host);
      final [first, second, _, _] = address;
      return host == address.join('.') &&
          (first == 10 ||
              (first == 172 && second >= 16 && second <= 31) ||
              (first == 192 && second == 168));
    } on FormatException {
      return false;
    }
  }
}
