import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/app_state.dart';
import '../../services/backup_service.dart';
import '../../services/saved_file.dart';
import '../../services/time_format.dart';
import '../friends_screen.dart';

String _when(BuildContext context, DateTime t) =>
    '${formatNearDay(t)} ${formatClockOf(context, t)}';

/// "Off", "today 14:05"... for the Settings row.
String backupSummary(BuildContext context, BackupService b) {
  final at = b.savedAt;
  if (b.later || b.question != null) return 'Waiting for you';
  if (!b.on) return 'Off';
  return at == null ? 'Not saved yet' : _when(context, at);
}

/// Asks [q] and carries out the answer.
Future<void> askBackupQuestion(
    BuildContext context, BackupService b, BackupQuestion q) async {
  final remote = q.remote;
  final when = remote == null ? '' : _when(context, remote.savedAt);
  // What it says, the safe answer, and the one that acts.
  final (title, text, no, yes) = switch (q) {
    BackupQuestion(remote: null) => (
        'Back up to your account?',
        'Saves your habits, streaks, alarms, limits, block notes and settings, '
            'so a new install can pick up where you left off.\n\n'
            'Other users can\'t read it, but the person who runs PushBack\'s '
            'server could. Your usage, morning notes and Shield keywords stay '
            'on this phone.',
        'No thanks',
        'Back up',
      ),
    BackupQuestion(hasOwnData: false) => (
        'Restore your backup?',
        'Saved $when. Brings back your habits, streaks, alarms, limits, block '
            'notes and settings, and keeps backing them up.',
        'Not now',
        'Restore',
      ),
    _ => (
        'Which data do you want to keep?',
        'Your account has a backup from $when, and this phone has data of its '
            'own. The one you don\'t keep is replaced.\n\n'
            'Firm and Locked limits on this phone stay either way.',
        'Keep this phone\'s',
        'Use the backup',
      ),
  };
  final choose = remote != null && q.hasOwnData;
  final yesChosen = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Text(text)),
      actions: [
        if (choose)
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Not now')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        if (choose)
          TextButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(yes))
        else
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  if (yesChosen == null || (!yesChosen && remote != null && !choose)) {
    b.askLater();
    return;
  }
  if (remote == null && !yesChosen) {
    b.decline(q);
    return;
  }
  final String message;
  if (remote != null && yesChosen) {
    message = await b.restore(q);
  } else {
    message = await b.keepPhone(q) ?? 'Backed up.';
  }
  if (context.mounted) _snack(context, message);
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

/// Loads a saved file, asking for its password first. True when it was loaded.
Future<bool> loadSavedFile(BuildContext context, SavedFile file) async {
  final app = context.read<AppState>();
  final chosen = await file.choose();
  if (!context.mounted) return false;
  final bytes = chosen.bytes;
  if (bytes == null) {
    if (chosen.error != null) _snack(context, chosen.error!);
    return false;
  }
  SavedData? data;
  String? error;
  await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PasswordDialog(
      title: 'Password of the file',
      action: 'Open',
      onPassword: (p) async {
        final r = await file.open(bytes, p);
        if (r.wrongPassword) return r.error;
        data = r.data;
        error = r.error;
        return null;
      },
    ),
  );
  if (!context.mounted) return false;
  final d = data;
  if (d == null) {
    if (error != null) _snack(context, error!);
    return false;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Load this file?'),
      content: SingleChildScrollView(
        child: Text(
            'Saved ${_when(ctx, d.savedAt)}. It replaces the habits, streaks, '
            'alarms, gym results and settings on this phone.\n\n'
            'Notes, Shield keywords and usage are added to what is here. '
            'Firm and Locked limits on this phone stay.'),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Load')),
      ],
    ),
  );
  if (ok != true) return false;
  final message = await file.load(app, d);
  if (context.mounted) _snack(context, message.text);
  return message.loaded;
}

