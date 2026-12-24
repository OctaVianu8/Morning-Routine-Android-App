import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../design/habit_icons.dart';
import '../services/habit_runner.dart';
import '../services/social/social_service.dart';
import '../services/time_format.dart';

void _snack(BuildContext context, String message) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(content: Text(message)));
}

/// Runs the Google sign-in and reports problems. Cancelling is silent.
/// True when signed in.
Future<bool> signInAndReport(BuildContext context) async {
  final result = await SocialService.instance.signInWithGoogle();
  if (!context.mounted) return result == SignInResult.signedIn;
  switch (result) {
    case SignInResult.signedIn:
    case SignInResult.cancelled:
      break;
    case SignInResult.unavailable:
      _snack(context,
          'Sign-in is not available. Check your connection and Google Play services.');
    case SignInResult.error:
      _snack(context, 'Sign-in failed. Please try again.');
  }
  return result == SignInResult.signedIn;
}

/// The signed-out pitch, shared by the Friends tab and Settings → Account.
class SignInPitch extends StatelessWidget {
  const SignInPitch({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Space.gutter, Space.s16, Space.gutter, Space.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Train together',
              style: TextStyle(
                fontFamily: TypeScale.display,
                fontWeight: FontWeight.w800,
                fontSize: 56,
                height: 1.0,
                color: Palette.text,
              )),
          const SizedBox(height: Space.s12),
          const Text(
            "See your friends' streaks and nudge them when their routine is waiting, and back up your app to your account. Optional — the app works without an account.",
            style: TextStyle(fontSize: 16, color: Palette.textSecondary),
          ),
          const SizedBox(height: Space.s16),
          const Text(
            'Friends see: your name, streak, whether today is done, and habits you mark public. Never alarms, sleep or calendar.',
            style: TextStyle(fontSize: 14, color: Palette.textMuted),
          ),
          const SizedBox(height: Space.s24),
          FilledButton(
            onPressed: () => signInAndReport(context),
            child: const Text('Sign in with Google'),
          ),
        ],
      ),
    );
  }
}

/// The Friends tab.
class FriendsScreen extends StatelessWidget {
  const FriendsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    return ValueListenableBuilder<SocialProfile?>(
      valueListenable: social.profile,
      builder: (context, profile, _) {
        final List<Widget> slivers;
        if (!social.available) {
          slivers = const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(Space.gutter),
                child: Text(
                  'Friends need an internet connection and Google Play services.',
                  style:
                      TextStyle(fontSize: 16, color: Palette.textSecondary),
                ),
              ),
            ),
          ];
        } else if (profile == null) {
          slivers = const [SliverToBoxAdapter(child: SignInPitch())];
        } else {
          slivers = [
            SliverToBoxAdapter(child: FriendsBody(code: profile.friendCode)),
          ];
        }
        return CollapsingPage(title: 'Friends', slivers: slivers);
      },
    );
  }
}

/// Signed in: the people first, then how to get more of them.
class FriendsBody extends StatelessWidget {
  const FriendsBody({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Requests(social: SocialService.instance),
          _FriendsList(social: SocialService.instance),
          const SizedBox(height: Space.s16),
          _CodePlate(code: code),
          const _AddFriend(),
        ],
      );
}

/// What an invitation says. The link is the app's public download page.
String inviteText(String code) =>
    'Join me on MorningGlory, an alarm that only stops after your pushups. '
    'My friend code is $code.\n'
    'https://github.com/OctaVianu8/Morning-Routine-Android-App/releases/latest';

