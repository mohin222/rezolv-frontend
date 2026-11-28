import 'package:flutter/material.dart';
import '../data/user_access.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/real_station.dart';
import '../screens/transportation_station_detail_screen.dart';
import '../screens/flight_risk_detail_screen.dart';
import 'package:provider/provider.dart';
import '../services/peak_dates_store.dart';
import 'peak_date_sheet.dart';
import '../screens/station_peak_screen.dart';
import 'weather_inline.dart';

class RealStationCard extends StatefulWidget {
  final RealStation station;
  const RealStationCard({super.key, required this.station});

  @override
  State<RealStationCard> createState() => _RealStationCardState();
}

class _RealStationCardState extends State<RealStationCard> {
  static const _gold    = Color(0xFFC1791C);
  static const _darkRed = Color(0xFFC62828);
  static const _navy    = Color(0xFF0D2B4E);

  int _starMixMode = 0; // 0=Both, 1=CM, 2=Manual

  Color get _gapColor => widget.station.gapRooms == 0 ? Colors.green : _darkRed;

  List<RealStarBucket> _computeStarMix(String sourceFilter) {
    final filtered = widget.station.hotels.where((h) {
      final src = (h.hotelSource ?? '').toLowerCase();
      if (sourceFilter == 'channel_manager') return src == 'channel_manager';
      return src == 'extranet';
    }).toList();
    final map = <int, _StarAcc>{};
    for (final h in filtered) {
      final star = _parseStar(h.starCategory);
      map.putIfAbsent(star, () => _StarAcc());
      map[star]!.rooms += h.availableRooms;
      map[star]!.hotels += 1;
    }
    return [5, 4, 3, 1].map((s) {
      final acc = map[s];
      return RealStarBucket(stars: s, rooms: acc?.rooms ?? 0, hotelCount: acc?.hotels ?? 0);
    }).toList();
  }

  int _parseStar(String? cat) {
    if (cat == null) return 3;
    final c = cat.trim();
    if (c.startsWith('5')) return 5;
    if (c.startsWith('4')) return 4;
    if (c.startsWith('3')) return 3;
    if (c.startsWith('1')) return 1;
    return 3;
  }

