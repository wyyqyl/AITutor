class GooglePopup {
  GooglePopup(String appName, Uri handler);

  bool cancelled = false;
  void cancel() => cancelled = true;
  void dispose() {}
}
