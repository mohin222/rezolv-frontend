import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/api_repository.dart';
import '../models/fire_safety.dart';
import '../utils/error_messages.dart';

/// Fire safety certificates (from RICH) of the hotels the app shows — the
/// same hotels as the station drilldown. Styled like the Dashboard.
class FireSafetyScreen extends StatefulWidget {
  /// Open already narrowed to one station (e.g. from the station drilldown).
  final String? stationCode;
  final String? stationCity;

  const FireSafetyScreen({super.key, this.stationCode, this.stationCity});

  @override
  State<FireSafetyScreen> createState() => _FireSafetyScreenState();
}

enum _View { hotels, calendar, stations }

class _FireSafetyScreenState extends State<FireSafetyScreen> {
  static const _navy = Color(0xFF0D2B4E);
  static const _gold = Color(0xFFC1791C);
  static final _dateFmt = DateFormat('d MMM yyyy');
  static final _monthFmt = DateFormat('MMMM yyyy');
  static final _dayHeaderFmt = DateFormat('EEEE, d MMMM yyyy');

  bool _loading = true;
  String? _error;
  FireSafetyReport? _report;

  _View _view = _View.hotels;
  String? _statusFilter; // null = all
  String? _stationFilter; // null = all (fixed when opened for one station)
  String _query = '';
  final _searchCtrl = TextEditingController();
  late DateTime _month;

  bool get _singleStation => widget.stationCode != null;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// [refresh]: ask RICH now (refresh button / pull down) — first open uses
  /// the server cache so it is quick.
  Future<void> _load({bool refresh = false}) async {
    setState(() { _loading = _report == null; _error = null; });
    try {
      final report = await ApiRepository().fetchFireSafety(station: widget.stationCode, refresh: refresh);
      if (!mounted) return;
      setState(() { _report = report; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = friendlyError(e); _loading = false; });
    }
  }

  // ── Data helpers ──────────────────────────────────────────────────────

  List<FireSafetyHotel> get _stationHotels {
    final report = _report;
    if (report == null) return const [];
    return _stationFilter == null ? report.hotels : report.hotels.where((h) => h.stations.contains(_stationFilter)).toList();
  }

  List<FireSafetyHotel> get _filteredHotels {
    final q = _query.trim().toLowerCase();
    return _stationHotels.where((h) {
      if (_statusFilter != null && h.certificate.status != _statusFilter) return false;
      if (q.isEmpty) return true;
      return h.hotelName.toLowerCase().contains(q) ||
          h.city.toLowerCase().contains(q) ||
          h.stations.any((s) => s.toLowerCase().contains(q)) ||
          (h.certificate.license ?? '').toLowerCase().contains(q);
    }).toList();
  }

  FireCounts get _counts {
    final report = _report!;
    if (_stationFilter == null) return report.totals;
    return report.stations
        .firstWhere((s) => s.code == _stationFilter, orElse: () => FireStationCounts(_stationFilter!, '', const FireCounts({}, 0)))
        .counts;
  }

  String get _scopeLabel => _singleStation ? widget.stationCode! : (_stationFilter ?? 'All Stations');

  // ── Layout ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = theme.cardColor;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = theme.colorScheme.onSurface.withOpacity(0.55);
    final borderColor = isDark ? Colors.grey.shade800 : const Color(0xFFE9EAED);

