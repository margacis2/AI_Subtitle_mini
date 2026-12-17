import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/services/app_update_service.dart';
import '../../core/utils/app_haptics.dart';
import '../../domain/entities/processing_job.dart';
import '../../features/batch_queue/presentation/batch_queue_screen.dart';
import '../../features/library/presentation/library_screen.dart';
import '../../features/media_import/presentation/new_project_screen.dart';
import '../../features/providers.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/shared/widgets/update_dialog.dart';
import '../theme/app_tokens.dart';
import '../theme/liquid_glass_chrome.dart';

/// Adaptive 5-tab application shell:
/// Home, Library, Create, Processing, Settings.
class MainShell extends ConsumerStatefulWidget {
  final int initialIndex;
  final Widget Function(void Function(int index) switchTab) homeBuilder;

  const MainShell({
    super.key,
    this.initialIndex = 0,
    required this.homeBuilder,
  });

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  static bool _checkedUpdateThisSession = false;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 4);
    if (!_checkedUpdateThisSession) {
      _checkedUpdateThisSession = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkDailyUpdate();
      });
    }
  }

  Future<void> _checkDailyUpdate() async {
    final info = await AppUpdateService.checkForUpdate();
    if (info != null && mounted) {
      await showSarcasticUpdateDialog(context, info);
    }
  }

  void _switchTab(int index) {
    if (index < 0 || index > 4 || index == _currentIndex) return;
    AppHaptics.selection();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 600;
    final glassOn = LiquidGlassThemeConfig.isActive(context);
    final jobsAsync = ref.watch(jobsProvider);
    final activeCount = jobsAsync.maybeWhen(
      data: (jobs) => jobs
          .where((j) =>
              j.stage != JobStage.completed &&
              j.stage != JobStage.failed &&
              j.stage != JobStage.cancelled)
          .length,
      orElse: () => 0,
    );

    final pages = <Widget>[
      widget.homeBuilder(_switchTab),
      const LibraryScreen(),
      const NewProjectScreen(),
      const BatchQueueScreen(),
      const SettingsScreen(),
    ];

    Widget processingIcon({required bool selected}) {
      final icon = Icon(
        selected ? Icons.bolt_rounded : Icons.bolt_outlined,
      );
      if (activeCount <= 0) return icon;
      return Badge(
        label: Text('$activeCount'),
        backgroundColor: AppTokens.brandPrimary,
        child: icon,
      );
    }

    if (useRail) {
      final rail = NavigationRail(
        backgroundColor: glassOn ? Colors.transparent : null,
        selectedIndex: _currentIndex,
        onDestinationSelected: _switchTab,
        labelType: NavigationRailLabelType.all,
        destinations: [
          const NavigationRailDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: Text('Home'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: Text('Library'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle_rounded),
            label: Text('Create'),
          ),
          NavigationRailDestination(
            icon: processingIcon(selected: false),
            selectedIcon: processingIcon(selected: true),
            label: const Text('Processing'),
          ),
          const NavigationRailDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: Text('Settings'),
          ),
        ],
      );

      return PopScope(
        canPop: _currentIndex == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _currentIndex != 0) {
            _switchTab(0);
          }
        },
        child: Scaffold(
          body: Row(
            children: [
              if (glassOn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 6, 12),
                  child: AdaptiveGlass(
                    shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                    quality: GlassQuality.standard,
                    settings: LiquidGlassSettings(
                      blur: 14,
                      thickness: 18,
                      glassColor: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.58),
                    ),
                    child: rail,
                  ),
                )
              else ...[
                rail,
                const VerticalDivider(width: 1, thickness: 1),
              ],
              Expanded(
                child: AnimatedSwitcher(
                  duration: AppTokens.animNormal,
                  switchInCurve: AppTokens.animCurve,
                  child: KeyedSubtree(
                    key: ValueKey(_currentIndex),
                    child: pages[_currentIndex],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex != 0) {
          _switchTab(0);
        }
      },
      child: Scaffold(
        // Do not extend tab bodies behind the floating GlassTabBar; otherwise
        // bottom CTAs ("Start Transcription"), inner Scaffold FABs ("Add Media"),
        // selection bars, and last list rows sit under the bar and become
        // unclickable. LiquidGlassBackdropHost already fills behind the bar via
        // transparent scaffoldBackgroundColor.
        extendBody: false,
        body: AnimatedSwitcher(
          duration: AppTokens.animNormal,
          switchInCurve: AppTokens.animCurve,
          child: KeyedSubtree(
            key: ValueKey(_currentIndex),
            child: pages[_currentIndex],
          ),
        ),
        bottomNavigationBar: glassOn
            ? SafeArea(
                top: false,
                child: GlassTabBar.bottom(
                  selectedIndex: _currentIndex,
                  onTabSelected: _switchTab,
                  horizontalPadding: 14,
                  verticalPadding: 8,
                  barHeight: 62,
                  selectedIconColor: theme.colorScheme.primary,
                  selectedLabelColor: theme.colorScheme.primary,
                  unselectedIconColor:
                      isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                  unselectedLabelColor:
                      isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                  tabs: [
                    const GlassTab(
                      icon: Icon(Icons.home_outlined),
                      activeIcon: Icon(Icons.home_rounded),
                      label: 'Home',
                    ),
                    const GlassTab(
                      icon: Icon(Icons.folder_outlined),
                      activeIcon: Icon(Icons.folder_rounded),
                      label: 'Library',
                    ),
                    const GlassTab(
                      icon: Icon(Icons.add_circle_outline),
                      activeIcon: Icon(Icons.add_circle_rounded),
                      label: 'Create',
                    ),
                    GlassTab(
                      icon: processingIcon(selected: false),
                      activeIcon: processingIcon(selected: true),
                      label: 'Processing',
                    ),
                    const GlassTab(
                      icon: Icon(Icons.settings_outlined),
                      activeIcon: Icon(Icons.settings_rounded),
                      label: 'Settings',
                    ),
                  ],
                ),
              )
            : NavigationBar(
                selectedIndex: _currentIndex,
                onDestinationSelected: _switchTab,
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Home',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.folder_outlined),
                    selectedIcon: Icon(Icons.folder_rounded),
                    label: 'Library',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.add_circle_outline),
                    selectedIcon: Icon(Icons.add_circle_rounded),
                    label: 'Create',
                  ),
                  NavigationDestination(
                    icon: processingIcon(selected: false),
                    selectedIcon: processingIcon(selected: true),
                    label: 'Processing',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings_rounded),
                    label: 'Settings',
                  ),
                ],
              ),
      ),
    );
  }
}
