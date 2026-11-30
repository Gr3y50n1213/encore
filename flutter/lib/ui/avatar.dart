// A profile's circle (boards 05 and 14), as the Android app draws it: the picture
// chosen here (a file), else the media server's, else the initials.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import 'material.dart';

/// A server's user picture, asked once a run for each address.
final _serverPicture = FutureProvider.family<ImageProvider?, String>(
  (ref, url) async {
    try {
      // Through the core: the server's trusted certificate, and the connection counted.
      final bytes = await ref.watch(coreProvider).fetchImage(url: url, headers: const []);
      return bytes.isEmpty ? null : MemoryImage(bytes);
    } on ApiError {
      return null;
    }
  },
  retry: (_, _) => null,
);

class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({required this.profile, this.size = 40, super.key});

  final ProfileSummary? profile;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    final url = profile?.avatarUrl;
    ImageProvider? picture;
    if (url != null) {
      final address = Uri.tryParse(url);
      picture = address?.scheme == 'file'
          ? FileImage(File.fromUri(address!))
          : ref.watch(_serverPicture(url)).value;
    }
    final initials = Center(
      child: Text(
        profile?.initials ?? 'You',
        style: type.buttonLabelSelected.copyWith(color: scheme.onPrimaryContainer),
      ),
    );
    return ClipOval(
      child: ColoredBox(
        color: scheme.primaryContainer,
        child: SizedBox(
          width: size,
          height: size,
          child: picture == null
              ? initials
              : Image(
                  image: picture,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => initials,
                ),
        ),
      ),
    );
  }
}

/// The middle square of a picture, no larger than `side`, as a PNG
/// (`set_profile_avatar` takes it already cut). Null: not a picture.
Future<List<int>?> squarePicture(List<int> bytes, {int side = 512}) async {
  ui.Image? whole;
  try {
    final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
    whole = (await codec.getNextFrame()).image;
    codec.dispose();
  } on Object {
    return null;
  }
  final cut = whole.width < whole.height ? whole.width : whole.height;
  final out = cut < side ? cut : side;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    whole,
    Rect.fromLTWH((whole.width - cut) / 2, (whole.height - cut) / 2, cut.toDouble(), cut.toDouble()),
    Rect.fromLTWH(0, 0, out.toDouble(), out.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final square = await picture.toImage(out, out);
  final data = await square.toByteData(format: ui.ImageByteFormat.png);
  whole.dispose();
  square.dispose();
  picture.dispose();
  return data?.buffer.asUint8List();
}
