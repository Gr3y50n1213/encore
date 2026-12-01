import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import 'components.dart';
import 'home_screen.dart' show Mosaic;
import 'material.dart';

/// A playlist's cover wherever it shows: the mix of its albums the core names
/// (`playlist_cover`), as on the phone; the placeholder note when it is empty.
class PlaylistCover extends ConsumerWidget {
  const PlaylistCover({required this.playlistId, required this.size, this.radius = 12, super.key});

  final int playlistId;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    // Its songs change with a sync and with every playlist edit.
    ref.watch(syncProvider.select((s) => s.generation));
    ref.watch(playlistsProvider);
    var ids = const <int>[];
    try {
      ids = [for (final id in core.playlistCover(playlistId: playlistId)) id.toInt()];
    } on ApiError {
      // Gone from the library: the placeholder.
    }
    return ids.isEmpty
        ? Artwork(of: ArtworkOf.song, id: 0, size: size, radius: radius, hasArtwork: false)
        : Mosaic(songIds: ids, size: size, radius: radius);
  }
}
