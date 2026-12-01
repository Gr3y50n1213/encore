import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'avatar.dart';
import 'drag.dart';
import 'material.dart';
import 'menus.dart';
import 'playlist_cover.dart';
import 'press.dart';

export 'song_list.dart' show SongRow;

/// "41 min" or "1 hr 5 min" (Android `formatLength`).
String formatLength(int ms) {
  final min = (ms ~/ 60000).clamp(0, 1 << 31);
  return min >= 60 ? '${min ~/ 60} hr ${min % 60} min' : '$min min';
}

/// "3:41".
String formatTime(int ms) {
  final s = (ms ~/ 1000).clamp(0, 1 << 31);
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

String songsCount(int n) => n == 1 ? '1 song' : '$n songs';

/// Builds again only when the part of the player's state it shows changes: the
/// position moves twice a second, and a long list needn't follow it.
class PlayerSelect<T> extends StatefulWidget {
  const PlayerSelect({required this.player, required this.select, required this.builder, super.key});

  final PlayerController player;
  final T Function(PlaybackState state) select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<PlayerSelect<T>> createState() => _PlayerSelectState<T>();
}

class _PlayerSelectState<T> extends State<PlayerSelect<T>> {
  late T _shown;

  @override
  void initState() {
    super.initState();
    widget.player.state.addListener(_changed);
  }

  @override
  void didUpdateWidget(PlayerSelect<T> old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      old.player.state.removeListener(_changed);
      widget.player.state.addListener(_changed);
    }
  }

  void _changed() {
    if (widget.select(widget.player.state.value) != _shown) setState(() {});
  }

  @override
  void dispose() {
    widget.player.state.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _shown = widget.select(widget.player.state.value);
    return widget.builder(context, _shown);
  }
}

/// Builds again when anything of the player's state but its position changes: the
/// position moves twice a second, and only the progress line and the times show it.
class PlayerFaceBuilder extends StatelessWidget {
  const PlayerFaceBuilder({required this.player, required this.builder, super.key});

  final PlayerController player;
  final Widget Function(BuildContext context, PlaybackState state) builder;

  @override
  Widget build(BuildContext context) => PlayerSelect<Object>(
        player: player,
        select: (s) => (s.queue, s.playing, s.loading, s.problem, s.volume, s.normalise),
        builder: (context, _) => builder(context, player.state.value),
      );
}

/// Whether the time after the progress line counts down.
class TimeLeft extends Notifier<bool> {
  @override
  bool build() => ref.read(preferencesProvider).timeLeft;

  void toggle() {
    state = !state;
    ref.read(preferencesProvider).timeLeft = state;
  }
}

final timeLeftProvider = NotifierProvider<TimeLeft, bool>(TimeLeft.new);

/// The song's place, or its length, as "3:41", in a space that doesn't change as
/// the digits do. Builds again once a second. A click on the length shows what is
/// left instead, "-1:12", and back (section 22, the progress bar).
class PlayerTime extends ConsumerWidget {
  const PlayerTime({required this.player, this.length = false, this.align = TextAlign.start, this.fixed = true, super.key});

  final PlayerController player;
  final bool length;
  final TextAlign align;
  final bool fixed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = EncoreType.of(context).caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final left = length && ref.watch(timeLeftProvider);
    return PlayerSelect<(String, bool)>(
      player: player,
      select: (s) => (
        left
            // Whole seconds on both sides, so the two times always add up.
            ? '-${formatTime((s.durationMs ~/ 1000 - s.positionMs ~/ 1000) * 1000)}'
            : formatTime(length ? s.durationMs : s.positionMs),
        s.durationMs >= 3600000,
      ),
      builder: (context, shown) {
        Widget text = Text(shown.$1, maxLines: 1, softWrap: false, textAlign: align, style: style);
        if (fixed) {
          // The countdown's minus sign has its room from the start.
          final width = (shown.$2 ? 56.0 : 40.0) + (length ? 4 : 0);
          text = SizedBox(width: MediaQuery.textScalerOf(context).scale(width), child: text);
        }
        if (!length) return text;
        return Tooltip(
          message: left ? 'Show the length' : 'Show the time left',
          child: InkWell(
            key: const Key('time-length'),
            borderRadius: BorderRadius.circular(4),
            onTap: ref.read(timeLeftProvider.notifier).toggle,
            child: text,
          ),
        );
      },
    );
  }
}

