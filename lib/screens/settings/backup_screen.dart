import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/backup_service.dart';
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
            'Other users can\'t read it, but the person who runs MorningGlory\'s '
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

/// Settings → Backup.
class BackupScreen extends StatelessWidget {
  const BackupScreen({super.key, this.service});

  /// Tests replace it.
  final BackupService? service;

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
              child: Padding(
                padding: EdgeInsets.all(Space.gutter),
                child: Text(
                  'Not in the backup: app and website usage, morning notes, Shield keywords, sounds you added and Android permissions.',
                  style: TextStyle(fontSize: 14, color: Palette.textMuted),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
