import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'display_preferences.g.dart';

@riverpod
Uri appStartUri(Ref ref) => Uri.base;

typedef DisplayPreferencesState = ({bool dark, bool chinese});

@Riverpod(keepAlive: true)
class DisplayPreferences extends _$DisplayPreferences {
  @override
  DisplayPreferencesState build() {
    final query = ref.watch(appStartUriProvider).queryParameters;
    return (dark: query['theme'] != 'light', chinese: query['lang'] == 'zh-HK');
  }

  void setDark(bool dark) => state = (dark: dark, chinese: state.chinese);
  void setChinese(bool chinese) => state = (dark: state.dark, chinese: chinese);
}