/// Previous or Next held (board 09, item 6): it scans until let go. The control
/// inside keeps its click.
class HoldToScan extends StatelessWidget {
  const HoldToScan({required this.player, required this.forward, required this.child, super.key});

  final PlayerController player;
  final bool forward;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPressStart: (_) => player.startScan(forward: forward),
        onLongPressEnd: (_) => player.stopScan(),
        onLongPressCancel: player.stopScan,
        child: child,
      );
}

/// Tells how tall its child is, whenever that changes.
class HeightReport extends SingleChildRenderObjectWidget {
  const HeightReport({required this.onHeight, super.child, super.key});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _HeightReportBox(onHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _HeightReportBox).onHeight = onHeight;
}

class _HeightReportBox extends RenderProxyBox {
  _HeightReportBox(this.onHeight);

  ValueChanged<double> onHeight;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _told) return;
    _told = size.height;
    onHeight(size.height);
  }
}

/// A cover as a file on this computer, read again after a library sync.
final artworkProvider = FutureProvider.autoDispose.family<File?, ({ArtworkOf of, int id, int px})>(
  (ref, key) {
    ref.watch(syncProvider.select((s) => s.generation));
    return ref.watch(artworkStoreProvider).file(key.of, key.id, key.px);
  },
  retry: (_, _) => null,
);

/// A cover (`ArtworkStore`), or its placeholder while it comes and when there is
/// none.
class Artwork extends ConsumerWidget {
  const Artwork({
    required this.of,
    required this.id,
    required this.size,
    this.radius = 12,
    this.round = false,
    this.hasArtwork = true,
    super.key,
  });

  final ArtworkOf of;
  final int id;
  final double size;
  final double radius;
  final bool round;
  final bool hasArtwork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the server's picture of a playlist, which often repeats one album.
    if (of == ArtworkOf.playlist) return PlaylistCover(playlistId: id, size: size, radius: radius);
    final scheme = Theme.of(context).colorScheme;
    final shape = round ? BorderRadius.circular(size / 2) : BorderRadius.circular(radius);
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: shape),
      child: Center(
        child: Icon(
          of == ArtworkOf.artist ? Icons.person_rounded : Icons.music_note_rounded,
          size: size * 0.4,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    Widget child = placeholder;
    if (hasArtwork) {
      // Buckets, so one cover at nearby sizes is fetched once.
      final wanted = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
      final px = wanted <= 96 ? 96 : wanted <= 192 ? 192 : wanted <= 320 ? 320 : 640;
      final file = ref.watch(artworkProvider((of: of, id: id, px: px))).value;
      if (file != null) {
        child = ClipRRect(
          borderRadius: shape,
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            // Never decoded larger than the size it was asked for.
            cacheWidth: px,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => placeholder,
            frameBuilder: (context, image, frame, sync) => sync || frame != null ? image : placeholder,
          ),
        );
      }
    }
    return SizedBox(width: size, height: size, child: child);
  }
}

