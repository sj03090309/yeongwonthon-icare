import 'dart:ui' show SemanticsRole;

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';

import 'design.dart';

class ParentTabBar extends StatelessWidget {
  const ParentTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const tabs = [
    glass.GlassTab(
      label: '홈',
      icon: Icon(Icons.home_outlined),
      activeIcon: Icon(Icons.home_rounded),
    ),
    glass.GlassTab(label: '분석', icon: Icon(Icons.bar_chart_rounded)),
    glass.GlassTab(
      label: '커뮤니티',
      icon: Icon(Icons.people_outline_rounded),
      activeIcon: Icon(Icons.people_rounded),
    ),
    glass.GlassTab(
      label: '내 정보',
      icon: Icon(Icons.person_outline_rounded),
      activeIcon: Icon(Icons.person_rounded),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Palette.of(context);
    final brightness = Theme.of(context).brightness;
    final labelSize = MediaQuery.textScalerOf(context).scale(12);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: glass.LiquidGlassWidgets.wrap(
        theme: glass.GlassThemeData.ios26(brightness: brightness),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Stack(
            children: [
              // The optical layers provide touch and keyboard input. Expose
              // one stable tab per destination across the different renderers.
              Positioned.fill(
                child: Semantics(
                  role: SemanticsRole.tabBar,
                  explicitChildNodes: true,
                  child: Row(
                    children: [
                      for (var i = 0; i < tabs.length; i++)
                        Expanded(
                          child: Semantics(
                            role: SemanticsRole.tab,
                            label: tabs[i].label,
                            selected: i == selectedIndex,
                            onTap: () => onSelected(i),
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ExcludeSemantics(
                child: glass.GlassTabBar.bottom(
                  tabs: tabs,
                  selectedIndex: selectedIndex,
                  onTabSelected: onSelected,
                  horizontalPadding: 0,
                  verticalPadding: 0,
                  barHeight: 64 + (labelSize - 12).clamp(0, 24),
                  iconSize: 24,
                  iconLabelSpacing: 2,
                  textStyle: const TextStyle(
                    fontFamily: parentFontFamily,
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                  ),
                  selectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                  ),
                  selectedIconColor: colors.forest,
                  selectedLabelColor: colors.forest,
                  unselectedIconColor: colors.muted,
                  unselectedLabelColor: colors.muted,
                  indicatorColor: brightness == Brightness.dark
                      ? colors.brand.withValues(alpha: .18)
                      : const Color(0x30698477),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
