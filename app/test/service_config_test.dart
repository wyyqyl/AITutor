import 'package:ai_tutor/core/service_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const settings = {
  'projectId': 'synthetic-tutor',
  'messagingSenderId': '123',
  'authDomain': 'synthetic-tutor.firebaseapp.com',
  'web': {'appId': '1:123:web:abc', 'apiKey': 'synthetic-web-key'},
  'android': {'appId': '1:123:android:abc', 'apiKey': 'synthetic-android-key'},
  'ios': {
    'appId': '1:123:ios:abc',
    'apiKey': 'synthetic-ios-key',
    'clientId': 'synthetic-ios-client',
  },
  'googleWebClientId': 'synthetic-web-client',
};

void main() {
  test('native apps default to localhost and select their own identity', () {
    final android = ServiceConfig.fromJson(
      settings,
      platform: TargetPlatform.android,
    );
    expect(android.api, Uri.parse('http://localhost:8780'));
    expect(android.firebase.appId, '1:123:android:abc');
    expect(android.googleWebClient, 'synthetic-web-client');

    final ios = ServiceConfig.fromJson({
      ...settings,
      'apiOrigin': 'https://tutor.example',
    }, platform: TargetPlatform.iOS);
    expect(ios.api, Uri.parse('https://tutor.example'));
    expect(ios.firebase.appId, '1:123:ios:abc');
    expect(ios.firebase.iosClientId, 'synthetic-ios-client');
    expect(ios.firebase.iosBundleId, 'bid.stephen.aitutor');
  });

  test('web shares the page origin on localhost, a LAN, and production', () {
    for (final origin in [
      'http://localhost:8780',
      'http://192.168.2.3:8781',
      'https://tutor.example',
    ]) {
      final web = ServiceConfig.fromJson(
        {...settings, 'apiOrigin': 'https://other.example'},
        platform: TargetPlatform.android,
        webUri: Uri.parse('$origin/#/home'),
      );
      expect(web.api, Uri.parse(origin));
      expect(web.firebase.appId, '1:123:web:abc');
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test('$platform accepts private IPv4 servers over HTTP', () {
      for (final host in [
        '10.0.0.2',
        '172.16.0.2',
        '172.31.0.2',
        '192.168.2.3',
      ]) {
        final origin = 'http://$host:8781';
        final config = ServiceConfig.fromJson({
          ...settings,
          'apiOrigin': origin,
        }, platform: platform);
        expect(config.api, Uri.parse(origin));
      }
    });
  }

  test('native apps reject insecure or ambiguous API origins', () {
    for (final origin in [
      'http://tutor.example',
      'http://010.0.0.2',
      'http://172.15.0.2',
      'http://172.32.0.2',
      'http://192.168.2.999',
      'http://192.168.2.3/api/',
      'https://tutor.example/api/',
      'https://user@tutor.example',
      'https://tutor.example?override=true',
    ]) {
      expect(
        () => ServiceConfig.fromJson({
          ...settings,
          'apiOrigin': origin,
        }, platform: TargetPlatform.android),
        throwsFormatException,
      );
    }
  });

  test('a mismatched Firebase app is rejected', () {
    expect(
      () => ServiceConfig.fromJson({
        ...settings,
        'android': settings['ios'],
      }, platform: TargetPlatform.android),
      throwsFormatException,
    );
  });
}