/// A connected button group (boards 06 and 24): the chosen item fully round and
/// filled, the others squared off toward their neighbours.
class ChoiceGroup<T> extends StatelessWidget {
  const ChoiceGroup({required this.options, required this.selected, required this.onSelect, this.height = 40, super.key});

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelect;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    final full = Radius.circular(height / 2);
    final facing = Radius.circular(EncoreSpace.facing);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Builder(builder: (context) {
              final (value, label) = options[i];
              final on = value == selected;
              final radius = on
                  ? BorderRadius.all(full)
                  : BorderRadius.horizontal(
                      left: i == 0 ? full : facing,
                      right: i == options.length - 1 ? full : facing,
                    );
              return Semantics(
                button: true,
                selected: on,
                inMutuallyExclusiveGroup: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    customBorder: RoundedRectangleBorder(borderRadius: radius),
                    onTap: on ? null : () => onSelect(value),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      height: height,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? scheme.inversePrimary : scheme.surfaceContainerHigh,
                        borderRadius: radius,
                      ),
                      child: Text(
                        label,
                        style: (on ? type.buttonLabelSelected : type.buttonLabel).copyWith(
                          color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// Filled and tonal buttons with the state shapes (section 22): round at rest,
/// tighter while pressed.
ButtonStyle encoreButtonStyle({required Color background, required Color foreground, double height = 48}) {
  return ButtonStyle(
    // Disabled, both fall back to the theme's greys: the foreground's own tints are
    // near white on a filled button and vanish into a light page.
    backgroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled) ? null : background,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.disabled) ? null : foreground,
    ),
    overlayColor: WidgetStateProperty.resolveWith((s) {
      if (s.contains(WidgetState.pressed)) return foreground.withValues(alpha: 0.12);
      if (s.contains(WidgetState.hovered)) return foreground.withValues(alpha: 0.08);
      if (s.contains(WidgetState.focused)) return foreground.withValues(alpha: 0.12);
      return null;
    }),
    minimumSize: WidgetStatePropertyAll(Size(64, height)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
    shape: WidgetStateProperty.resolveWith(
      (s) => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(s.contains(WidgetState.pressed) ? height * 0.19 : height / 2),
      ),
    ),
    elevation: const WidgetStatePropertyAll(0),
    animationDuration: const Duration(milliseconds: 150),
  );
}

/// The play button's shape rule (board 35): round when paused, a rounded square
/// (33 % of the height) while playing, tighter (19 %) while pressed; a spinner while
/// loading. The 8 % hover and 12 % pressed layers come from the theme.
class PlayButton extends StatefulWidget {
  const PlayButton({required this.playing, required this.onPressed, this.loading = false, this.size = 52, this.width, super.key});

  /// Between the large Previous and Next: their height, and wider by the Android
  /// app's share (112 to 88).
  const PlayButton.wide({required this.playing, required this.onPressed, this.loading = false, super.key})
      : size = 52,
        width = 86;

  final bool playing;
  final bool loading;
  final VoidCallback? onPressed;
  /// The height, and the width too unless [width] says otherwise.
  final double size;
  final double? width;

  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  bool _pressed = false;
  final _guard = PressGuard();

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final h = widget.size;
    final radius = _pressed
        ? h * 0.19
        : widget.playing
            ? h * 0.33
            : h / 2;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      toggled: widget.playing,
      label: widget.playing ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        width: widget.width ?? h,
        height: h,
        decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(radius)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
            onTap: switch (widget.onPressed) { null => null, final action => () => _guard.press(action) },
            onHighlightChanged: (v) => setState(() => _pressed = v),
            child: Center(
              child: widget.loading
                  ? SizedBox(
                      width: h * 0.42,
                      height: h * 0.42,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.onPrimary),
                    )
                  : Icon(
                      widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: scheme.onPrimary,
                      size: h * 0.5,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A page's large title with the profile button (board 05, item 1).
class PageTitleRow extends StatelessWidget {
  const PageTitleRow({required this.title, this.trailing, this.showProfile = true, super.key});

  final String title;
  final Widget? trailing;
  final bool showProfile;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, EncoreSpace.grid * 2, EncoreSpace.grid * 2, EncoreSpace.grid),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: type.pageTitle.copyWith(color: scheme.onSurface)),
            ),
          ),
          ?trailing,
          if (showProfile) const ProfileButton(),
        ],
      ),
    );
  }
}

