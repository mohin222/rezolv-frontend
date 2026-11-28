import 'package:flutter/material.dart';
import '../data/api_config.dart';
import '../screens/login_screen.dart';

/// Logs the user out: shows the login screen first, then forgets the saved
/// login. In this order on purpose — clearing first resets the user's
/// access, which changes the bottom tabs and closes the screen that pressed
/// "Logout" before it could open the login screen (app stuck on Dashboard).
Future<void> logOut(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  navigator.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (route) => false,
  );
  await ApiConfig.clearToken();
}