/// Settings → Backup.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key, this.service, this.file = const SavedFile()});

  /// Tests replace it.
  final BackupService? service;
  final SavedFile file;

  Future<void> _delete(BuildContext context, BackupService b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your backup?'),
        content: const Text(
            'Removes it from your account and turns the backup off. Everything on this phone stays.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Palette.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete backup'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final error = await b.delete();
    if (context.mounted) _snack(context, error ?? 'Backup deleted.');
  }

  Future<void> _saveFile(BuildContext context) async {
    final app = context.read<AppState>();
    String? message;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordDialog(
        title: 'Choose a password',
        text: 'The file holds everything, also your Shield keywords and the '
            'websites you visited, so it is locked with a password. '
            'Without it nobody can open the file, and it can\'t be reset.',
        action: 'Save',
        repeat: true,
        onPassword: (p) async {
          message = await file.save(app, p);
          return null;
        },
      ),
    );
    if (done == true && message != null && context.mounted) {
      _snack(context, message!);
    }
  }

  Future<void> _saveNow(BuildContext context, BackupService b) async {
    final error = await b.save(force: true);
    if (context.mounted) _snack(context, error ?? 'Backed up.');
  }

  @override
  Widget build(BuildContext context) {
    final b = service ?? BackupService.instance;
    return Scaffold(
      body: ListenableBuilder(
        listenable: b,
        builder: (context, _) {
          final at = b.savedAt;
          final undecided = b.later || b.question != null;
          return CollapsingPage(title: 'Backup', slivers: [
            SliverToBoxAdapter(
              child: !b.signedIn
                  ? RowGroup(children: [
                      const ListTile(
                        title: Text('Sign in to back up'),
                        subtitle: Text(
                            'A new install can then bring everything back.'),
                      ),
                      ActionRow(
                        icon: Icons.login_sharp,
                        title: 'Sign in with Google',
                        onTap: () => signInAndReport(context),
                      ),
                    ])
                  : RowGroup(children: [
                      SwitchRow(
                        title: 'Back up to your account',
                        subtitle: 'Saved shortly after every change',
                        value: b.on,
                        enabled: !b.busy,
                        onChanged: (v) => unawaited(b.setOn(v)),
                      ),
                      if (undecided)
                        ActionRow(
                          icon: Icons.help_sharp,
                          title: 'Choose what to keep',
                          subtitle: 'Nothing is saved until you do',
                          onTap: b.busy ? null : () => unawaited(b.askNow()),
                        ),
                      if (b.on)
                        ListTile(
                          title: Text(b.busy
                              ? 'Saving…'
                              : 'Last saved: ${at == null ? 'never' : _when(context, at)}'),
                          subtitle: b.error == null || b.busy
                              ? null
                              : Text(b.error!,
                                  style: const TextStyle(
                                      color: Palette.negative)),
                        )
                      else if (b.error != null)
                        ListTile(title: Text(b.error!)),
                      if (b.on)
                        ActionRow(
                          icon: Icons.backup_sharp,
                          title: 'Back up now',
                          onTap: b.busy ? null : () => _saveNow(context, b),
                        ),
                      ActionRow(
                        icon: Icons.delete_sharp,
                        title: 'Delete backup',
                        destructive: true,
                        onTap: b.busy ? null : () => _delete(context, b),
                      ),
                    ]),
            ),
            const SliverToBoxAdapter(
              child: _Hint(
                  'Not in the account: app and website usage, morning notes and Shield keywords. A file has those too.'),
            ),
            SliverToBoxAdapter(
              child: RowGroup(children: [
                ActionRow(
                  icon: Icons.save_sharp,
                  title: 'Save everything to a file',
                  subtitle: 'Locked with a password you choose',
                  onTap: () => _saveFile(context),
                ),
                ActionRow(
                  icon: Icons.file_open_sharp,
                  title: 'Load a file',
                  subtitle: 'For a new phone or a new install',
                  onTap: () => loadSavedFile(context, file),
                ),
              ]),
            ),
            const SliverToBoxAdapter(
              child: _Hint(
                  'In neither: sounds you added, Android permissions and your sign-in.'),
            ),
          ]);
        },
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Space.gutter),
        child: Text(text,
            style: const TextStyle(fontSize: 14, color: Palette.textMuted)),
      );
}

/// Asks for a password and stays open while it is used. [onPassword] returns
/// why it has to be typed again, or null when done.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog(
      {required this.title,
      required this.action,
      required this.onPassword,
      this.text,
      this.repeat = false});
  final String title;
  final String? text;
  final String action;

  /// A new password: typed twice, and not too short.
  final bool repeat;
  final Future<String?> Function(String password) onPassword;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  static const _shortest = 8;
  final _first = TextEditingController(), _second = TextEditingController();
  bool _show = false, _busy = false;
  String? _error, _secondError;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final p = _first.text;
    setState(() {
      _error = p.isEmpty || (widget.repeat && p.length < _shortest)
          ? (widget.repeat ? 'At least $_shortest characters' : 'Type the password')
          : null;
      _secondError =
          widget.repeat && _second.text != p ? 'Not the same password' : null;
      _busy = _error == null && _secondError == null;
    });
    if (!_busy) return;
    final again = await widget.onPassword(p);
    if (!mounted) return;
    if (again == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = again;
    });
  }

  Widget _field(TextEditingController c, String label, String? error,
          {bool last = true}) =>
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: TextField(
          controller: c,
          autofocus: c == _first,
          enabled: !_busy,
          obscureText: !_show,
          enableSuggestions: false,
          autocorrect: false,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onSubmitted: last ? (_) => _submit() : null,
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            errorMaxLines: 2,
            suffixIcon: c != _first
                ? null
                : IconButton(
                    tooltip: _show ? 'Hide password' : 'Show password',
                    icon: Icon(_show
                        ? Icons.visibility_off_sharp
                        : Icons.visibility_sharp),
                    onPressed: () => setState(() => _show = !_show),
                  ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text(widget.title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.text != null) Text(widget.text!),
                _field(_first, 'Password', _error, last: !widget.repeat),
                if (widget.repeat)
                  _field(_second, 'Password again', _secondError),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'One moment…' : widget.action)),
          ],
        ),
      );
}
