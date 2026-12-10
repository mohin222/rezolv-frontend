import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App sections — must match the keys in the backend's features.py.
class Feature {
  static const inventory = 'inventory';
  static const leaks = 'leaks';
  static const dashboard = 'dashboard';
  static const transport = 'transport';
  static const flightRisk = 'flight_risk';
  static const airlineRisk = 'airline_risk';
  static const weather = 'weather';
  static const peakDates = 'peak_dates';
  static const fireSafety = 'fire_safety';
  static const notifications = 'notifications';
}

/// What the logged-in user may see, as decided by the backend (admin →
/// Roles / Users). The backend also enforces it on every API — this only
/// hides screens the user can't open, so the app stays tidy.
class UserAccess extends ChangeNotifier {
  static const _prefsKey = 'user_access';

  /// Null = full access. Used before the first login answer and when the
  /// server is older than role-based access (it sends no 'access').
  Set<String>? _features;
  List<String> roles = const [];
  bool isAdmin = false;
  bool allStations = true;
  List<String> stations = const [];

  /// Changes whenever sections, groups or stations change.
  String get signature =>
      '${_features == null ? '*' : (_features!.toList()..sort()).join(',')}|${roles.join(',')}|$allStations|${stations.join(',')}';

  bool can(String feature) => _features == null || _features!.contains(feature);

  /// True when the user may open nothing at all (no role given yet).
  bool get hasNoAccess => _features != null && _features!.isEmpty;

  String get rolesLabel => isAdmin ? 'Admin' : (roles.isEmpty ? 'No group' : roles.join(', '));

  String get stationsLabel => allStations ? 'All stations' : (stations.isEmpty ? 'None' : stations.join(', '));

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    _apply(raw == null ? null : jsonDecode(raw) as Map<String, dynamic>?);
  }

  /// From the 'access' object in the login / verify answer.
  Future<void> update(Map<String, dynamic>? access) async {
    _apply(access);
    final prefs = await SharedPreferences.getInstance();
    if (access == null) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setString(_prefsKey, jsonEncode(access));
    }
  }

  Future<void> clear() => update(null);

  void _apply(Map<String, dynamic>? access) {
    if (access == null) {
      _features = null;
      roles = const [];
      isAdmin = false;
      allStations = true;
      stations = const [];
    } else {
      _features = ((access['features'] as List?) ?? const []).cast<String>().toSet();
      roles = ((access['roles'] as List?) ?? const []).cast<String>();
      isAdmin = access['is_admin'] == true;
      allStations = access['all_stations'] != false;
      stations = ((access['stations'] as List?) ?? const []).cast<String>();
    }
    notifyListeners();
  }
}

final userAccess = UserAccess();