class _CodePlate extends StatelessWidget {
  const _CodePlate({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Plate(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Your code',
                        style: TextStyle(
                            fontSize: 13, color: Palette.textSecondary)),
                    Text(code,
                        style: TypeScale.number.copyWith(fontSize: 32),
                        semanticsLabel: 'Your friend code $code'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copy your code',
                icon: const Icon(Icons.copy_sharp),
                onPressed: () => _copy(context, code, 'Code copied'),
              ),
            ]),
            const SizedBox(height: Space.s12),
            FilledButton.icon(
              icon: const Icon(Icons.share_sharp),
              label: const Text('Invite a friend'),
              onPressed: () async {
                final text = inviteText(code);
                if (await HabitRunner.instance.share(text)) return;
                if (context.mounted) {
                  await _copy(context, text, 'Invitation copied');
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _copy(
      BuildContext context, String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) _snack(context, done);
  }
}

class _AddFriend extends StatefulWidget {
  const _AddFriend();

  @override
  State<_AddFriend> createState() => _AddFriendState();
}

class _AddFriendState extends State<_AddFriend> {
  final _controller = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final code = _controller.text.trim();
    if (code.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await SocialService.instance.addFriendByCode(code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == AddFriendResult.sent ||
        result == AddFriendResult.accepted) {
      _controller.clear();
    }
    _snack(
        context,
        switch (result) {
          AddFriendResult.sent => 'Request sent',
          AddFriendResult.accepted => "You're now friends",
          AddFriendResult.alreadyFriends => "You're already friends",
          AddFriendResult.alreadyPending => 'A request is already pending',
          AddFriendResult.notFound => 'No one has that code',
          AddFriendResult.self => "That's your own code",
          AddFriendResult.error => 'Could not add friend. Try again.',
        });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Add a friend'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                  decoration: const InputDecoration(
                      labelText: "Friend's code", hintText: 'MG-XXXX'),
                ),
              ),
              const SizedBox(width: Space.s12),
              OutlinedButton(
                onPressed: _busy ? null : _add,
                child: const Text('Add'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests({required this.social});
  final SocialService social;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FriendRequest>>(
      stream: social.requests(),
      builder: (context, snap) {
        final list = snap.data ?? const <FriendRequest>[];
        if (list.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('Requests', first: true),
            RowGroup(children: [
              for (final r in list) _RequestRow(request: r, social: social),
            ]),
          ],
        );
      },
    );
  }
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.request, required this.social});
  final FriendRequest request;
  final SocialService social;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return ListTile(
      title: Text(r.otherName),
      subtitle: Text(r.incoming ? 'Wants to be friends' : 'Request sent'),
      trailing: r.incoming
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(
                onPressed: () => social.respond(r, accept: false),
                child: const Text('Decline'),
              ),
              const SizedBox(width: Space.s4),
              OutlinedButton(
                onPressed: () => social.respond(r, accept: true),
                child: const Text('Accept'),
              ),
            ])
          : TextButton(
              onPressed: () => social.respond(r, accept: false),
              child: const Text('Cancel'),
            ),
    );
  }
}

class _FriendsList extends StatelessWidget {
  const _FriendsList({required this.social});
  final SocialService social;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FriendStatus>>(
      stream: social.friends(),
      builder: (context, snap) {
        Widget body;
        if (snap.hasError) {
          body = const Padding(
            padding: EdgeInsets.all(Space.gutter),
            child: Text("Couldn't load your friends. Check your connection.",
                style: TextStyle(color: Palette.textSecondary)),
          );
        } else if (!snap.hasData &&
            snap.connectionState == ConnectionState.waiting) {
          body = const _FriendsSkeleton();
        } else {
          final list = [...(snap.data ?? const <FriendStatus>[])]
            ..sort((a, b) => b.streak.compareTo(a.streak));
          body = list.isEmpty
              ? const _WhyFriends()
              : RowGroup(children: [
                  for (var i = 0; i < list.length; i++)
                    _FriendRow(
                        key: ValueKey(list[i].uid),
                        rank: i + 1,
                        friend: list[i],
                        social: social),
                ]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [body],
        );
      },
    );
  }
}

/// No friends yet: what adding one is good for.
class _WhyFriends extends StatelessWidget {
  const _WhyFriends();

  @override
  Widget build(BuildContext context) => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader('Keep each other going', first: true),
          ListTile(
            leading: IconTile(Icons.local_fire_department_sharp, Topic.you),
            title: Text("See each other's streaks"),
            subtitle: Text('And who has finished today'),
          ),
          ListTile(
            leading: IconTile(Icons.notifications_active_sharp, Topic.wake),
            title: Text('Nudge a friend who is behind'),
            subtitle: Text('They can nudge you too'),
          ),
          ListTile(
            leading: IconTile(Icons.lock_sharp, Topic.guard),
            title: Text('You choose what they see'),
            subtitle: Text(
                'Your name, streak, whether today is done, and habits you make public'),
          ),
        ],
      );
}

class _FriendsSkeleton extends StatelessWidget {
  const _FriendsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.s12),
              child: Row(children: [
                Skeleton(width: 24, height: 28),
                SizedBox(width: Space.s16),
                Expanded(child: Skeleton(height: 20)),
                SizedBox(width: Space.s16),
                Skeleton(width: 56, height: 32),
              ]),
            ),
        ],
      ),
    );
  }
}

