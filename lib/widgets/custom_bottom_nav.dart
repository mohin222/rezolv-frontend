import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/user_access.dart';

typedef NavItem = ({IconData icon, String label});
typedef AppTab = ({String id, int fixedIndex, String? feature, NavItem item});

/// Every bottom tab, in order. fixedIndex is the tab's position when all
/// are shown — screens that open a tab use it. feature = the section the
/// user needs (null = always shown).
const List<AppTab> allTabs = [
  (id: 'overview',  fixedIndex: 0, feature: Feature.inventory, item: (icon: Icons.radio_button_checked,  label: 'Overview')),
  (id: 'alerts',    fixedIndex: 1, feature: Feature.inventory, item: (icon: Icons.warning_amber_rounded, label: 'Alerts')),
  (id: 'dashboard', fixedIndex: 2, feature: Feature.dashboard, item: (icon: Icons.dashboard_rounded,     label: 'Dashboard')),
  (id: 'leaks',     fixedIndex: 3, feature: Feature.leaks,     item: (icon: Icons.bolt_rounded,          label: 'Leaks')),
  (id: 'more',      fixedIndex: 4, feature: null,              item: (icon: Icons.menu_rounded,          label: 'More')),
];

/// The tabs this user's role allows.
List<AppTab> visibleTabs(UserAccess access) =>
    [for (final t in allTabs) if (t.feature == null || access.can(t.feature!)) t];

class CustomBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onTap;
  /// Only the tabs this user may see (see MainShell).
  final List<NavItem> items;

  const CustomBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onTap,
    required this.items,
  });

  /// For pushed screens (hotel / station detail) that talk in fixed tab
  /// indexes: shows only the allowed tabs, reports taps as fixed indexes.
  static Widget fixed({required int selectedFixedIndex, required ValueChanged<int> onTapFixed}) {
    final tabs = visibleTabs(userAccess);
    final selected = tabs.indexWhere((t) => t.fixedIndex == selectedFixedIndex);
    return CustomBottomNav(
      selectedIndex: selected < 0 ? 0 : selected,
      onTap: (i) => onTapFixed(tabs[i].fixedIndex),
      items: [for (final t in tabs) t.item],
    );
  }

  static const _gold = Color(0xFFC1791C);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final outerBg = isDark ? const Color(0xFF121212) : const Color(0xFFF5F7FA);
    final navBg   = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final unselectedColor = isDark ? Colors.grey.shade500 : Colors.grey;
    final selectedBg = isDark ? const Color(0xFF2E2010) : const Color(0xFFFCEEDD);

    return Container(
      color: outerBg,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: navBg,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(isDark ? 0.3 : 0.08), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          // A single detector handles both a plain tap and a finger sliding
          // across the bar (like iOS's keyboard-switcher / WhatsApp emoji-tab
          // scrubbing) — one recognizer, so there's nothing for a tap and a
          // drag to fight over.
          child: LayoutBuilder(
            builder: (context, constraints) {
              void trackAt(double dx) {
                final itemWidth = constraints.maxWidth / items.length;
                final index = (dx / itemWidth).floor().clamp(0, items.length - 1);
                if (index != selectedIndex) {
                  HapticFeedback.selectionClick();
                  onTap(index);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => trackAt(details.localPosition.dx),
                onHorizontalDragStart: (details) => trackAt(details.localPosition.dx),
                onHorizontalDragUpdate: (details) => trackAt(details.localPosition.dx),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(items.length, (index) {
                    final isSelected = index == selectedIndex;
                    final item = items[index];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected ? selectedBg : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(item.icon, size: 20, color: isSelected ? _gold : unselectedColor),
                          const SizedBox(height: 3),
                          Text(item.label, style: TextStyle(
                            fontSize: 10.5,
                            color: isSelected ? _gold : unselectedColor,
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                          )),
                        ],
                      ),
                    );
                  }),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