    Widget content;
    if (_loading) {
      content = const Padding(padding: EdgeInsets.only(top: 120), child: Center(child: CircularProgressIndicator()));
    } else if (_error != null && _report == null) {
      content = Padding(
        padding: const EdgeInsets.only(top: 100),
        child: Column(children: [
          Icon(Icons.wifi_off_rounded, color: textSecondary, size: 40),
          const SizedBox(height: 12),
          Text('Could not load fire safety data', style: TextStyle(fontWeight: FontWeight.bold, color: textPrimary)),
          const SizedBox(height: 6),
          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: textSecondary, fontSize: 12)),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
            onPressed: _load,
            child: const Text('Retry'),
          ),
        ]),
      );
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!_singleStation) ...[
          _stationPicker(cardBg, borderColor, textPrimary, textSecondary),
          const SizedBox(height: 12),
        ],
        _viewToggle(cardBg, borderColor, textSecondary),
        const SizedBox(height: 16),
        if (_view != _View.stations) ...[
          _summaryCard(),
          const SizedBox(height: 20),
          Text('Certificate Status · $_scopeLabel', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
          const SizedBox(height: 10),
          _statusGrid(),
          const SizedBox(height: 20),
        ],
        ...switch (_view) {
          _View.hotels => _hotelsView(cardBg, borderColor, textPrimary, textSecondary, isDark),
          _View.calendar => _calendarView(cardBg, borderColor, textPrimary, textSecondary, isDark),
          _View.stations => _stationsView(cardBg, textPrimary, textSecondary, isDark),
        },
      ]);
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: RefreshIndicator(
          color: _navy,
          onRefresh: () => _load(refresh: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              _header(textPrimary, textSecondary),
              Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), child: content),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(Color textPrimary, Color textSecondary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
      child: Row(children: [
        IconButton(icon: Icon(Icons.arrow_back, color: textPrimary), onPressed: () => Navigator.of(context).pop()),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Fire Safety', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary)),
          Text(
            _singleStation
                ? '${widget.stationCode} · ${widget.stationCity ?? ''} · Live (RICH)'
                : 'Certificates · Live (RICH)',
            style: TextStyle(fontSize: 11, color: textSecondary),
          ),
        ])),
        IconButton(
          icon: Icon(Icons.refresh, color: textPrimary, size: 20),
          onPressed: _loading ? null : () => _load(refresh: true),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ]),
    );
  }

  Widget _stationPicker(Color cardBg, Color borderColor, Color textPrimary, Color textSecondary) {
    return GestureDetector(
      onTap: _openStationPicker,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: borderColor)),
        child: Row(children: [
          Icon(Icons.flight_takeoff, size: 17, color: textSecondary),
          const SizedBox(width: 8),
          Expanded(child: Text(
            _stationFilter ?? 'All Stations',
            style: TextStyle(
              fontSize: 13,
              fontWeight: _stationFilter == null ? FontWeight.w400 : FontWeight.w600,
              color: _stationFilter == null ? textSecondary : textPrimary,
            ),
          )),
          Icon(Icons.keyboard_arrow_down, size: 18, color: textSecondary),
        ]),
      ),
    );
  }

  void _openStationPicker() {
    final report = _report;
    if (report == null) return;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = theme.colorScheme.onSurface.withOpacity(0.55);
    final dividerColor = isDark ? Colors.grey.shade800 : Colors.grey.shade200;

    void pick(BuildContext ctx, String? code) {
      Navigator.pop(ctx);
      setState(() => _stationFilter = code);
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.cardColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Select Station', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
          ),
          ListTile(
            leading: const Icon(Icons.public, size: 18, color: _navy),
            title: Text('All Stations', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textPrimary)),
            trailing: _stationFilter == null ? const Icon(Icons.check, color: _navy, size: 18) : null,
            onTap: () => pick(ctx, null),
          ),
          Divider(height: 1, color: dividerColor),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView(shrinkWrap: true, children: [
              for (final s in report.stations)
                ListTile(
                  leading: Icon(Icons.flight_takeoff, size: 18, color: textSecondary),
                  title: Text('${s.code}${s.city.isNotEmpty ? ' - ${s.city}' : ''}', style: TextStyle(
                    fontSize: 14,
                    fontWeight: _stationFilter == s.code ? FontWeight.w700 : FontWeight.w400,
                    color: _stationFilter == s.code ? _navy : textPrimary,
                  )),
                  trailing: _stationFilter == s.code ? const Icon(Icons.check, color: _navy, size: 18) : null,
                  onTap: () => pick(ctx, s.code),
                ),
            ]),
          ),
          const SizedBox(height: 6),
        ]),
      ),
    );
  }

  Widget _viewToggle(Color cardBg, Color borderColor, Color textSecondary) {
    final views = [
      (_View.hotels, 'Hotels'),
      (_View.calendar, 'Calendar'),
      if (!_singleStation) (_View.stations, 'Stations'),
    ];
    return Row(children: [
      for (final (view, label) in views)
        Expanded(child: GestureDetector(
          onTap: () => setState(() => _view = view),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: _view == view ? _navy : cardBg,
              borderRadius: BorderRadius.circular(10),
              border: _view == view ? null : Border.all(color: borderColor),
            ),
            child: Text(label, textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _view == view ? Colors.white : textSecondary)),
          ),
        )),
    ]);
  }

  /// Navy gradient card, as on the Dashboard: valid certificates out of all hotels.
  Widget _summaryCard() {
    final c = _counts;
    // Still in date — includes ones expiring soon (they're valid until the expiry day).
    final valid = c.of(FireStatus.valid) + c.of(FireStatus.renew) + c.of(FireStatus.expiring);
    final added = c.total - c.of(FireStatus.missing);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF0D2B4E), Color(0xFF15477F)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hotels with a Valid Certificate · $_scopeLabel', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$valid', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold, color: Colors.white)),
            Padding(
              padding: const EdgeInsets.only(bottom: 6, left: 6),
              child: Text('of ${c.total}', style: const TextStyle(fontSize: 15, color: Colors.white70, fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 4),
          Text('Certificate details added for $added of ${c.total} hotels', style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ])),
        Container(
          width: 42, height: 42,
          decoration: BoxDecoration(color: Colors.white.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 20),
        ),
      ]),
    );
  }

  /// Status tiles in the Dashboard's star-breakdown style; tap to filter.
  Widget _statusGrid() {
    final report = _report!;
    final c = _counts;
    final width = MediaQuery.of(context).size.width - 32;

    String label(String s) {
      switch (s) {
        case FireStatus.expiring:
          return 'Expiring ≤ ${report.urgentDays}d';
        case FireStatus.renew:
          return 'Renew ≤ ${report.upcomingDays}d';
        case FireStatus.valid:
          return 'Valid > ${report.upcomingDays}d';
        default:
          return FireStatus.label(s);
      }
    }

    Widget tile(String s, double w) {
      final color = FireStatus.color(s);
      final selected = _statusFilter == s;
      return SizedBox(
        width: w,
        child: GestureDetector(
          onTap: () => setState(() {
            _statusFilter = selected ? null : s;
            _view = _View.hotels;
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: color.withOpacity(selected ? 0.22 : 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? color : Colors.transparent, width: 1.4),
            ),
            child: Column(children: [
              Icon(FireStatus.icon(s), color: color, size: 18),
              const SizedBox(height: 4),
              Text(label(s), style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('${c.of(s)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            ]),
          ),
        ),
      );
    }

    final third = (width - 16) / 3;
    final half = (width - 8) / 2;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      tile(FireStatus.expired, third),
      tile(FireStatus.expiring, third),
      tile(FireStatus.renew, third),
      tile(FireStatus.valid, half),
      tile(FireStatus.missing, half),
    ]);
  }

  // ── Hotels ────────────────────────────────────────────────────────────

  List<Widget> _hotelsView(Color cardBg, Color borderColor, Color textPrimary, Color textSecondary, bool isDark) {
    final hotels = _filteredHotels;
    return [
      Row(children: [
        Expanded(child: Text(
          _statusFilter == null ? 'Hotels · Most Urgent First' : 'Hotels · ${FireStatus.label(_statusFilter!)}',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
        )),
        if (_statusFilter != null)
          GestureDetector(
            onTap: () => setState(() => _statusFilter = null),
            child: const Text('Show all', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _gold)),
          ),
      ]),
      const SizedBox(height: 10),
      Container(
        height: 40,
        decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: borderColor)),
        child: TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _query = v),
          style: TextStyle(fontSize: 13, color: textPrimary),
          decoration: InputDecoration(
            hintText: 'Search hotel, city or licence no.',
            hintStyle: TextStyle(fontSize: 13, color: textSecondary),
            prefixIcon: Icon(Icons.search, size: 18, color: textSecondary),
            suffixIcon: _query.isEmpty ? null : GestureDetector(
              onTap: () => setState(() { _query = ''; _searchCtrl.clear(); }),
              child: Icon(Icons.close, size: 16, color: textSecondary),
            ),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
          ),
        ),
      ),
      const SizedBox(height: 10),
      if (hotels.isEmpty)
        _emptyCard(_query.isNotEmpty || _statusFilter != null ? 'No hotels match' : 'No hotels', cardBg, borderColor, textSecondary)
      else
        for (final h in hotels) _hotelRow(h, cardBg, textPrimary, textSecondary, isDark),
    ];
  }

  /// Dashboard "Top Hotels" row: colour bar, name, station · city · stars,
  /// and the certificate status on the right.
  Widget _hotelRow(FireSafetyHotel h, Color cardBg, Color textPrimary, Color textSecondary, bool isDark) {
    final c = h.certificate;
    final meta = [h.stations.join(', '), if (h.city.isNotEmpty) h.city, if (h.stars > 0) '${h.stars} Star'].join(' · ');
    return GestureDetector(
      onTap: () => showFireCertificateSheet(context, hotelName: h.hotelName, subtitle: meta, certificate: c),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.2 : 0.05), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: IntrinsicHeight(
          child: Row(children: [
            Container(width: 4, decoration: BoxDecoration(color: c.color, borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)))),
            Expanded(child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.hotelName, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary), overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(meta, style: TextStyle(fontSize: 10.5, color: textSecondary), overflow: TextOverflow.ellipsis),
                  if (c.license != null) ...[
                    const SizedBox(height: 2),
                    Text('Licence ${c.license}', style: TextStyle(fontSize: 10.5, color: textSecondary), overflow: TextOverflow.ellipsis),
                  ],
                ])),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(c.statusLabel, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: c.color)),
                  const SizedBox(height: 2),
                  Text(c.expiry == null ? '—' : _dateFmt.format(c.expiry!), style: TextStyle(fontSize: 10.5, color: textSecondary)),
                ]),
              ]),
            )),
          ]),
        ),
      ),
    );
  }

  Widget _emptyCard(String label, Color cardBg, Color borderColor, Color textSecondary) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
      child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: textSecondary)),
    );
  }

  // ── Calendar ──────────────────────────────────────────────────────────

  List<Widget> _calendarView(Color cardBg, Color borderColor, Color textPrimary, Color textSecondary, bool isDark) {
    final dated = _stationHotels.where((h) => h.certificate.expiry != null).toList();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final inMonth = dated.where((h) => h.certificate.expiry!.year == _month.year && h.certificate.expiry!.month == _month.month).length;

    List<FireSafetyHotel> on(DateTime day) => dated.where((h) {
          final e = h.certificate.expiry!;
          return e.year == day.year && e.month == day.month && e.day == day.day;
        }).toList();

    final firstDay = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = <Widget>[for (var i = 0; i < firstDay.weekday - 1; i++) const SizedBox.shrink()];
    for (var d = 1; d <= daysInMonth; d++) {
      final date = DateTime(_month.year, _month.month, d);
      final list = on(date);
      final isToday = date == today;
      String? worst;
      for (final h in list) {
        final s = h.certificate.status;
        if (worst == null || FireStatus.all.indexOf(s) < FireStatus.all.indexOf(worst)) worst = s;
      }
      final color = worst == null ? null : FireStatus.color(worst);
      cells.add(Padding(
        padding: const EdgeInsets.all(3),
        child: GestureDetector(
          onTap: list.isEmpty ? null : () => _showDay(date, list),
          child: Container(
            decoration: BoxDecoration(
              color: color?.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isToday ? _gold : (color?.withOpacity(0.4) ?? borderColor), width: isToday ? 1.6 : 1),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('$d', style: TextStyle(
                fontSize: 13,
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                color: color ?? textPrimary.withOpacity(0.6),
              )),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text('${list.length}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color)),
              ],
            ]),
          ),
        ),
      ));
    }

    return [
      Text('Expiry Calendar', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.2 : 0.05), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Column(children: [
          Row(children: [
            IconButton(
              icon: Icon(Icons.chevron_left, color: textPrimary),
              onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            ),
            Expanded(child: Column(children: [
              Text(_monthFmt.format(_month), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(height: 2),
              Text(
                inMonth == 0 ? 'No certificates expire this month' : '$inMonth certificate${inMonth == 1 ? '' : 's'} expire this month',
                style: TextStyle(fontSize: 11, color: textSecondary),
              ),
            ])),
            IconButton(
              icon: Icon(Icons.chevron_right, color: textPrimary),
              onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map((d) => Expanded(child: Center(
            child: Text(d, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: textSecondary)),
          ))).toList()),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1,
            children: cells,
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 16, runSpacing: 6, children: [
        for (final s in [FireStatus.expired, FireStatus.expiring, FireStatus.renew, FireStatus.valid])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: FireStatus.color(s), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(FireStatus.label(s), style: TextStyle(fontSize: 11, color: textSecondary)),
          ]),
      ]),
      const SizedBox(height: 6),
      Text('The number on a date is how many certificates expire that day. Tap it to see the hotels.',
          style: TextStyle(fontSize: 11, color: textSecondary)),
    ];
  }

  void _showDay(DateTime day, List<FireSafetyHotel> hotels) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = theme.colorScheme.onSurface;
    final textSecondary = theme.colorScheme.onSurface.withOpacity(0.55);
    showModalBottomSheet(
      context: context,
      backgroundColor: theme.cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_dayHeaderFmt.format(day), style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
          const SizedBox(height: 2),
          Text('${hotels.length} certificate${hotels.length == 1 ? '' : 's'} expire${hotels.length == 1 ? 's' : ''} this day',
              style: TextStyle(fontSize: 12, color: textSecondary)),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ListView(shrinkWrap: true, children: [
              for (final h in hotels) _hotelRow(h, theme.scaffoldBackgroundColor, textPrimary, textSecondary, isDark),
            ]),
          ),
        ]),
      )),
    );
  }

  // ── Stations ──────────────────────────────────────────────────────────

  List<Widget> _stationsView(Color cardBg, Color textPrimary, Color textSecondary, bool isDark) {
    final report = _report!;
    return [
      Text('Stations · Most Urgent First', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
      const SizedBox(height: 10),
      for (final s in report.stations) _stationRow(s, cardBg, textPrimary, textSecondary, isDark),
    ];
  }

  Widget _stationRow(FireStationCounts s, Color cardBg, Color textPrimary, Color textSecondary, bool isDark) {
    final c = s.counts;
    final attention = c.attention;
    final barColor = c.of(FireStatus.expired) > 0
        ? FireStatus.color(FireStatus.expired)
        : (c.of(FireStatus.expiring) > 0 ? FireStatus.color(FireStatus.expiring) : _navy);

    Widget stat(String status, String label) => Expanded(child: Column(children: [
          Text('${c.of(status)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold,
              color: c.of(status) > 0 ? FireStatus.color(status) : textSecondary)),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 9.5, color: textSecondary)),
        ]));

    return GestureDetector(
      onTap: () => setState(() { _stationFilter = s.code; _view = _View.hotels; }),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.2 : 0.05), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: IntrinsicHeight(
          child: Row(children: [
            Container(width: 4, decoration: BoxDecoration(color: barColor, borderRadius: const BorderRadius.only(topLeft: Radius.circular(12), bottomLeft: Radius.circular(12)))),
            Expanded(child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(s.code, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.city, style: TextStyle(fontSize: 12, color: textSecondary), overflow: TextOverflow.ellipsis)),
                  Text(attention > 0 ? '$attention need action' : '${c.total} hotels',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: attention > 0 ? barColor : textSecondary)),
                  Icon(Icons.chevron_right, size: 18, color: textSecondary),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  stat(FireStatus.expired, 'Expired'),
                  stat(FireStatus.expiring, 'Expiring'),
                  stat(FireStatus.renew, 'Renew'),
                  stat(FireStatus.valid, 'Valid'),
                  stat(FireStatus.missing, 'Not added'),
                ]),
              ]),
            )),
          ]),
        ),
      ),
    );
  }
}

