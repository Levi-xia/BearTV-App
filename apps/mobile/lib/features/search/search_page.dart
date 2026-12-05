import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/mobile_app_controller.dart';
import '../../core/mobile_scope.dart';
import '../../player/player_page.dart';

enum SearchMode { tmdb, cms }

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  SearchMode mode = SearchMode.tmdb;
  MobileAppController? _app;
  int _seenFocusRequest = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = MobileScope.of(context);
    if (!identical(_app, app)) {
      _app?.removeListener(_onAppChanged);
      _app = app;
      _seenFocusRequest = app.searchFocusRequest;
      app.addListener(_onAppChanged);
    }
  }

  void _onAppChanged() {
    final app = _app;
    if (app == null || app.searchFocusRequest == _seenFocusRequest) return;
    _seenFocusRequest = app.searchFocusRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _app?.removeListener(_onAppChanged);
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _runSearch(
    String value,
    MobileAppController app, {
    bool remember = true,
    bool append = false,
  }) async {
    final query = value.trim();
    if (query.isEmpty) return;
    if (remember) {
      final history = [
        query,
        ...app.settings.searchHistory.where((item) => item != query),
      ].take(20).toList();
      await app.settings.setSearchHistory(history);
    }
    if (mode == SearchMode.tmdb) {
      await app.searchTmdb(query, append: append);
    } else {
      await app.searchCms(query);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = MobileScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Column(
            children: [
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _query,
                        focusNode: _focus,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (value) => _runSearch(value, app),
                        decoration: InputDecoration(
                          hintText: mode == SearchMode.tmdb
                              ? '搜索 TMDB 影视'
                              : '搜索已启用资源站',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.text.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    _query.clear();
                                    app.clearSearch();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _query.text.trim().isEmpty
                          ? null
                          : () {
                              FocusScope.of(context).unfocus();
                              _runSearch(_query.text, app);
                            },
                      child: app.searchLoading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('搜索'),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<SearchMode>(
                  segments: const [
                    ButtonSegment(
                      value: SearchMode.tmdb,
                      label: Text('TMDB'),
                      icon: Icon(Icons.movie_filter_outlined),
                    ),
                    ButtonSegment(
                      value: SearchMode.cms,
                      label: Text('资源直搜'),
                      icon: Icon(Icons.link_rounded),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (value) {
                    setState(() => mode = value.first);
                    app.clearSearch();
                  },
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: _buildResults(context, app)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context, MobileAppController app) {
    if (_query.text.trim().isEmpty) {
      final history = app.settings.searchHistory;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (history.isNotEmpty) ...[
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '最近搜索',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await app.settings.setSearchHistory(const []);
                    setState(() {});
                  },
                  child: const Text('清空'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in history)
                  ActionChip(
                    label: Text(item),
                    onPressed: () {
                      _query.text = item;
                      _query.selection =
                          TextSelection.collapsed(offset: item.length);
                      _runSearch(item, app);
                      setState(() {});
                    },
                  ),
              ],
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Column(
                children: [
                  Icon(Icons.manage_search_rounded, size: 58),
                  SizedBox(height: 14),
                  Text('输入片名，或在资源模式中直接查找可播放线路'),
                ],
              ),
            ),
        ],
      );
    }
    if (app.searchLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (app.searchError.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 42),
              const SizedBox(height: 14),
              Text(app.searchError, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _runSearch(_query.text, app),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (mode == SearchMode.tmdb) {
      if (app.tmdbSearchResults.isEmpty) return const _EmptyResult();
      return LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1100
              ? 5
              : constraints.maxWidth >= 760
                  ? 4
                  : constraints.maxWidth >= 520
                      ? 3
                      : 2;
          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.extentAfter < 300) {
                _runSearch(
                  _query.text,
                  app,
                  remember: false,
                  append: true,
                );
              }
              return false;
            },
            child: GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                childAspectRatio: 0.62,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
              ),
              itemCount: app.tmdbSearchResults.length,
              itemBuilder: (context, index) {
                final item = app.tmdbSearchResults[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => openVod(context, item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: CachedNetworkImage(
                            imageUrl: item.posterUrl,
                            fit: BoxFit.cover,
                            errorWidget: (context, url, error) =>
                                const ColoredBox(
                              color: Color(0xFF252A32),
                              child: Icon(Icons.movie_outlined),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${item.year > 0 ? item.year : ''} ${item.genre}'
                            .trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      );
    }
    if (app.cmsSearchResults.isEmpty) return const _EmptyResult();
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: app.cmsSearchResults.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final hit = app.cmsSearchResults[index];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 54,
              height: 72,
              child: CachedNetworkImage(
                imageUrl: hit.cover,
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => const ColoredBox(
                  color: Color(0xFF252A32),
                  child: Icon(Icons.movie_outlined),
                ),
              ),
            ),
          ),
          title: Text(hit.title),
          subtitle: Text(
            [hit.sourceName, hit.year, hit.remarks]
                .where((e) => e.isNotEmpty)
                .join(' · '),
          ),
          trailing: const Icon(Icons.play_circle_outline_rounded),
          onTap: () => openCmsHit(context, hit),
        );
      },
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult();

  @override
  Widget build(BuildContext context) => const Center(
        child: Text('没有找到结果'),
      );
}
