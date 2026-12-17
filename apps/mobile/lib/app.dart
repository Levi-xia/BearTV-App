import 'dart:async';

import 'package:flutter/material.dart';

import 'core/mobile_app_controller.dart';
import 'core/mobile_scope.dart';
import 'core/theme.dart';
import 'features/home/home_page.dart';
import 'features/profile/profile_page.dart';
import 'features/search/search_page.dart';

class BearTvMobileApp extends StatelessWidget {
  const BearTvMobileApp({super.key, required this.controller});

  final MobileAppController controller;

  @override
  Widget build(BuildContext context) {
    return MobileScope(
      controller: controller,
      child: MaterialApp(
        title: '熊熊TV',
        debugShowCheckedModeBanner: false,
        theme: buildMobileTheme(),
        home: const MobileShell(),
      ),
    );
  }
}

class MobileShell extends StatefulWidget {
  const MobileShell({super.key});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  final _homeKey = GlobalKey();
  final _searchKey = GlobalKey();
  final _profileKey = GlobalKey();
  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      HomePage(key: _homeKey),
      SearchPage(key: _searchKey),
      ProfilePage(key: _profileKey),
    ];
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final app = MobileScope.of(context);
    if (state == AppLifecycleState.resumed) {
      unawaited(app.refreshAccount());
      unawaited(app.refreshHomeIfStale());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(app.appBackgrounded());
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = MobileScope.of(context);
    if (!app.initialized) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('正在启动 熊熊TV…'),
            ],
          ),
        ),
      );
    }
    final index = app.tab.index;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final content = IndexedStack(index: index, children: _pages);
        if (wide) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: index,
                    labelType: NavigationRailLabelType.all,
                    onDestinationSelected: (value) =>
                        app.selectTab(MobileTab.values[value]),
                    leading: const Padding(
                      padding: EdgeInsets.only(top: 8, bottom: 18),
                      child: CircleAvatar(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.black,
                        child: Icon(Icons.pets_rounded),
                      ),
                    ),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: Text('首页'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.search_rounded),
                        selectedIcon: Icon(Icons.saved_search_rounded),
                        label: Text('搜索'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.person_outline_rounded),
                        selectedIcon: Icon(Icons.person_rounded),
                        label: Text('我的'),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              ),
            ),
          );
        }
        return Scaffold(
          body: content,
          bottomNavigationBar: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (value) =>
                app.selectTab(MobileTab.values[value]),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.search_rounded),
                selectedIcon: Icon(Icons.saved_search_rounded),
                label: '搜索',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: '我的',
              ),
            ],
          ),
        );
      },
    );
  }
}
