import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where files the person asks for are saved: their own Documents and Pictures
/// folders, each with an Encore folder. Tests give temporary ones.
class UserFolders {
  const UserFolders({this.base, this.environment});

  /// Replaces the home folder (tests).
  final Directory? base;
  final Map<String, String>? environment;

  Directory documents() => _in('Documents', 'XDG_DOCUMENTS_DIR');
  Directory pictures() => _in('Pictures', 'XDG_PICTURES_DIR');

  Directory _in(String name, String xdg) {
    final env = environment ?? Platform.environment;
    final root = base;
    final s = Platform.pathSeparator;
    if (root != null) return Directory('${root.path}$s$name${s}Encore');
    final set = env[xdg];
    if (set != null && set.isNotEmpty) return Directory('$set${s}Encore');
    final home = (Platform.isWindows ? env['USERPROFILE'] : env['HOME']) ?? '.';
    return Directory('$home$s$name${s}Encore');
  }
}

final foldersProvider = Provider<UserFolders>((ref) => const UserFolders());
