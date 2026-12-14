import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/processing_job.dart';
import '../../features/batch_queue/presentation/batch_queue_screen.dart';
import '../../features/library/presentation/library_screen.dart';
import '../../features/media_import/presentation/new_project_screen.dart';
import '../../features/providers.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../theme/app_tokens.dart';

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
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 4);
  }

  void _switchTab(int index) {
    if (index < 0 || index > 4 || index == _currentIndex) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= 600;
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
              NavigationRail(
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
              ),
              const VerticalDivider(width: 1, thickness: 1),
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

    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentIndex != 0) {
          _switchTab(0);
        }
      },
      child: Scaffold(
        body: AnimatedSwitcher(
          duration: AppTokens.animNormal,
          switchInCurve: AppTokens.animCurve,
          child: KeyedSubtree(
            key: ValueKey(_currentIndex),
            child: pages[_currentIndex],
          ),
        ),
        bottomNavigationBar: NavigationBar(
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
