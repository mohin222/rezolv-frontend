import 'dart:async';
import 'package:flutter/material.dart';
import '../data/api_repository.dart';
import '../data/user_access.dart';
import '../utils/weather_icon.dart';

/// Just the icon + temperature, no pill of its own — meant to sit inside
/// another chip (the "Tmr · Week" flight-risk pill) rather than as its own
/// separate element on the station card. Renders nothing while loading or
/// if weather isn't available, so it never leaves a gap in the parent chip.
class WeatherInline extends StatefulWidget {
  final String stationCode;
  final Color color;
  // True when shown on its own (no flight chip to sit in): draws its own
  // pill, with no leading divider, and nothing at all until weather loads.
  final bool standalone;
  const WeatherInline({super.key, required this.stationCode, required this.color, this.standalone = false});

  @override
  State<WeatherInline> createState() => _WeatherInlineState();
}

class _WeatherInlineState extends State<WeatherInline> {
  static const _refreshInterval = Duration(seconds: 60);

  Map<String, dynamic>? _data;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => _load());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!userAccess.can(Feature.weather)) return; // no Weather section
    final data = await ApiRepository().fetchStationWeather(widget.stationCode);
    if (!mounted) return;
    setState(() => _data = data);
  }

  @override
  Widget build(BuildContext context) {
    final current = (_data?['current'] as Map?)?.cast<String, dynamic>();
    if (current == null) return const SizedBox.shrink();

    final tempC = current['temp_c'];
    final condition = (current['condition'] as String?) ?? 'Clear';
    final sky = current['sky'] as String?;

    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      if (!widget.standalone)
        Container(width: 1, height: 10, color: widget.color.withOpacity(0.35), margin: const EdgeInsets.symmetric(horizontal: 6)),
      Icon(weatherConditionIcon(condition, sky), size: 10, color: widget.color),
      const SizedBox(width: 3),
      Text(
        tempC != null ? '$tempC°C' : '—',
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: widget.color),
      ),
    ]);
    if (!widget.standalone) return row;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: widget.color.withOpacity(0.15), borderRadius: BorderRadius.circular(16)),
        child: row,
      ),
    );
  }
}
