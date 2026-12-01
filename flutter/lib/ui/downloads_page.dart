import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import 'components.dart';
import 'dialogs.dart';
import 'material.dart';
import 'menus.dart';
import 'settings/common.dart';
import 'settings/settings_pages.dart';

/// Board 17, item 3: what is saved on this computer, and the choices about it.
class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(downloadsProvider);
    final downloads = ref.read(downloadsProvider.notifier);
    final core = ref.watch(coreProvider);
    final overview = tryRead(core.downloadsOverview);
    if (overview == null) {
      return const SettingsPage(title: 'Downloads', children: [SettingsNote("Downloads aren't available here.")]);
    }
    final settings = overview.settings;
    final active = ui.progress ?? overview.active;
    final waiting = overview.queued > 0 ? stopWords(ui.stop ?? overview.stop) : null;
    void change(DownloadSettings s) => say(ref, downloads.setSettings(s));
    DownloadSettings copy({
      StreamQuality? quality,
      BigInt? limit,
      bool noLimit = false,
      bool? removeUnplayed,
      bool? likedSongs,
      bool? smartDownloads,
    }) =>
        DownloadSettings(
          quality: quality ?? settings.quality,
          wifiOnly: settings.wifiOnly,
          limitBytes: noLimit ? null : (limit ?? settings.limitBytes),
          removeUnplayed: removeUnplayed ?? settings.removeUnplayed,
          likedSongs: likedSongs ?? settings.likedSongs,
          smartDownloads: smartDownloads ?? settings.smartDownloads,
          cacheLimitBytes: settings.cacheLimitBytes,
        );
    final gb = BigInt.from(1024 * 1024 * 1024);
    final limit = settings.limitBytes == null ? 0 : (settings.limitBytes! ~/ gb).toInt();
    return SettingsPage(
      title: 'Downloads',
      children: [
        SettingsRow(
          '${songsCount(overview.songCount)} saved',
          line: [
            '${bytesWords(overview.usedBytes)} used',
            if (overview.queued > 0) '${overview.queued} waiting',
            if (overview.failed > 0) '${overview.failed} failed',
            if (!ui.online) 'Offline',
          ].join(' · '),
          icon: Icons.download_done_rounded,
        ),
        if (active != null)
          SettingsRow(
            active.songTitle,
            line: '${active.itemTitle} · ${active.songsDone} of ${active.songsTotal}',
            icon: Icons.downloading_rounded,
          ),
        if (waiting != null) SettingsNote(waiting),
        if (overview.failed > 0)
          SettingsRow('Retry failed downloads', icon: Icons.refresh_rounded, onTap: () => say(ref, downloads.retry())),
        if (overview.items.isEmpty)
          const SettingsNote('Nothing downloaded. Choose Download in the menu of a song, album, playlist or mix.'),
        for (final item in overview.items)
          SettingsRow(
            item.title,
            key: ValueKey('download-${item.target.kind.name}-${item.target.id}-${item.target.mixId}'),
            line: [itemWords(item), bytesWords(item.bytes), ?item.error].join(' · '),
            icon: switch (item.state) {
              DownloadState.saved => Icons.download_done_rounded,
              DownloadState.failed => Icons.error_outline_rounded,
              DownloadState.paused => Icons.pause_circle_outline_rounded,
              _ => Icons.downloading_rounded,
            },
            trailing: MoreButton(
              tooltip: 'Manage ${item.title}',
              actions: (context) => [
                if (item.state == DownloadState.paused)
                  MenuAction('Resume', () => say(ref, downloads.pause(item.target, false)))
                else if (item.state != DownloadState.saved)
                  MenuAction('Pause', () => say(ref, downloads.pause(item.target, true))),
                MenuAction('Remove download', () => say(ref, downloads.remove(item.target)), destructive: true),
              ],
            ),
          ),
        const SettingsGroup('Choices'),
        SettingsChoice<StreamQuality>(
          'Download quality',
          value: settings.quality,
          choices: qualityWords,
          onChanged: (q) => change(copy(quality: q)),
        ),
        SettingsChoice<int>(
          'Storage limit',
          value: limit,
          choices: {
            0: 'None',
            for (final n in {2, 5, 10, 20, 50, if (limit > 0) limit}.toList()..sort()) n: '$n GB',
          },
          onChanged: (n) => change(n == 0 ? copy(noLimit: true) : copy(limit: gb * BigInt.from(n))),
        ),
        SettingsSwitch(
          'Download Liked Songs',
          value: settings.likedSongs,
          onChanged: (on) => change(copy(likedSongs: on)),
        ),
        SettingsSwitch(
          'Smart downloads',
          line: 'Keeps your pinned mixes, up to 2 GB',
          value: settings.smartDownloads,
          onChanged: (on) => change(copy(smartDownloads: on)),
        ),
        SettingsSwitch(
          "Remove downloads you haven't played",
          value: settings.removeUnplayed,
          onChanged: (on) => change(copy(removeUnplayed: on)),
        ),
        const SettingsNote('Downloads run while the app is open.'),
        if (overview.items.isNotEmpty)
          SettingsRow(
            'Remove all downloads',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onTap: () async {
              final yes = await confirm(
                context,
                title: 'Remove all downloads?',
                line: 'The saved files are deleted from this computer. Your library and server stay as they are.',
                yes: 'Remove all',
                destructive: true,
              );
              if (yes) say(ref, downloads.removeAll());
            },
          ),
      ],
    );
  }
}

String itemWords(DownloadedItem item) => switch (item.state) {
      DownloadState.saved => 'Saved, ${songsCount(item.total)}',
      DownloadState.waiting => '${item.saved} of ${item.total} saved',
      DownloadState.downloading => 'Downloading, ${item.saved} of ${item.total} saved',
      DownloadState.paused => 'Paused, ${item.saved} of ${item.total} saved',
      DownloadState.failed => '${item.failed} failed, ${item.saved} of ${item.total} saved',
    };

/// Why songs wait, or null when there is nothing to say.
String? stopWords(DownloadStop? stop) => switch (stop) {
      DownloadStop.waitingForWifi => 'Waiting for Wi-Fi',
      DownloadStop.offline => 'Waiting for the network',
      DownloadStop.serverUnreachable => "Waiting: the server can't be reached",
      DownloadStop.signInNeeded => 'Sign in again to carry on downloading',
      DownloadStop.storageLimit => 'The storage limit is reached',
      DownloadStop.lowSpace => 'This computer is low on space',
      _ => null,
    };

/// The mark beside a song that is saved, waiting or failed.
class DownloadBadge extends ConsumerWidget {
  const DownloadBadge({required this.songId, super.key});

  final int songId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mark = ref.watch(downloadsProvider.select((d) => d.saved(songId)
        ? 1
        : d.failed(songId)
            ? 3
            : d.pending(songId)
                ? 2
                : 0));
    if (mark == 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final (icon, words, color) = switch (mark) {
      1 => (Icons.download_done_rounded, 'Downloaded', scheme.primary),
      2 => (Icons.downloading_rounded, 'Waiting to download', scheme.onSurfaceVariant),
      _ => (Icons.error_outline_rounded, "Couldn't download", scheme.error),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Icon(icon, size: 16, color: color, semanticLabel: words),
    );
  }
}

/// "Offline" over the pages while there is no network.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(downloadsProvider.select((d) => d.online))) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            const Expanded(child: Text("Offline. Showing what's downloaded.")),
          ],
        ),
      ),
    );
  }
}
