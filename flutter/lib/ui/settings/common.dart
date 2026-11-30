import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../theme/encore_theme.dart';
import '../material.dart';
import '../toast.dart';

/// A settings page: Back, its title and its rows, kept to a readable width.
class SettingsPage extends StatelessWidget {
  const SettingsPage({required this.title, required this.children, this.back = true, super.key});

  final String title;
  final bool back;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
                    child: Row(
                      children: [
                        if (back)
                          IconButton(
                            tooltip: 'Back',
                            onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(title, style: type.pageTitle.copyWith(color: scheme.onSurface)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...children,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A group's name.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: EncoreType.of(context).groupLabel.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

/// A sentence under a row or a group.
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {this.error = false, super.key});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(
        text,
        style: EncoreType.of(context).caption.copyWith(color: error ? scheme.error : scheme.onSurfaceVariant),
      ),
    );
  }
}

/// A row that opens something or does something.
class SettingsRow extends StatelessWidget {
  const SettingsRow(
    this.title, {
    this.line,
    this.icon,
    this.onTap,
    this.trailing,
    this.leading,
    this.destructive = false,
    super.key,
  });

  /// Instead of the icon.
  final Widget? leading;

  final String title;
  final String? line;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: leading ??
          (icon == null ? null : Icon(icon, color: destructive ? scheme.error : scheme.onSurfaceVariant)),
      title: Text(title, style: type.listRowTitle.copyWith(color: destructive ? scheme.error : scheme.onSurface)),
      subtitle: line == null ? null : Text(line!, style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch(this.title, {required this.value, required this.onChanged, this.line, super.key});

  final String title;
  final String? line;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Text(title, style: type.listRowTitle.copyWith(color: scheme.onSurface)),
      subtitle: line == null ? null : Text(line!, style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// A choice from a short list, on one row.
class SettingsChoice<T> extends StatelessWidget {
  const SettingsChoice(
    this.title, {
    required this.value,
    required this.choices,
    required this.onChanged,
    this.line,
    super.key,
  });

  final String title;
  final String? line;
  final T value;
  final Map<T, String> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      title,
      line: line,
      trailing: DropdownButton<T>(
        value: value,
        underline: const SizedBox.shrink(),
        items: [for (final c in choices.entries) DropdownMenuItem(value: c.key, child: Text(c.value))],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

/// A core read, or null when it refuses (no profile, Guest).
T? tryRead<T>(T Function() read) {
  try {
    return read();
  } on ApiError {
    return null;
  }
}

/// Runs a core call, saying `done` after it or the core's sentence when refused.
Future<bool> run(WidgetRef ref, FutureOr<void> Function() call, {String? done}) async {
  final toast = ref.read(toastProvider);
  try {
    await call();
  } on ApiError catch (e) {
    toast.show(e.message);
    return false;
  }
  if (done != null) toast.show(done);
  return true;
}

/// Shows a controller's sentence, when it gave one.
void say(WidgetRef ref, String? problem) {
  if (problem != null) ref.read(toastProvider).show(problem);
}

/// "just now", "5 min ago", "3 h ago", "2 days ago".
String ago(int utcMs, [DateTime? now]) {
  final minutes = (now ?? DateTime.now()).difference(DateTime.fromMillisecondsSinceEpoch(utcMs)).inMinutes;
  if (minutes < 1) return 'just now';
  if (minutes < 60) return '$minutes min ago';
  if (minutes < 60 * 24) return '${minutes ~/ 60} h ago';
  final days = minutes ~/ (60 * 24);
  return days == 1 ? '1 day ago' : '$days days ago';
}

/// "0 MB", "512 MB", "1.5 GB".
String bytesWords(BigInt bytes) {
  final mb = bytes.toDouble() / (1024 * 1024);
  if (mb < 1024) return '${mb.round()} MB';
  return '${(mb / 1024).toStringAsFixed(1)} GB';
}

/// A short text (a PIN, an address, a path). Null when cancelled or empty.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  required String yes,
  String? line,
  String start = '',
  bool secret = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _TextDialog(title: title, label: label, yes: yes, line: line, start: start, secret: secret),
  );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.label,
    required this.yes,
    required this.line,
    required this.start,
    required this.secret,
  });

  final String title;
  final String label;
  final String yes;
  final String? line;
  final String start;
  final bool secret;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.start);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final v = _text.text.trim();
    Navigator.of(context).pop(v.isEmpty ? null : v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.line != null) ...[Text(widget.line!), const SizedBox(height: 12)],
            TextField(
              key: const Key('ask-text'),
              controller: _text,
              autofocus: true,
              obscureText: widget.secret,
              decoration: InputDecoration(labelText: widget.label),
              onSubmitted: (_) => _done(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _done, child: Text(widget.yes)),
      ],
    );
  }
}
