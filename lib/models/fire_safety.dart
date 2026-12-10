import 'package:flutter/material.dart';

/// Certificate status keys — must match the backend's rich_sync/fire_safety.py.
class FireStatus {
  static const expired = 'expired';
  static const expiring = 'expiring';
  static const renew = 'renew';
  static const valid = 'valid';
  static const missing = 'missing';

  /// Most urgent first.
  static const all = [expired, expiring, renew, valid, missing];

  static Color color(String status) {
    switch (status) {
      case expired:
        return const Color(0xFFC62828);
      case expiring:
        return const Color(0xFFE65100);
      case renew:
        return const Color(0xFFB08A2E);
      case valid:
        return const Color(0xFF1B7A3D);
      default:
        return const Color(0xFF5F6B76); // dark enough to read on white
    }
  }

  static IconData icon(String status) {
    switch (status) {
      case expired:
        return Icons.error_rounded;
      case expiring:
        return Icons.warning_amber_rounded;
      case renew:
        return Icons.schedule_rounded;
      case valid:
        return Icons.verified_rounded;
      default:
        return Icons.help_outline_rounded;
    }
  }

  static const _labels = {
    expired: 'Expired',
    expiring: 'Expiring soon',
    renew: 'Renew soon',
    valid: 'Valid',
    missing: 'Not added',
  };

  static String label(String status) => _labels[status] ?? 'Not added';
}

/// One hotel's fire safety certificate, as entered in RICH.
class FireCertificate {
  final String status;
  final String statusLabel;
  final bool hasCertificate;
  final DateTime? expiry;
  final int? daysLeft;
  final String? license;

  const FireCertificate({
    required this.status,
    required this.statusLabel,
    required this.hasCertificate,
    this.expiry,
    this.daysLeft,
    this.license,
  });

  factory FireCertificate.fromJson(Map<String, dynamic> json) {
    final status = json['status'] as String? ?? FireStatus.missing;
    return FireCertificate(
      status: status,
      statusLabel: json['status_label'] as String? ?? FireStatus.label(status),
      hasCertificate: json['has_certificate'] == true,
      expiry: DateTime.tryParse(json['expiry'] as String? ?? ''),
      daysLeft: json['days_left'] as int?,
      license: json['license'] as String?,
    );
  }

  Color get color => FireStatus.color(status);
  IconData get icon => FireStatus.icon(status);

  /// Short text for a chip: "Expired 5d ago", "12 days left", "Valid", "Not added".
  String get shortText {
    final d = daysLeft;
    if (d == null) return 'Not added';
    if (d < 0) return 'Expired ${-d}d ago';
    if (d == 0) return 'Expires today';
    if (d == 1) return '1 day left';
    if (status == FireStatus.valid) return 'Valid';
    return '$d days left';
  }

  /// Longer sentence for detail views.
  String get longText {
    final d = daysLeft;
    if (d == null) {
      return hasCertificate ? 'Certificate marked, but no expiry date in RICH' : 'No certificate added in RICH';
    }
    if (d < 0) return 'Expired ${-d} day${d == -1 ? '' : 's'} ago';
    if (d == 0) return 'Expires today';
    return 'Expires in $d day${d == 1 ? '' : 's'}';
  }
}

class FireSafetyHotel {
  final int hotelId;
  final String hotelName;
  final String city;
  final List<String> stations;
  final String? starCategory;
  final FireCertificate certificate;

  const FireSafetyHotel({
    required this.hotelId,
    required this.hotelName,
    required this.city,
    required this.stations,
    required this.certificate,
    this.starCategory,
  });

  factory FireSafetyHotel.fromJson(Map<String, dynamic> json) => FireSafetyHotel(
        hotelId: json['hotel_id'] as int? ?? 0,
        hotelName: json['hotel_name'] as String? ?? 'Unknown hotel',
        city: json['city'] as String? ?? '',
        stations: ((json['stations'] as List?) ?? const []).cast<String>(),
        starCategory: json['star_category'] as String?,
        certificate: FireCertificate.fromJson(json),
      );

  int get stars => int.tryParse(starCategory ?? '') ?? 0;
}

/// Counts per status, for the whole network or one station.
class FireCounts {
  final Map<String, int> byStatus;
  final int total;
  const FireCounts(this.byStatus, this.total);

  factory FireCounts.fromJson(Map<String, dynamic> json) => FireCounts(
        {for (final s in FireStatus.all) s: json[s] as int? ?? 0},
        json['total'] as int? ?? 0,
      );

  int of(String status) => byStatus[status] ?? 0;

  /// Needs action: expired + expiring soon.
  int get attention => of(FireStatus.expired) + of(FireStatus.expiring);
}

class FireStationCounts {
  final String code;
  final String city;
  final FireCounts counts;
  const FireStationCounts(this.code, this.city, this.counts);

  factory FireStationCounts.fromJson(Map<String, dynamic> json) => FireStationCounts(
        json['code'] as String? ?? '',
        json['city'] as String? ?? '',
        FireCounts.fromJson(json),
      );
}

class FireSafetyReport {
  final DateTime today;
  final int urgentDays;
  final int upcomingDays;
  final FireCounts totals;
  final List<FireStationCounts> stations;
  final List<FireSafetyHotel> hotels;

  const FireSafetyReport({
    required this.today,
    required this.urgentDays,
    required this.upcomingDays,
    required this.totals,
    required this.stations,
    required this.hotels,
  });

  factory FireSafetyReport.fromJson(Map<String, dynamic> json) {
    final settings = (json['settings'] as Map<String, dynamic>?) ?? const {};
    return FireSafetyReport(
      today: DateTime.tryParse(json['today'] as String? ?? '') ?? DateTime.now(),
      urgentDays: settings['urgent_days'] as int? ?? 30,
      upcomingDays: settings['upcoming_days'] as int? ?? 90,
      totals: FireCounts.fromJson((json['totals'] as Map<String, dynamic>?) ?? const {}),
      stations: ((json['stations'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(FireStationCounts.fromJson)
          .toList(),
      hotels: ((json['hotels'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .map(FireSafetyHotel.fromJson)
          .toList(),
    );
  }

  /// Hotels whose certificate expires on [day].
  List<FireSafetyHotel> expiringOn(DateTime day) => hotels.where((h) {
        final e = h.certificate.expiry;
        return e != null && e.year == day.year && e.month == day.month && e.day == day.day;
      }).toList();
}
