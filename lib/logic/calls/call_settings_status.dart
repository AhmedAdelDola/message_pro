/// Android grants and saved preferences are separate from workspace access.
class CallSettingsStatus {
  final bool native,
      callLog,
      phone,
      state,
      numbers,
      notifications,
      bannerHigh,
      fullScreen,
      fullScreenConfigurable,
      proximity,
      dnd,
      isDefault,
      transition,
      optedIn,
      measured;
  final String? line;
  CallSettingsStatus(Map data)
    : native = data['native'] == true,
      callLog = data['callLog'] == true,
      phone = data['phone'] == true,
      state = data['state'] == true,
      numbers = data['numbers'] == true,
      notifications = data['notifications'] == true,
      bannerHigh = data['bannerHigh'] == true,
      fullScreen = data['fullScreen'] == true,
      fullScreenConfigurable = data['fullScreenConfigurable'] == true,
      proximity = data['proximity'] == true,
      dnd = data['dnd'] == true,
      isDefault = data['default'] == true,
      transition = data['transition'] == true,
      optedIn = data['optedIn'] == true,
      measured = data['standard'] == true,
      line = data['line'] as String?;
  bool get phoneReady => phone && state;
  bool get advancedReady =>
      native && !transition && isDefault && phoneReady && notifications;
  bool get bannerReady => advancedReady && bannerHigh;
  bool get lockScreenReady => bannerReady && fullScreen;
  bool get standardReady =>
      native &&
      !transition &&
      !isDefault &&
      callLog &&
      phoneReady &&
      optedIn &&
      measured;
}
