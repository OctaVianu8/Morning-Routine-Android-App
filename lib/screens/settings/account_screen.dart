import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/backup_service.dart';
import '../../services/social/social_service.dart';
import '../friends_screen.dart';

/// Settings → Account: sign-in, display name, sign-out and account deletion.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  void _snack(BuildContext context, String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _editName(BuildContext context, SocialProfile p) async {
    final controller = TextEditingController(text: p.displayName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Display name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final t = controller.text.trim();
              if (t.isEmpty || t.length > 40) return;
              Navigator.pop(ctx, t);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && name != p.displayName) {
      await SocialService.instance.setDisplayName(name);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
            'Deletes your account, backup, friends and shared data from the server. Your alarms and habits stay on this phone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Palette.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    // First, and in turn with the saves, so none can put it back.
    final done = await BackupService.instance.delete() == null &&
        await SocialService.instance.deleteAccount();
    if (!context.mounted) return;
    _snack(
        context,
        done
            ? 'Account deleted'
            : 'Could not delete the account. Check your connection and try again.');
  }

  Future<void> _signOut(BuildContext context) async {
    final backup = BackupService.instance;
    if (backup.on) {
      _snack(context, 'Saving your backup…');
      final error = await backup.save();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (error != null) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Sign out without a backup?'),
            content: Text(
                '$error Your latest changes are only on this phone. If you uninstall the app now, they are lost.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Palette.negative),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Sign out anyway'),
              ),
            ],
          ),
        );
        if (ok != true) return;
      }
    }
    await SocialService.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder<SocialProfile?>(
        valueListenable: SocialService.instance.profile,
        builder: (context, p, _) => CollapsingPage(
          title: 'Account',
          slivers: [
            SliverToBoxAdapter(
              child: p == null
                  ? const SignInPitch()
                  : RowGroup(children: [
                      ValueRow(
                        title: 'Display name',
                        value: p.displayName,
                        onTap: () => _editName(context, p),
                      ),
                      if (p.email != null)
                        ListTile(
                          title: const Text('Email'),
                          trailing:
                              Text(p.email!, style: TypeScale.value),
                        ),
                      ListTile(
                        title: const Text('Friend code'),
                        trailing:
                            Text(p.friendCode, style: TypeScale.value),
                      ),
                      ActionRow(
                        icon: Icons.logout_sharp,
                        title: 'Sign out',
                        onTap: () => _signOut(context),
                      ),
                      ActionRow(
                        icon: Icons.delete_sharp,
                        title: 'Delete account',
                        destructive: true,
                        onTap: () => _delete(context),
                      ),
                    ]),
            ),
          ],
        ),
      ),
    );
  }
}