/// The avatar: the profile's initials (board 14). It opens the profile and its
/// servers.
class ProfileButton extends ConsumerWidget {
  const ProfileButton({this.size = 40, super.key});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(appProvider.select((s) => s.profileId));
    // A picture changed on the Profiles page.
    ref.watch(profilePictureProvider);
    ProfileSummary? profile;
    try {
      profile = core.profiles().where((p) => p.active).firstOrNull;
    } on ApiError {
      profile = null;
    }
    return Tooltip(
      message: 'Profile and servers',
      child: Semantics(
        button: true,
        label: 'Profile and servers',
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showServers(context),
            child: ProfileAvatar(profile: profile, size: size),
          ),
        ),
      ),
    );
  }
}

/// The profile's servers: add one, sign in again, sign out. Profiles and Settings
/// come with stage D5.
Future<void> showServers(BuildContext context) {
  return showDialog<void>(context: context, builder: (context) => const _ServersDialog());
}

class _ServersDialog extends ConsumerStatefulWidget {
  const _ServersDialog();

  @override
  ConsumerState<_ServersDialog> createState() => _ServersDialogState();
}

class _ServersDialogState extends ConsumerState<_ServersDialog> {
  String? _problem;

  void _connect() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push('/connect?add=1'));
  }

  Future<void> _signOut(int sourceId) async {
    final problem = await ref.read(appProvider.notifier).signOut(sourceId);
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    ProfileSummary? profile;
    var servers = const <ServerRow>[];
    var problem = _problem;
    try {
      profile = core.profiles().where((p) => p.active).firstOrNull;
      servers = core.servers();
    } on ApiError catch (e) {
      problem ??= e.message;
    }
    return AlertDialog(
      title: Text(profile?.displayName ?? 'Servers', style: type.sectionHeader.copyWith(fontSize: 22)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in servers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.dns_rounded, color: scheme.onSurfaceVariant),
                  title: Text(s.name, style: type.listRowTitle),
                  subtitle: Text(
                    s.signedIn ? '${s.userName} · ${songsCount(s.songCount)}' : 'Signed out. Sign in again to play from it',
                    style: type.caption.copyWith(color: s.signedIn ? scheme.onSurfaceVariant : scheme.error),
                  ),
                  trailing: TextButton(
                    onPressed: s.signedIn ? () => _signOut(s.sourceId) : _connect,
                    child: Text(s.signedIn ? 'Sign out' : 'Sign in'),
                  ),
                ),
              if (problem != null) Text(problem, style: type.caption.copyWith(color: scheme.error)),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: scheme.surfaceContainerHighest,
                  child: Icon(Icons.add_rounded, color: scheme.onSurfaceVariant),
                ),
                title: Text('Add server', style: type.listRowTitle),
                onTap: _connect,
              ),
              for (final (label, icon, path) in const [
                ('Settings', Icons.settings_outlined, '/settings'),
                ('Profiles', Icons.people_alt_outlined, '/settings/profiles'),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: scheme.onSurfaceVariant),
                  title: Text(label, style: type.listRowTitle),
                  onTap: () {
                    final router = GoRouter.of(context);
                    Navigator.of(context).pop();
                    unawaited(router.push(path));
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => unawaited(ref.read(syncProvider.notifier).run()),
          child: const Text('Sync library'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {this.color, super.key});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, EncoreSpace.grid * 3, EncoreSpace.grid * 2, EncoreSpace.grid),
      child: Semantics(
        header: true,
        child: Text(text, style: type.sectionHeader.copyWith(color: color ?? Theme.of(context).colorScheme.onSurface)),
      ),
    );
  }
}

/// Board 20's empty state: a title and one line.
class EmptyState extends StatelessWidget {
  const EmptyState(this.title, this.line, {this.action, super.key});

  final String title;
  final String line;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.all(EncoreSpace.grid * 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: type.sectionHeader.copyWith(color: scheme.onSurface), textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(line, style: type.body.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

/// Board 06: "Syncing: top row with count and a thin progress line, content stays usable."
class SyncRow extends ConsumerWidget {
  const SyncRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (!sync.running && sync.problem == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sync.running) ...[
            Text(
              sync.total > 0 ? 'Indexing ${_n(sync.done)} of ${_n(sync.total)}' : 'Syncing your library',
              style: type.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: sync.total > 0 ? (sync.done / sync.total).clamp(0.0, 1.0) : null,
                minHeight: 3,
              ),
            ),
          ] else
            Text(sync.problem!, style: type.caption.copyWith(color: scheme.error)),
        ],
      ),
    );
  }

  static String _n(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}