/// Inline certificate status for hotel lists: small flame + coloured text,
/// e.g. "Fire cert · Valid till 12 Mar 2027". Colours are dark enough to
/// read clearly on the white cards.
class FireStatusChip extends StatelessWidget {
  final FireCertificate certificate;
  final bool compact;
  const FireStatusChip({super.key, required this.certificate, this.compact = false});

  static final _fmt = DateFormat('d MMM yyyy');

  String get _text {
    final c = certificate;
    switch (c.status) {
      case FireStatus.missing:
        return 'Fire cert · Not added';
      case FireStatus.expired:
        return 'Fire cert · Expired ${_fmt.format(c.expiry!)}';
      case FireStatus.valid:
        return 'Fire cert · Valid till ${_fmt.format(c.expiry!)}';
      default:
        return 'Fire cert · ${c.shortText}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = certificate;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = (isDark && c.status == FireStatus.missing) ? Colors.grey.shade300 : c.color;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.local_fire_department_rounded, size: compact ? 13 : 14, color: color),
      const SizedBox(width: 4),
      Text(_text, style: TextStyle(fontSize: compact ? 11 : 11.5, fontWeight: FontWeight.w700, color: color)),
    ]);
  }
}

/// Bottom sheet with one hotel's certificate details.
void showFireCertificateSheet(BuildContext context,
    {required String hotelName, required String subtitle, required FireCertificate certificate}) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final textPrimary = theme.colorScheme.onSurface;
  final textSecondary = theme.colorScheme.onSurface.withOpacity(0.55);
  final dividerColor = isDark ? Colors.grey.shade800 : Colors.grey.shade200;
  final c = certificate;
  final fmt = DateFormat('d MMMM yyyy');

  Widget row(String label, String value, {Color? valueColor}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Text(label, style: TextStyle(fontSize: 13, color: textSecondary)),
          const SizedBox(width: 12),
          Expanded(child: Text(value, textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: valueColor ?? textPrimary))),
        ]),
      );

  showModalBottomSheet(
    context: context,
    backgroundColor: theme.cardColor,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SafeArea(child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Fire Safety Certificate', style: TextStyle(fontSize: 11, letterSpacing: 0.4, color: textSecondary)),
        const SizedBox(height: 4),
        Text(hotelName, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(subtitle, style: TextStyle(fontSize: 11.5, color: textSecondary)),
        ],
        const SizedBox(height: 8),
        row('Status', c.statusLabel, valueColor: c.color),
        Divider(height: 1, color: dividerColor),
        row('Expiry date', c.expiry == null ? '—' : fmt.format(c.expiry!)),
        Divider(height: 1, color: dividerColor),
        row('Time left', c.expiry == null ? '—' : c.longText),
        Divider(height: 1, color: dividerColor),
        row('Licence no.', c.license ?? '—'),
        const SizedBox(height: 6),
        Text('Source: RICH hotel profile', style: TextStyle(fontSize: 10.5, color: textSecondary)),
      ]),
    )),
  );
}
