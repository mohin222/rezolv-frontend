import 'dart:async';
import 'package:flutter/material.dart';
import '../data/api_repository.dart';
import '../main.dart' show peakDatesStore;
import '../data/user_access.dart';
import '../utils/error_messages.dart';
import '../models/real_station.dart';
import 'real_overview_screen.dart';
import 'leaks_screen.dart';
import 'dashboard_screen.dart';
import '../widgets/custom_bottom_nav.dart';
import 'real_alerts_screen.dart';
import 'real_more_screen.dart';
import '../utils/logout.dart';
import 'package:provider/provider.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  /// The open tab, by id — not by position, because the tab list changes
  /// when the user's group changes (the same position can become another tab).
  String _selectedTab = 'overview';
  bool _loading = true;
  String? _error;
  List<RealStation> _stations = [];
  List<RealStation> _todayStations = [];
  DateTime _lastFetched = DateTime.now();
  bool _isOffline = false;
  Timer? _autoRefreshTimer;
  // Last-known card extras, kept across reloads so the chips don't blink
  // out while a refresh is in flight. Null = not loaded (badge omitted).
  Map<String, int>? _vehicleByCode;
  Map<String, dynamic>? _flightRiskByCode;
  // Mirrors the admin 'Show Lumo data in app' switch (sent with flight risk).
  bool _lumoEnabled = true;
  // Bumped per load so a slow, older load can't overwrite a newer one.
  int _loadSeq = 0;
  // One quiet re-fetch of the vehicle counts shortly after the first load —
  // the very first answer after opening can still have stations at 0.
  bool _vehicleFollowUpDone = false;
  static const _autoRefreshInterval = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    // Station cards show TODAY's rooms only — a today+tomorrow range added
    // both days together and doubled every station's number.
    _loadStations();

    _autoRefreshTimer = Timer.periodic(_autoRefreshInterval, (_) {
      _refreshAccess();
      _loadStations(silent: true);
    });
    WidgetsBinding.instance.addObserver(this);
  }

  /// Back in the app — pick up any group change made in admin meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshAccess(reloadIfChanged: true);
  }

  /// Re-reads the user's group from the server so an admin change shows up
  /// within a minute, without logging out. Reloads the data when the
  /// sections or stations changed.
  Future<void> _refreshAccess({bool reloadIfChanged = true}) async {
    final before = userAccess.signature;
    try {
      await ApiRepository().verifyToken();
    } on UnauthorizedException {
      // This screen was already closed (the user logged out): the request
      // failed only because the old token is gone. Don't touch the login —
      // the user may already be signed in again.
      if (mounted) await logOut(context);
      return;
    } catch (_) {
      return; // offline — keep what we have
    }
    if (reloadIfChanged && mounted && userAccess.signature != before) {
      _loadStations();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  /// Applies whichever card extras (vehicle count, flight-risk counts) have
  /// loaded so far onto a station list.
  List<RealStation> _withExtras(List<RealStation> list) => list.map((s) {
        var out = s;
        final vehicles = _vehicleByCode;
        if (vehicles != null) out = out.withVehicleCount(vehicles[s.code]);
        final entry = (_flightRiskByCode?[s.code] as Map?)?.cast<String, dynamic>();
        if (entry != null) {
          out = out.withFlightRisk(entry['tomorrow'] as int?, entry['next_5_days'] as int?);
        } else if (!_lumoEnabled) {
          out = out.withFlightRisk(null, null);
        }
        return out;
      }).toList();

  void _reapplyExtras() {
    setState(() {
      _stations = _withExtras(_stations);
      _todayStations = _withExtras(_todayStations);
    });
  }

  Future<void> _loadStations({String? fromDate, String? toDate, String? station, bool silent = false}) async {
    final seq = ++_loadSeq;
    // Station data is the Hotel inventory section — nothing to load
    // (and the server would refuse) for users without it.
    if (!userAccess.can(Feature.inventory)) {
      if (mounted) setState(() { _loading = false; _error = null; });
      return;
    }
    if (!silent) setState(() { _loading = true; _error = null; });

    // Transport and flight-risk counts are nice-to-haves on the cards and
    // their backends are the slowest to answer (flight risk can take ~10s
    // when its cache is cold) — fetch them in parallel with the stations
    // and fill the chips in whenever each arrives, instead of making the
    // whole Overview wait for them. A failure just leaves its chip off.
    if (userAccess.can(Feature.transport)) _loadVehicleCounts();
    // Peak & block dates for the station cards — shared via Provider.
    if (userAccess.can(Feature.peakDates)) peakDatesStore.load();
    if (userAccess.can(Feature.flightRisk)) ApiRepository().fetchFlightRiskLatest().then((flightRisk) {
      if (!mounted || seq != _loadSeq) return;
      _flightRiskByCode = (flightRisk['station_breakdown'] as Map?)?.cast<String, dynamic>() ?? {};
      _lumoEnabled = flightRisk['lumo_enabled'] != false;
      _reapplyExtras();
    }).catchError((_) {});

    try {
      final now = DateTime.now();
      final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final from = fromDate ?? todayStr;
      final to = toDate ?? todayStr;

      // Fetch both simultaneously — no flickering
      final results = await Future.wait([
        ApiRepository().fetchAllStations(fromDate: from, toDate: to),
        ApiRepository().fetchAllStations(fromDate: todayStr, toDate: todayStr),
      ]);

      final (rangeStations, rangeFromCache) = results[0];
      final (todayStationsRaw, todayFromCache) = results[1];
      final fetchWasFromCache = rangeFromCache || todayFromCache;

      final stations = [...rangeStations]..sort((a, b) => a.code.compareTo(b.code));
      final todayList = [...todayStationsRaw]..sort((a, b) => a.code.compareTo(b.code));

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _stations = _withExtras(stations);
        _todayStations = _withExtras(todayList);
        _lastFetched = DateTime.now();
        _loading = false;
        _isOffline = fetchWasFromCache;
      });
    } on UnauthorizedException {
      // This screen was already closed (the user logged out): the request
      // failed only because the old token is gone. Don't touch the login —
      // the user may already be signed in again.
      if (mounted) await logOut(context);
    } catch (e) {
      if (!mounted) return;
      if (silent) return; // don't blank out a working screen over a transient background failure
      setState(() { _error = friendlyError(e); _loading = false; });
    }
  }

  /// Vehicle counts for the cards. Applied whenever they arrive, even if a
  /// newer station load started meanwhile (the counts don't depend on the
  /// date range), so a slow first answer is never thrown away.
  void _loadVehicleCounts() {
    ApiRepository().fetchTransportationOverview().then((rows) {
      if (!mounted) return;
      final counts = {
        for (final row in rows)
          (row['code'] as String? ?? ''): (row['total'] as num?)?.toInt() ?? 0,
      };
      // An answer of all zeros while we already know real vehicles is a
      // failed fetch, not an empty fleet — keep the last good numbers.
      final known = _vehicleByCode;
      final allZero = counts.values.every((v) => v == 0);
      if (!(allZero && known != null && known.values.any((v) => v > 0))) {
        _vehicleByCode = counts;
        _reapplyExtras();
      }
      if (!_vehicleFollowUpDone) {
        _vehicleFollowUpDone = true;
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) _loadVehicleCounts();
        });
      }
    }).catchError((_) {});
  }

  void _goToTab(int index) {
    final tabs = visibleTabs(userAccess);
    if (index >= 0 && index < tabs.length) setState(() => _selectedTab = tabs[index].id);
  }

  /// Old callers pass the original fixed index (0 Overview, 1 Alerts,
  /// 2 Dashboard, 3 Leaks, 4 More) — map it onto the visible tabs.
  void _goToFixedTab(int fixedIndex) {
    final i = visibleTabs(userAccess).indexWhere((t) => t.fixedIndex == fixedIndex);
    if (i >= 0) _goToTab(i);
  }

  @override
  Widget build(BuildContext context) {
    final access = context.watch<UserAccess>();
    if (access.hasNoAccess) return const _NoAccessScreen();
    Widget screenFor(String id) => switch (id) {
      'overview' => RealOverviewScreen(
        onNavigateToTab: _goToFixedTab,
        stations: _stations,
        todayStations: _todayStations,
        loading: _loading,
        error: _error,
        onReload: _loadStations,
        isOffline: _isOffline,
      ),
      'alerts' => const RealAlertsScreen(),
      'dashboard' => const DashboardScreen(),
      'leaks' => const LeaksScreen(),
      _ => RealMoreScreen(
        stations: _todayStations,
        loading: _loading,
        error: _error,
        lastFetched: _lastFetched,
        onReload: _loadStations,
        onNavigateToTab: _goToFixedTab,
      ),
    };
    final tabs = visibleTabs(access);
    final found = tabs.indexWhere((t) => t.id == _selectedTab);
    final index = found < 0 ? 0 : found; // tab removed by a group change → Overview
    return Scaffold(
      body: IndexedStack(index: index, children: [for (final t in tabs) KeyedSubtree(key: ValueKey(t.id), child: screenFor(t.id))]),
      bottomNavigationBar: CustomBottomNav(
        selectedIndex: index,
        onTap: _goToTab,
        items: [for (final t in tabs) t.item],
      ),
    );
  }
}

/// Shown when the user's account has no role yet.
class _NoAccessScreen extends StatelessWidget {
  const _NoAccessScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline_rounded, size: 56, color: Color(0xFFC1791C)),
              const SizedBox(height: 16),
              const Text('No access yet', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'Your account is not in any group yet. Ask your admin to give you access, then log in again.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Logout'),
                onPressed: () async {
                  if (context.mounted) await logOut(context);
                },
              ),
            ]),
          ),
        ),
      ),
    );
  }
}