  /// Nearest peak / block date for this station within the next
  /// PeakDatesStore.cardWindowDays (entered in admin). Nothing if none.
  Widget _peakChip(BuildContext context) {
    if (!context.watch<UserAccess>().can(Feature.peakDates)) return const SizedBox.shrink();
    final store = context.watch<PeakDatesStore>();
    final peaks = store.upcomingFor(widget.station.code);
    final blocks = store.blocksFor(widget.station.code);
    if (peaks.isEmpty && blocks.isEmpty) return const SizedBox.shrink();
    final hasPeak = peaks.isNotEmpty;
    final p = hasPeak ? peaks.first : null;
    final color = p?.color ?? blocks.first.color;
    final String label;
    if (p != null) {
      label = '${p.isBlock ? 'Block' : 'Peak'} ${p.ongoing ? 'now' : peakRange(p)}';
    } else {
      final first = blocks.map((b) => b.start).reduce((a, b) => a.isBefore(b) ? a : b);
      final last = blocks.map((b) => b.end).reduce((a, b) => a.isAfter(b) ? a : b);
      label = 'Rooms held ${dateRange(first, last)}';
    }
    return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => StationPeakScreen(
            stationCode: widget.station.code,
            stationCity: widget.station.cityLabel,
            peaks: store.allPeaksFor(widget.station.code),
            blocks: store.allBlocksFor(widget.station.code),
          ),
        )),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(p == null ? Icons.hotel_rounded : p.isBlock ? Icons.block_rounded : Icons.local_fire_department_rounded, size: 11, color: color),
              const SizedBox(width: 3),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: color))),
              if (hasPeak && peaks.length > 1) ...[
                const SizedBox(width: 3),
                Text('+${peaks.length - 1}', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: color.withOpacity(0.8))),
              ],
              Icon(Icons.chevron_right, size: 13, color: color),
            ]),
          ),
        ),
    );
  }

  int get _hotelsWithRooms =>
      (widget.station.hotelCount - widget.station.soldOutCount).clamp(0, widget.station.hotelCount);

  Color get _withRoomsColor {
    if (widget.station.hotelCount == 0 || _hotelsWithRooms == 0) return _darkRed;
    return _hotelsWithRooms == widget.station.hotelCount ? Colors.green.shade700 : Colors.orange.shade800;
  }

  @override
  Widget build(BuildContext context) {
    final theme       = Theme.of(context);
    final isDark      = theme.brightness == Brightness.dark;
    final cardBg      = theme.cardColor;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = theme.colorScheme.onSurface.withOpacity(0.55);
    final dividerColor  = isDark ? Colors.grey.shade800 : Colors.grey.shade200;
    final chipBg        = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF2F4F7);
    final chipBgEmpty   = isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF9F9F9);

    final starBuckets = _starMixMode == 0
        ? [5, 4, 3, 1].map((star) {
      final b = widget.station.starMix.where((s) => s.stars == star).firstOrNull;
      return RealStarBucket(stars: star, rooms: b?.rooms ?? 0, hotelCount: b?.hotelCount ?? 0);
    }).toList()
        : _starMixMode == 1
        ? _computeStarMix('channel_manager')
        : _computeStarMix('extranet');

    final split = widget.station.cmManualSplit;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.2 : 0.05), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // Station code + SO badge
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(widget.station.code, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(width: 6),
              Flexible(child: _peakChip(context)),
            ]),
            Text(widget.station.cityLabel, style: TextStyle(fontSize: 10.5, color: textSecondary)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: widget.station.soldOutCount > 0 ? const Color(0xFFFCE4E4) : const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle, size: 6, color: widget.station.soldOutCount > 0 ? _darkRed : Colors.green),
                const SizedBox(width: 4),
                Text('${widget.station.soldOutCount} SO',
                    style: TextStyle(fontSize: 9.5, color: widget.station.soldOutCount > 0 ? _darkRed : Colors.black87)),
              ]),
            ),
            if (widget.station.flightRiskTomorrow != null || widget.station.flightRiskNext5Days != null) ...[
              const SizedBox(height: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => FlightRiskDetailScreen(
                    stationCode: widget.station.code,
                    stationCity: widget.station.cityLabel,
                  ),
                )),
                // Padding beyond the chip's own visible bounds so the tap
                // target is bigger than what's drawn — easier to hit without
                // needing to land exactly on the small chip itself.
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(color: _gold.withOpacity(0.15), borderRadius: BorderRadius.circular(16)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.flight_takeoff, size: 10, color: _gold),
                      const SizedBox(width: 4),
                      Text(
                        'Tmr ${widget.station.flightRiskTomorrow ?? 0}',
                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _gold),
                      ),
                      WeatherInline(stationCode: widget.station.code, color: _gold),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, size: 14, color: _gold),
                    ]),
                  ),
                ),
              ),
            ] else ...[
              // No flight-risk data (Lumo off or not fetched today) — the
              // weather comes from aviationweather.gov, so still show it.
              WeatherInline(stationCode: widget.station.code, color: _gold, standalone: true),
            ],
          ]),
        ]),

        const SizedBox(height: 10),

        // Gauge + Stats
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(
            width: 56, height: 56,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox(width: 56, height: 56, child: CircularProgressIndicator(
                value: ((widget.station.fillPct + 1) / 100).clamp(0.0, 1.0),
                strokeWidth: 4.5,
                backgroundColor: isDark ? Colors.grey.shade700 : Colors.grey.shade200,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.green),
              )),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${widget.station.roomsToday}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green)),
                Text('ROOMS', style: TextStyle(fontSize: 6.5, color: textSecondary)),
              ]),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(children: [
            if (widget.station.vehicleCount != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => TransportationStationDetailScreen(
                    code: widget.station.code,
                    city: widget.station.cityLabel,
                  ),
                )),
                // Extra vertical padding beyond the row's own text height —
                // the other stat rows sit right above/below this one, so a
                // taller tap zone makes it much easier to land on.
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: _statRow(
                    'Transport',
                    '${widget.station.vehicleCount}',
                    _navy,
                    textSecondary,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(width: 4),
                      Icon(Icons.directions_car_filled_rounded, size: 13, color: _navy),
                      Icon(Icons.chevron_right, size: 13, color: _navy),
                    ]),
                  ),
                ),
              ),
            _statRow('Hotels',     '${widget.station.hotelCount}',                  textPrimary,  textSecondary),
            // Hotels that still have free rooms out of all the station's
            // hotels: green when all have rooms, orange when some are sold
            // out, red when none have rooms.
            _statRow('With rooms', '$_hotelsWithRooms of ${widget.station.hotelCount}', _withRoomsColor, textSecondary),
            _statRow('Gap',        '${widget.station.gapRooms}',                    _gapColor,    textSecondary),
            _statRow('Block util', widget.station.blockUtil ?? '0',                 _darkRed,     textSecondary),
          ])),
        ]),

        const SizedBox(height: 10),

        // CM/Manual bar
        _cmManualBar(isDark),
        const SizedBox(height: 6),

        // ── CM/Manual legend WITH toggle buttons inline ──────────
        Row(children: [
          // Left: ● [CM] 6 rooms
          Container(width: 6, height: 6, decoration: const BoxDecoration(color: _navy, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          _toggleBtn('CM', 1, _navy),
          const SizedBox(width: 6),
          Text('${split.cmRooms} rooms', style: GoogleFonts.robotoMono(fontSize: 9.5, color: textSecondary)),

          const Spacer(),

          // Right: ● 0 rooms [Manual]
          Container(width: 6, height: 6, decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text('${split.manualRooms} rooms', style: GoogleFonts.robotoMono(fontSize: 9.5, color: textSecondary)),
          const SizedBox(width: 6),
          _toggleBtn('Manual', 2, _gold),
        ]),

        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: dividerColor)),

        // Star Mix label
        Text('STAR MIX', style: GoogleFonts.robotoMono(fontSize: 8.5, color: textSecondary, letterSpacing: 0.5)),
        const SizedBox(height: 6),

        // Star chips
        Row(children: starBuckets.map((b) => Expanded(child: _starChip(b, chipBg, chipBgEmpty, textPrimary, textSecondary))).toList()),

        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: dividerColor)),

        // Footer
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Live from RICH', style: TextStyle(fontSize: 9.5, color: textSecondary)),
          const Row(children: [
            Text('Drilldown', style: TextStyle(color: _gold, fontWeight: FontWeight.w600, fontSize: 10.5)),
            Icon(Icons.arrow_forward, size: 12, color: _gold),
          ]),
        ]),
      ]),
    );
  }

  Widget _toggleBtn(String label, int mode, Color color) {
    final active = _starMixMode == mode;
    return GestureDetector(
      onTap: () => setState(() => _starMixMode = active ? 0 : mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color, width: 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w600, color: active ? Colors.white : color)),
          if (active) ...[const SizedBox(width: 3), const Icon(Icons.close, size: 8, color: Colors.white)],
        ]),
      ),
    );
  }

  Widget _cmManualBar(bool isDark) {
    final split = widget.station.cmManualSplit;
    final total = split.cmRooms + split.manualRooms;
    if (total == 0) {
      return ClipRRect(borderRadius: BorderRadius.circular(3), child: Container(height: 4, color: isDark ? Colors.grey.shade700 : Colors.grey.shade300));
    }
    return ClipRRect(borderRadius: BorderRadius.circular(3), child: SizedBox(height: 4, child: Row(children: [
      if (split.cmRooms > 0) Expanded(flex: split.cmRooms, child: Container(color: _navy)),
      if (split.manualRooms > 0) Expanded(flex: split.manualRooms, child: Container(color: _gold)),
    ])));
  }

  Widget _statRow(String label, String value, Color valueColor, Color labelColor, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: TextStyle(fontSize: 11, color: labelColor)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: valueColor)),
          if (trailing != null) trailing,
        ]),
      ]),
    );
  }

  Widget _starChip(RealStarBucket s, Color chipBg, Color chipBgEmpty, Color textPrimary, Color textSecondary) {
    final isEmpty = s.hotelCount == 0;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: isEmpty ? chipBgEmpty : chipBg, borderRadius: BorderRadius.circular(8)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(s.stars == 1 ? 'Lounge' : '${s.stars}★', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: textSecondary)),
        const SizedBox(height: 2),
        Text('${s.rooms}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
        Text('rooms', style: TextStyle(fontSize: 7, color: textSecondary)),
        const SizedBox(height: 1),
        Text(isEmpty ? 'none' : '${s.hotelCount} htls', style: TextStyle(fontSize: 7.5, color: textSecondary)),
      ]),
    );
  }
}

class _StarAcc {
  int rooms = 0;
  int hotels = 0;
}