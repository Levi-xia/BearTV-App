import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/mobile_scope.dart';
import '../../core/theme.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/downloads/download_models.dart';
import '../../player/player_page.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MobileScope.of(context).downloads.refreshFreeSpace();
  }

  @override
  Widget build(BuildContext context) {
    final downloads = MobileScope.of(context).downloads;
    final groups = downloads.groups;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '下载管理',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: '全部暂停',
            onPressed: downloads.pauseAll,
            icon: const Icon(Icons.pause_circle_outline_rounded),
          ),
          IconButton(
            tooltip: '全部继续',
            onPressed: downloads.resumeAll,
            icon: const Icon(Icons.play_circle_outline_rounded),
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (value) {
              if (value == 'clear') downloads.clearCompleted();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'clear', child: Text('清空已完成')),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _DownloadSummary(
                downloads: downloads,
                onConcurrency: () => _showConcurrency(downloads),
              ),
              if (!downloads.available) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.sd_storage_outlined),
                    title: const Text('下载存储不可用'),
                    subtitle: Text(downloads.storageError ?? '请检查应用存储权限'),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              if (groups.isEmpty)
                const _EmptyDownloads()
              else
                for (final group in groups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _DownloadGroupCard(
                      key: ValueKey(group.key),
                      group: group,
                      downloads: downloads,
                      onPlay: (task) => _playTask(context, task),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _playTask(BuildContext context, DownloadTask task) =>
      openHistory(
        context,
        HistoryEntry(
          item: task.item,
          sourceId: task.sourceId,
          sourceName: task.sourceName,
          vodId: task.vodId,
          lineIndex: task.lineIndex,
          episodeIndex: task.episodeIndex,
          episodeTitle: task.episodeTitle,
          episodeUrl: task.episodeUrl,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

  Future<void> _showConcurrency(DownloadManager downloads) =>
      showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '同时下载任务数',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final value in DownloadManager.concurrencyOptions)
                      ChoiceChip(
                        label: Text('$value 个'),
                        selected: downloads.concurrency == value,
                        onSelected: (_) {
                          downloads.setConcurrency(value);
                          Navigator.pop(sheetContext);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

class _DownloadSummary extends StatelessWidget {
  const _DownloadSummary({
    required this.downloads,
    required this.onConcurrency,
  });

  final DownloadManager downloads;
  final VoidCallback onConcurrency;

  @override
  Widget build(BuildContext context) {
    final blocked = downloads.networkBlocksDownloads;
    final waiting = downloads.activeTasks.any((task) => task.isWaitingForWifi);
    final statusColor = !downloads.networkConnected
        ? AppColors.textDim
        : blocked
            ? AppColors.accent2
            : AppColors.live;
    final statusText = !downloads.networkConnected
        ? '网络未连接'
        : downloads.isCellular
            ? blocked
                ? waiting
                    ? '移动网络 · 等待WIFI中'
                    : '移动网络 · 下载已暂停'
                : '移动网络 · 已允许下载'
            : '当前网络 · 下载不受流量限制';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF10213B), AppColors.cardBg],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      blocked
                          ? Icons.wifi_off_rounded
                          : Icons.downloading_rounded,
                      color: statusColor,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '下载状态',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: onConcurrency,
                    child: Text('并发 ${downloads.concurrency}'),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Row(
                children: [
                  Expanded(
                    child: _StatusMetric(
                      label: '正在下载',
                      value: '${downloads.runningCount}',
                    ),
                  ),
                  const _MetricDivider(),
                  Expanded(
                    child: _StatusMetric(
                      label: '当前速度',
                      value: downloads.totalSpeed > 0
                          ? formatSpeed(downloads.totalSpeed)
                          : '—',
                    ),
                  ),
                  const _MetricDivider(),
                  Expanded(
                    child: _StatusMetric(
                      label: '剩余空间',
                      value: downloads.freeSpaceBytes == null
                          ? '—'
                          : formatBytes(downloads.freeSpaceBytes!),
                    ),
                  ),
                  const _MetricDivider(),
                  Expanded(
                    child: _StatusMetric(
                      label: '已完成',
                      value: '${downloads.completedCount}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.045),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      downloads.isCellular
                          ? Icons.signal_cellular_alt_rounded
                          : Icons.wifi_rounded,
                      color: statusColor,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '允许使用流量下载',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            !downloads.networkConnected
                                ? '连接网络后将按此设置执行下载'
                                : downloads.allowCellularDownloads
                                    ? '蜂窝网络下会继续下载任务'
                                    : '蜂窝网络下等待WIFI，恢复后自动继续',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textDim,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: downloads.allowCellularDownloads,
                      onChanged: downloads.available
                          ? (value) {
                              downloads
                                  .setAllowCellularDownloads(value)
                                  .catchError((Object error) {
                                debugPrint(
                                  '[downloads] failed to save cellular '
                                  'preference: $error',
                                );
                              });
                            }
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusMetric extends StatelessWidget {
  const _StatusMetric({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textDim,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            height: 20,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      );
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 31,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: AppColors.glassBorder,
      );
}

class _DownloadGroupCard extends StatefulWidget {
  const _DownloadGroupCard({
    super.key,
    required this.group,
    required this.downloads,
    required this.onPlay,
  });

  final DownloadGroup group;
  final DownloadManager downloads;
  final ValueChanged<DownloadTask> onPlay;

  @override
  State<_DownloadGroupCard> createState() => _DownloadGroupCardState();
}

class _DownloadGroupCardState extends State<_DownloadGroupCard> {
  late bool _expanded = widget.group.isActive;

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final image = group.item.posterUrl.isNotEmpty
        ? group.item.posterUrl
        : group.item.cardUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 54,
                      height: 76,
                      child: image.isEmpty
                          ? const ColoredBox(
                              color: AppColors.glass,
                              child: Icon(Icons.movie_outlined),
                            )
                          : CachedNetworkImage(
                              imageUrl: image,
                              fit: BoxFit.cover,
                              errorWidget: (context, url, error) =>
                                  const ColoredBox(
                                color: AppColors.glass,
                                child: Icon(Icons.movie_outlined),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '${group.sourceName} · '
                          '${group.completedCount}/${group.totalCount} 集'
                          '${group.isActive && widget.downloads.groupSpeed(group.key) > 0 ? ' · ${formatSpeed(widget.downloads.groupSpeed(group.key))}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textDim,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 9),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: group.progress,
                            minHeight: 4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Column(
              children: [
                const Divider(height: 1),
                for (final task in group.tasks)
                  _DownloadTaskRow(
                    task: task,
                    downloads: widget.downloads,
                    onPlay: () => widget.onPlay(task),
                  ),
              ],
            ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 180),
          ),
        ],
      ),
    );
  }
}

class _DownloadTaskRow extends StatelessWidget {
  const _DownloadTaskRow({
    required this.task,
    required this.downloads,
    required this.onPlay,
  });

  final DownloadTask task;
  final DownloadManager downloads;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              task.status == DownloadStatus.completed
                  ? Icons.check_circle_rounded
                  : task.status == DownloadStatus.failed
                      ? Icons.error_outline_rounded
                      : task.status == DownloadStatus.waitingForWifi
                          ? Icons.wifi_off_rounded
                          : Icons.downloading_rounded,
              size: 20,
              color: task.status == DownloadStatus.failed
                  ? Theme.of(context).colorScheme.error
                  : task.status == DownloadStatus.completed
                      ? AppColors.live
                      : task.status == DownloadStatus.waitingForWifi
                          ? AppColors.accent2
                          : AppColors.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.episodeTitle.isEmpty
                        ? '第 ${task.episodeIndex + 1} 集'
                        : task.episodeTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    switch (task.status) {
                      DownloadStatus.completed =>
                        '已完成 · ${formatBytes(task.receivedBytes)}',
                      DownloadStatus.downloading => defaultTargetPlatform ==
                                  TargetPlatform.iOS &&
                              task.isHls
                          ? '下载中 ${(task.progress * 100).round()}% · iOS 完成后可离线播放'
                          : '下载中 ${(task.progress * 100).round()}%',
                      DownloadStatus.queued => '等待下载',
                      DownloadStatus.waitingForWifi => '等待WIFI中',
                      DownloadStatus.paused => '已暂停',
                      DownloadStatus.failed =>
                        task.error.isEmpty ? '下载失败' : task.error,
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (task.status == DownloadStatus.completed ||
                (downloads.supportsPartialPlayback &&
                    task.playableMs >= DownloadManager.minPartialMs))
              IconButton(
                tooltip: '播放',
                visualDensity: VisualDensity.compact,
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            if (task.status == DownloadStatus.downloading ||
                task.status == DownloadStatus.queued ||
                task.status == DownloadStatus.waitingForWifi)
              IconButton(
                tooltip: '暂停',
                visualDensity: VisualDensity.compact,
                onPressed: () => downloads.pause(task.id),
                icon: const Icon(Icons.pause_rounded),
              ),
            if (task.status == DownloadStatus.paused ||
                task.status == DownloadStatus.failed)
              IconButton(
                tooltip: '继续',
                visualDensity: VisualDensity.compact,
                onPressed: () => downloads.resume(task.id),
                icon: const Icon(Icons.refresh_rounded),
              ),
            IconButton(
              tooltip: '删除',
              visualDensity: VisualDensity.compact,
              onPressed: () => downloads.remove(task.id),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      );
}

class _EmptyDownloads extends StatelessWidget {
  const _EmptyDownloads();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 72),
        child: Column(
          children: [
            Icon(Icons.download_for_offline_outlined, size: 56),
            SizedBox(height: 14),
            Text('还没有下载任务'),
            SizedBox(height: 6),
            Text('在播放页打开“下载”即可加入选集'),
          ],
        ),
      );
}