/// A row with hover and focus, the playing row tonal (board 30, item 3).
class EncoreRow extends StatelessWidget {
  const EncoreRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.semanticLabel,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.songRowTitle.copyWith(color: selected ? scheme.onSecondaryContainer : scheme.onSurface),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.body.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An album as a tile: the cover, the title, the artist. A click opens it.
class AlbumTile extends ConsumerWidget {
  const AlbumTile({required this.album, required this.onTap, this.size = 160, super.key});

  final AlbumSummary album;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A tile is dragged as its songs; a drop onto it is refused, with the reason.
    return DropZone(
      place: DropPlace.album(album.id, album.title),
      child: DragSource(
        load: () {
          final core = ref.read(coreProvider);
          return DragLoad(
            songs: () => albumSongs(core, album.id),
            label: album.title,
            art: (of: ArtworkOf.album, id: album.id),
          );
        },
        child: ContextMenuRegion(
          actions: (context) => albumActions(context, ref, album),
          child: MediaTile(
            title: album.title,
            subtitle: album.artist,
            onTap: onTap,
            size: size,
            art: HoverPlay(
              label: 'Play ${album.title}',
              onPlay: () {
                final songs = albumSongs(ref.read(coreProvider), album.id);
                if (songs.isEmpty) return;
                ref.read(playerProvider).playSongs(songs, 0, StartedFrom.album, contextId: '${album.id}');
              },
              child: Artwork(of: ArtworkOf.album, id: album.id, size: size, radius: 16, hasArtwork: album.hasArtwork),
            ),
          ),
        ),
      ),
    );
  }
}

/// A cover that shows a play button while the pointer is on it (board 30, item 6).
class HoverPlay extends StatefulWidget {
  const HoverPlay({required this.label, required this.onPlay, required this.child, super.key});

  final String label;
  final VoidCallback onPlay;
  final Widget child;

  @override
  State<HoverPlay> createState() => _HoverPlayState();
}

class _HoverPlayState extends State<HoverPlay> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Stack(
        children: [
          widget.child,
          if (_over)
            Positioned(
              right: 8,
              bottom: 8,
              child: Semantics(
                button: true,
                label: widget.label,
                child: Material(
                  key: const Key('hover-play'),
                  color: scheme.primary,
                  shape: const CircleBorder(),
                  elevation: 3,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onPlay,
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(Icons.play_arrow_rounded, color: scheme.onPrimary),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MediaTile extends StatelessWidget {
  const MediaTile({required this.title, required this.subtitle, required this.art, required this.onTap, this.size = 160, super.key});

  final String title;
  final String subtitle;
  final Widget art;
  final VoidCallback onTap;
  final double size;

  /// The height a row of tiles needs: the art, then two lines at the reader's text
  /// size.
  static double rowHeight(BuildContext context, double art) => art + 10 + MediaQuery.textScalerOf(context).scale(42);

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              art,
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.tileTitle.copyWith(color: scheme.onSurface)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.tileSubtitle.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reads a long list from a synchronous core call a page at a time.
class Paged<T> {
  Paged(this._fetch, {this.pageSize = 200});

  final List<T> Function(int offset, int limit) _fetch;
  final int pageSize;
  final List<T> items = [];
  bool _done = false;

  bool get done => _done;

  /// Makes sure `index` is loaded when the list has that many; true when it grew.
  bool ensure(int index) {
    var grew = false;
    while (!_done && index >= items.length) {
      final page = _fetch(items.length, pageSize);
      items.addAll(page);
      grew = grew || page.isNotEmpty;
      if (page.length < pageSize) _done = true;
    }
    return grew;
  }
}