class _FriendRow extends StatefulWidget {
  const _FriendRow(
      {super.key,
      required this.rank,
      required this.friend,
      required this.social});
  final int rank;
  final FriendStatus friend;
  final SocialService social;

  @override
  State<_FriendRow> createState() => _FriendRowState();
}

class _FriendRowState extends State<_FriendRow> {
  DateTime? _nudgeAt;

  @override
  void initState() {
    super.initState();
    _loadCooldown();
  }

  Future<void> _loadCooldown() async {
    final at = await widget.social.nudgeAvailableAt(widget.friend.uid);
    if (mounted) setState(() => _nudgeAt = at);
  }

  bool get _cooling =>
      _nudgeAt != null && _nudgeAt!.isAfter(DateTime.now());

  Future<void> _nudge() async {
    final out = await widget.social.nudge(widget.friend.uid);
    if (!mounted) return;
    final name = widget.friend.displayName;
    String? wait(DateTime? at) => at == null
        ? null
        : durationText(at.difference(DateTime.now()));
    final msg = switch (out.result) {
      NudgeResult.sent => 'Nudge sent',
      NudgeResult.cooldown => wait(out.retryAt) == null
          ? 'You nudged $name recently. Try again later.'
          : 'You can nudge again in ${wait(out.retryAt)}',
      NudgeResult.friendDone => '$name has already finished today',
      NudgeResult.notFriends => "You're not friends with $name",
      NudgeResult.noDevices =>
        "$name will see it next time they open the app",
      NudgeResult.offline => "You're offline. Try again when connected.",
      NudgeResult.error => 'Could not send the nudge. Try again.',
    };
    _snack(context, msg);
    setState(() {
      if (out.result == NudgeResult.sent ||
          out.result == NudgeResult.noDevices) {
        _nudgeAt = DateTime.now().add(kNudgeCooldown);
      } else if (out.result == NudgeResult.cooldown && out.retryAt != null) {
        _nudgeAt = out.retryAt;
      }
    });
  }

  Future<void> _remove() async {
    final f = widget.friend;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove friend?'),
        content: Text(
            "${f.displayName} won't see your progress and you won't see theirs."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Palette.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove friend'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.social.removeFriend(f.uid);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.friend;
    final disabled = f.todayDone || _cooling;
    return InkWell(
      onLongPress: _remove,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s12, Space.s4, Space.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text('${widget.rank}',
                      style: TypeScale.section
                          .copyWith(color: Palette.textMuted)),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: Space.s4),
                      Tag(f.todayDone ? 'Done today' : 'Not yet',
                          good: f.todayDone),
                    ],
                  ),
                ),
                const Icon(Icons.local_fire_department_sharp,
                    size: 22, color: Palette.accent),
                const SizedBox(width: Space.s4),
                Text('${f.streak}',
                    style: TypeScale.number.copyWith(fontSize: 36)),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_sharp),
                  tooltip: 'More',
                  onSelected: (_) => _remove(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'remove',
                      child: Text('Remove friend',
                          style: TextStyle(color: Palette.negative)),
                    ),
                  ],
                ),
              ],
            ),
            if (f.publicHabits.isNotEmpty) ...[
              const SizedBox(height: Space.s8),
              Padding(
                padding: const EdgeInsets.only(left: 28),
                child: Column(
                  children: [
                    for (final h in f.publicHabits)
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: Space.s4),
                        child: Row(children: [
                          Icon(habitIconData(h.icon),
                              size: 18, color: Palette.textSecondary),
                          const SizedBox(width: Space.s8),
                          Expanded(
                            child: Text(h.title,
                                style: const TextStyle(
                                    fontSize: 14,
                                    color: Palette.textSecondary)),
                          ),
                          Icon(
                              h.done
                                  ? Icons.check_sharp
                                  : Icons.radio_button_unchecked_sharp,
                              size: 18,
                              color: h.done
                                  ? Palette.text
                                  : Palette.textMuted),
                        ]),
                      ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(left: 28, top: Space.s8),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.notifications_active_sharp),
                    label: const Text('Nudge'),
                    onPressed: disabled ? null : _nudge,
                  ),
                  if (_cooling && !f.todayDone) ...[
                    const SizedBox(width: Space.s12),
                    Flexible(
                      child: Text(
                          'Again in ${durationText(_nudgeAt!.difference(DateTime.now()))}',
                          style: const TextStyle(
                              fontSize: 13, color: Palette.textMuted)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
