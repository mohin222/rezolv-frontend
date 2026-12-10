import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_config.dart';
import 'offline_cache.dart';
import 'user_access.dart';
import '../models/real_station.dart';
import '../models/real_hotel_days.dart';
import '../models/leak_item.dart';
import '../models/peak_date.dart';
import '../models/fire_safety.dart';
import '../models/room_block.dart';

class UnauthorizedException implements Exception {}

/// 403 — the user's role doesn't include this section or station.
class NoAccessException implements Exception {
  final String message;
  NoAccessException([this.message = "You don't have access to this. Ask your admin."]);
  @override
  String toString() => 'NoAccessException: $message';
}

class BookingsException implements Exception {
  final String message;
  BookingsException(this.message);
  @override
  String toString() => message;
}

class ApiRepository {
  Future<Map<String, String>> _headers() async {
    final token = await ApiConfig.getToken();
    return {
      'Authorization': 'Token $token',
      'Content-Type': 'application/json',
    };
  }

  Future<T> _withRetry<T>(Future<T> Function() action, {int maxAttempts = 3}) async {
    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await action();
      } on NoAccessException {
        rethrow; // retrying won't change the user's access
      } on UnauthorizedException {
        rethrow;
      } catch (e) {
        lastError = e;
        if (attempt < maxAttempts) {
          await Future.delayed(Duration(milliseconds: 800 * attempt));
        }
      }
    }
    throw lastError!;
  }

  void _checkUnauthorized(http.Response response) {
    if (response.statusCode == 401) throw UnauthorizedException();
    if (response.statusCode == 403) {
      String? detail;
      try {
        detail = (jsonDecode(response.body) as Map)['detail'] as String?;
      } catch (_) {}
      throw detail == null ? NoAccessException() : NoAccessException(detail);
    }
  }

  Future<Map<String, String>> login(String username, String password) async {
    final response = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/api/login/'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      await userAccess.update((data['access'] as Map?)?.cast<String, dynamic>());
      return {
        'token':    data['token']    ?? '',
        'username': data['username'] ?? '',
        'email':    data['email']    ?? '',
        'phone':    data['phone']    ?? '',
      };
    }
    throw Exception('Login failed (HTTP ${response.statusCode}): ${response.body}');
  }

  Future<Map<String, String>> verifyToken() async {
    final sentToken = await ApiConfig.getToken();
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/api/verify/'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      // Only if the same login is still active — a check that started
      // before a logout must not apply the old user's access.
      if (await ApiConfig.getToken() == sentToken) {
        await userAccess.update((data['access'] as Map?)?.cast<String, dynamic>());
      }
      return {
        'username': data['username'] ?? '',
        'email':    data['email']    ?? '',
        'phone':    data['phone']    ?? '',
      };
    }
    throw UnauthorizedException();
  }

  /// One page (newest first) of the alerts the backend sent in the last
  /// few days — the bell screen's history. Returns (items, hasMore).
  Future<(List<Map<String, dynamic>>, bool)> fetchNotifications({int page = 1}) async {
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/api/notifications/?page=$page'),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 10));
    _checkUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception('Notifications failed (HTTP ${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final results = (data['results'] as List).cast<Map<String, dynamic>>();
    return (results, data['has_more'] == true);
  }

  Future<void> saveFcmToken(String fcmToken) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/api/fcm-token/');
      await http.post(
        uri,
        headers: await _headers(),
        body: jsonEncode({'fcm_token': fcmToken}),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  /// Returns (stations, wasFromCache) — the cache flag describes only this
  /// specific call, never a value left over from some other screen's fetch.
  Future<(List<RealStation>, bool)> fetchAllStations({
    String? fromDate,
    String? toDate,
    String? station,
  }) async {
    try {
      final stationsJson = await _withRetry(() async {
        final now = DateTime.now();
        final defaultDate =
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final from = fromDate ?? defaultDate;
        final to   = toDate   ?? defaultDate;

        final params = <String, String>{
          'from_date': from,
          'to_date':   to,
          if (station != null && station.isNotEmpty) 'station': station,
        };

        final uri = Uri.parse('${ApiConfig.baseUrl}/api/stations/')
            .replace(queryParameters: params);
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 60));
        _checkUnauthorized(response);
        if (response.statusCode != 200) {
          throw Exception('Failed to load stations (status ${response.statusCode})');
        }
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        return (decoded['stations'] as List).cast<Map<String, dynamic>>();
      });
      await OfflineCache.save('stations', stationsJson);
      return (stationsJson.map((json) => RealStation.fromJson(json)).toList(), false);
    } on UnauthorizedException {
      rethrow;
    } catch (e) {
      final cached = await OfflineCache.load('stations');
      if (cached is List) {
        return (cached.cast<Map<String, dynamic>>().map((json) => RealStation.fromJson(json)).toList(), true);
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> fetchAirportCodes() async {
    try {
      final codes = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/airport-codes/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load airport codes');
        return (jsonDecode(response.body) as List).cast<Map<String, dynamic>>();
      });
      await OfflineCache.save('airport_codes', codes);
      return codes;
    } on UnauthorizedException {
      rethrow;
    } catch (e) {
      final cached = await OfflineCache.load('airport_codes');
      if (cached is List) return cached.cast<Map<String, dynamic>>();
      rethrow;
    }
  }

  Future<(List<String>, List<RealHotelDays>)> fetchStationDays(
      String locationCode, {
        String? fromDate,
        String? toDate,
        bool refresh = false, // pull-to-refresh: latest from RICH, not the server cache
      }) async {
    final cacheKey = 'station_days_$locationCode';
    try {
      final decoded = await _withRetry(() async {
        final now = DateTime.now();
        final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final sevenDaysLater = now.add(const Duration(days: 6));
        final sevenStr = '${sevenDaysLater.year}-${sevenDaysLater.month.toString().padLeft(2, '0')}-${sevenDaysLater.day.toString().padLeft(2, '0')}';
        final params = <String, String>{
          'from_date': fromDate ?? todayStr,
          'to_date': toDate ?? sevenStr,
          if (refresh) 'refresh': '1',
        };
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/inventory/$locationCode/')
            .replace(queryParameters: params);
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 60));
        _checkUnauthorized(response);
        if (response.statusCode != 200) {
          throw Exception('Failed to load $locationCode (status ${response.statusCode})');
        }
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, decoded);
      final dates = (decoded['dates'] as List).cast<String>();
      final hotelsJson = (decoded['hotels_by_day'] as List).cast<Map<String, dynamic>>();
      final hotels = hotelsJson.map((h) => RealHotelDays.fromJson(h)).toList();
      return (dates, hotels);
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) {
        final decoded = cached.cast<String, dynamic>();
        final dates = (decoded['dates'] as List).cast<String>();
        final hotelsJson = (decoded['hotels_by_day'] as List).cast<Map<String, dynamic>>();
        final hotels = hotelsJson.map((h) => RealHotelDays.fromJson(h)).toList();
        return (dates, hotels);
      }
      rethrow;
    }
  }

  /// Returns (leaks, wasFromCache) — the cache flag describes only this
  /// specific call, never a value left over from some other screen's fetch.
  Future<(List<LeakItem>, bool)> fetchLeaks({
    required String date,
    String station = '',
    String hotelId = '',
    String hotelName = '',
  }) async {
    try {
      final leaksJson = await _withRetry(() async {
        final params = <String, String>{'date': date};
        if (station.isNotEmpty)   params['station']    = station;
        if (hotelId.isNotEmpty)   params['hotel_id']   = hotelId;
        if (hotelName.isNotEmpty) params['hotel_name'] = hotelName;
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/leaks/')
            .replace(queryParameters: params);
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 60));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load leaks');
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['leaks'] as List).cast<Map<String, dynamic>>();
      });
      await OfflineCache.save('leaks', leaksJson);
      return (leaksJson.map((e) => LeakItem.fromJson(e)).toList(), false);
    } on UnauthorizedException {
      rethrow;
    } catch (e) {
      final cached = await OfflineCache.load('leaks');
      if (cached is List) {
        return (cached.cast<Map<String, dynamic>>().map((e) => LeakItem.fromJson(e)).toList(), true);
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> fetchTransportationStationDetail(String code) async {
    final cacheKey = 'transportation_station_$code';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/transportation/station/$code/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load station detail');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return cached.cast<String, dynamic>();
      return {'code': code, 'vendors': [], 'vehicles': []};
    }
  }

  Future<Map<String, dynamic>> fetchTransportationDashboard() async {
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/transportation/dashboard/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load dashboard');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save('transportation_dashboard', data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load('transportation_dashboard');
      if (cached is Map) return cached.cast<String, dynamic>();
      return {'vehicle_types': {}, 'active_vendors': 0, 'fleet_vehicles': 0, 'active_drivers': 0};
    }
  }

  Future<List<Map<String, dynamic>>> fetchTransportationOverview() async {
    try {
      final stations = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/transportation/overview/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load transportation overview');
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['stations'] as List).cast<Map<String, dynamic>>();
      });
      await OfflineCache.save('transportation_overview', stations);
      return stations;
    } on UnauthorizedException {
      rethrow;
    } catch (e) {
      final cached = await OfflineCache.load('transportation_overview');
      if (cached is List) return cached.cast<Map<String, dynamic>>();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> fetchDashboardSummary(String period, {String? station, String? airline}) async {
    final cacheKey = 'dashboard_summary_${period}_${station ?? 'all'}_${airline ?? 'all'}';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/dashboard/summary/')
            .replace(queryParameters: {
              'period': period,
              if (station != null && station.isNotEmpty) 'station': station,
              if (airline != null && airline.isNotEmpty) 'airline': airline,
            });
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 60));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load dashboard summary');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return cached.cast<String, dynamic>();
      return {'total_available_rooms': 0, 'star_mix': [], 'top_hotels': [], 'from_date': '', 'to_date': ''};
    }
  }

  Future<List<Map<String, dynamic>>> fetchAirlines() async {
    try {
      final airlines = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/airlines/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load airlines');
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        return (decoded['airlines'] as List).cast<Map<String, dynamic>>();
      });
      await OfflineCache.save('airlines', airlines);
      return airlines;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load('airlines');
      if (cached is List) return cached.cast<Map<String, dynamic>>();
      return [];
    }
  }

  Future<Map<String, dynamic>> fetchFlightRiskLatest() async {
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/flight-risk/latest/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load flight risk summary');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save('flight_risk_latest', data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load('flight_risk_latest');
      if (cached is Map) return cached.cast<String, dynamic>();
      return {'uploaded_at': null, 'total_rows': 0, 'tomorrow_count': 0, 'next_5_days_count': 0};
    }
  }

  Future<Map<String, dynamic>> fetchFlightRiskStationDetail(String code) async {
    final cacheKey = 'flight_risk_station_$code';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/flight-risk/station/$code/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load flight risk detail');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return cached.cast<String, dynamic>();
      return {'station': code, 'uploaded_at': null, 'tomorrow': [], 'week': []};
    }
  }

  Future<Map<String, dynamic>?> fetchStationWeather(String code) async {
    final cacheKey = 'station_weather_$code';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/weather/station/$code/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load weather');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return cached.cast<String, dynamic>();
      return null;
    }
  }

  /// Weather for every station in the flight network, grouped by
  /// continent. Cold on the server this can take ~20s (150+ stations
  /// fetched in parallel, then cached server-side for 30 min) — hence the
  /// longer timeout than other calls.
  /// Peak & block dates overlapping [from]..[to] (default: today to a year
  /// ahead), optionally for one station (all-station dates are included).
  /// Fire safety certificates (from RICH) of the hotels at the user's
  /// stations, most urgent first. [station] narrows to one station.
  /// [refresh]: latest from RICH instead of the server's 5-minute cache
  /// (pull-to-refresh), so a certificate just added in RICH shows at once.
  Future<FireSafetyReport> fetchFireSafety({String? station, bool refresh = false}) async {
    final params = <String, String>{
      if (station != null) 'station': station,
      if (refresh) 'refresh': '1',
    };
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/api/fire-safety/').replace(queryParameters: params.isEmpty ? null : params),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 60));
    _checkUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception('Fire safety failed (HTTP ${response.statusCode})');
    }
    return FireSafetyReport.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<List<PeakDate>> fetchPeakDates({String? from, String? to, String? station}) async {
    final params = <String, String>{
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (station != null) 'station': station,
    };
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/api/peak-dates/').replace(queryParameters: params.isEmpty ? null : params),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 30));
    _checkUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception('Peak dates failed (HTTP ${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['results'] as List).cast<Map<String, dynamic>>().map(PeakDate.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> _getResults(String path, Map<String, String> params, String what) async {
    final response = await http.get(
      Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: params.isEmpty ? null : params),
      headers: await _headers(),
    ).timeout(const Duration(seconds: 30));
    _checkUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception('$what failed (HTTP ${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['results'] as List).cast<Map<String, dynamic>>();
  }

  /// Rooms held at hotels (hard / soft blocks, peak arrangements).
  Future<List<RoomBlock>> fetchRoomBlocks({String? from, String? to, String? station}) async {
    final rows = await _getResults('/api/room-blocks/', {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (station != null) 'station': station,
    }, 'Room blocks');
    return rows.map(RoomBlock.fromJson).toList();
  }

  /// Which Lumo features the app may show — set from the admin "Lumo
  /// control" page. Fails closed: if the backend can't be reached, the
  /// Lumo-only buttons stay hidden.
  Future<Map<String, dynamic>> fetchLumoStatus() async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/api/lumo/status/'),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return const {};
      return (jsonDecode(response.body) as Map).cast<String, dynamic>();
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, List<Map<String, dynamic>>>?> fetchWorldWeather() async {
    const cacheKey = 'world_weather';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/weather/world/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 45));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load world weather');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
      await OfflineCache.save(cacheKey, data);
      return _continentsMap(data);
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return _continentsMap(cached.cast<String, dynamic>());
      return null;
    }
  }

  Map<String, List<Map<String, dynamic>>> _continentsMap(Map<String, dynamic> data) {
    final continents = (data['continents'] as Map?)?.cast<String, dynamic>() ?? {};
    return continents.map((key, value) =>
        MapEntry(key, (value as List).cast<Map>().map((e) => e.cast<String, dynamic>()).toList()));
  }

  /// Every flight touching one airport today — both departures and
  /// arrivals, not filtered by risk. Used by the "search any airport" screen.
  Future<Map<String, dynamic>?> fetchAirportFlights(String code) async {
    try {
      return await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/flights/airport/$code/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load airport flights');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// Airlines sir is tracking for the Airlines-at-Risk screen — managed
  /// live from /admin/, never hardcoded in the app.
  Future<List<Map<String, dynamic>>> fetchTrackedAirlines() async {
    try {
      return await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/airlines/tracked/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 30));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load airlines');
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['airlines'] as List? ?? []).cast<Map<String, dynamic>>();
      });
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      return [];
    }
  }

  /// At-risk flights for one airline, across every tracked station —
  /// first load can be slow (checks all stations live), later loads are
  /// fast from the backend's own cache.
  Future<Map<String, dynamic>?> fetchAirlineFlightRisk(String code) async {
    try {
      return await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/flights/airline/$code/risk/');
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 45));
        _checkUnauthorized(response);
        if (response.statusCode != 200) throw Exception('Failed to load airline flight risk');
        return jsonDecode(response.body) as Map<String, dynamic>;
      });
    } on UnauthorizedException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// AI / AIX booking numbers (airline is 'AI' or 'IX'). A failure the
  /// server explains (e.g. Odoo not configured / unreachable) is thrown as
  /// a BookingsException carrying that message; with no connection it falls
  /// back to the last good copy, if there is one.
  Future<Map<String, dynamic>> fetchBookings(String airline, {String? station, String? from, String? to}) async {
    final cacheKey = 'bookings_${airline}_${station ?? 'all'}_${from ?? ''}_${to ?? ''}';
    try {
      final data = await _withRetry(() async {
        final uri = Uri.parse('${ApiConfig.baseUrl}/api/bookings/')
            .replace(queryParameters: {
          'airline': airline,
          if (station != null) 'station': station,
          if (from != null && to != null) ...{'from': from, 'to': to},
        });
        final response = await http.get(uri, headers: await _headers())
            .timeout(const Duration(seconds: 90));
        _checkUnauthorized(response);
        if (response.statusCode != 200) {
          String message = 'Could not load bookings';
          try {
            message = (jsonDecode(response.body) as Map)['detail'] as String? ?? message;
          } catch (_) {}
          throw BookingsException(message);
        }
        return jsonDecode(response.body) as Map<String, dynamic>;
      }, maxAttempts: 1);
      await OfflineCache.save(cacheKey, data);
      return data;
    } on UnauthorizedException {
      rethrow;
    } on BookingsException {
      rethrow;
    } catch (_) {
      final cached = await OfflineCache.load(cacheKey);
      if (cached is Map) return cached.cast<String, dynamic>();
      rethrow;
    }
  }
}