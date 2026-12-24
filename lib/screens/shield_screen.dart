import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../models/shield.dart';
import '../services/app_state.dart';
import '../services/due_changes.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/limit_sheets.dart';

/// Shield, the ready-made website blocker. Android does the blocking; the
/// rules live there too, out of backups.
class ShieldScreen extends StatefulWidget {
  const ShieldScreen({super.key});

  @override
  State<ShieldScreen> createState() => _ShieldScreenState();
}

class _ShieldScreenState extends State<ShieldScreen> {
  ShieldState? _state;
  bool _failed = false;
  Map<String, String> _labels = {};
  final _keyword = TextEditingController();
  final _site = TextEditingController();
  String? _keywordError, _siteError;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.launchableApps().then((apps) {
      if (mounted) {
        setState(() => _labels = {for (final a in apps) a.package: a.label});
      }
    });
    _load();
  }

  @override
  void dispose() {
    _again?.cancel();
    _keyword.dispose();
    _site.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loaded = (await applyDueChanges(context.read<AppState>())).shield;
    if (!mounted) return;
    setState(() {
      _state = loaded ?? _state;
      _failed = loaded == null;
    });
    // The list is being downloaded or read: look again until it is there.
    _again?.cancel();
    if (loaded?.loading ?? false) {
      _again = Timer(const Duration(seconds: 2), _load);
    }
  }

  void _say(String text, [VoidCallback? undo]) {
    final messenger = ScaffoldMessenger.of(context);
    if (undo != null) return sayWithUndo(messenger, text, undo);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _save(Shield shield) async {
    final ok = await HabitRunner.instance.saveShield(shield);
    if (!mounted) return ok;
    if (!ok) _say("Couldn't save");
    await _load();
    return ok;
  }

  /// Every change once Shield is on. An easier one asks for the pushups first.
  Future<void> _change(ShieldRules Function(ShieldRules) edit, String done,
      {bool undo = false}) async {
    final before = _state!.shield;
    bool? unlocked = false;
    if (edit(before.rules).isEasierThan(before.rules)) {
      unlocked = await askUnlock(context, 'Shield is Locked');
      if (unlocked == null || !mounted) return;
    }
    final next =
        before.change(edit, unlocked: unlocked, now: DateTime.now());
    if (!await _save(next) || !mounted) return;
    final waits = next.from != null && next.rules.sameAs(before.rules);
    _say(waits ? 'Changes on ${formatShortDate(next.from!)}' : done,
        undo ? () => _save(before) : null);
  }

  Future<void> _turnOn() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Turn on Shield?'),
        content: Text(
            'It is Locked from the start. Turning it off, removing a keyword or allowing a website takes $unlockPushups pushups, or $lockedWaitDays days.\n\n'
            '${_state!.guardTested ? 'The settings pages that can stop or uninstall PushBack are locked the same way, once you have allowed the camera, notifications and running in the background.' : 'On Samsung phones this also locks the settings pages that can stop or uninstall PushBack. It was never tested on a phone like yours, so there they may stay open.'}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn on')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _change((r) => r.copyWith(on: true), 'Shield is on');
  }

  Future<void> _addKeywords() async {
    final typed = parseKeywords(_keyword.text);
    final have = _state!.shield.rules.keywords;
    final added = [for (final k in typed) if (!have.contains(k)) k];
    setState(() => _keywordError = typed.isEmpty
        ? 'Enter a word of at least 2 letters'
        : added.isEmpty
            ? 'Already on your list'
            : null);
    if (_keywordError != null) return;
    final short = added.where((k) => k.length < 4).toList();
    if (short.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Short keyword'),
          content: Text(
              '"${short.join('", "')}" can be part of many normal addresses and searches, and would block those too.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Add anyway')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    _keyword.clear();
    await _change(
        (r) => r.copyWith(keywords: {...r.keywords, ...added}.toList()),
        added.length == 1 ? 'Keyword added' : '${added.length} keywords added',
        undo: true);
  }

  Future<void> _allowSite() async {
    final site = normalizeSite(_site.text);
    setState(() =>
        _siteError = site == null ? 'Enter a site like reddit.com' : null);
    if (site == null) return;
    _site.clear();
    await _change((r) => r.copyWith(allowed: {...r.allowed, site}.toList()),
        '$site is allowed');
  }

  Widget _chips(List<String> all, void Function(String) onRemove) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Wrap(spacing: Space.s8, children: [
          for (final t in all)
            InputChip(
              label: Text(t, overflow: TextOverflow.ellipsis),
              deleteButtonTooltipMessage: 'Remove $t',
              onDeleted: () => onRemove(t),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
        ]),
      );

  Widget _input(TextEditingController c, String label, String tooltip,
          String? error, VoidCallback onAdd,
          {String? helper}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: TextField(
          controller: c,
          autocorrect: false,
          onSubmitted: (_) => onAdd(),
          decoration: InputDecoration(
            labelText: label,
            helperText: helper,
            helperMaxLines: 3,
            errorText: error,
            suffixIcon: IconButton(
                tooltip: tooltip,
                icon: const Icon(Icons.add_sharp),
                onPressed: onAdd),
          ),
        ),
      );

  List<Widget> _on(ShieldState s) {
    final rules = s.shield.rules;
    final small = Theme.of(context).textTheme.bodySmall;
    final last = s.attempts.lastOrNull;
    final hour = usualHour(s.attempts);
    final days = last == null ? null : daysSince(last, DateTime.now());
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
        child: Plate(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(children: [
                Icon(Icons.shield_sharp, color: Palette.positive),
                SizedBox(width: Space.s8),
                Expanded(child: Text('On · Locked', style: TypeScale.section)),
              ]),
              const SizedBox(height: Space.s12),
              if (days == null)
                const Text('Nothing blocked yet.')
              else ...[
                StatBlock(
                    value: '$days',
                    label:
                        '${days == 1 ? 'day' : 'days'} since the last blocked page'),
                if (hour != null) ...[
                  const SizedBox(height: Space.s8),
                  Text(
                      'Most often between ${formatClock(context, hour, 0)} and ${formatClock(context, (hour + 1) % 24, 0)}.',
                      style: small),
                ],
              ],
              const SizedBox(height: Space.s12),
              Text(
                  s.sites > 0
                      ? '${_thousands(s.sites)} websites on the list${s.updatedAt == null ? '' : ', updated ${formatNearDay(s.updatedAt!)}'}.'
                      : s.loading
                          ? 'Getting the list of websites...'
                          : "The list of websites isn't here yet. Until then only keywords are blocked.",
                  style: small?.copyWith(
                      color: s.sites == 0 && !s.loading
                          ? Palette.caution
                          : null)),
              if (s.sites == 0 && !s.loading)
                TextButton(
                    onPressed: () async {
                      await HabitRunner.instance.refreshShieldList();
                      await _load();
                    },
                    child: const Text('Try again')),
            ],
          ),
        ),
      ),
      if (s.shield.from != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s8, Space.s8, 0),
          child: Row(children: [
            const Icon(Icons.schedule_sharp, size: 18, color: Palette.info),
            const SizedBox(width: Space.s8),
            Expanded(
                child: Text(
                    '${s.shield.next!.on ? 'Easier rules' : 'Off'} from ${formatShortDate(s.shield.from!)}, ${formatClockOf(context, s.shield.from!)}',
                    style: small?.copyWith(color: Palette.info))),
            TextButton(
                onPressed: () => _save(Shield(rules)),
                child: const Text('Cancel')),
          ]),
        ),
      const SectionHeader('Your keywords'),
      _chips(
          rules.keywords,
          (k) => _change(
              (r) => r.copyWith(
                  keywords: [for (final x in r.keywords) if (x != k) x]),
              'Keyword removed')),
      _input(_keyword, 'Add keywords', 'Add keywords', _keywordError,
          _addKeywords,
          helper:
              'Blocked anywhere in an address or a search. Separate several with commas.'),
      const SectionHeader('Always allowed'),
      _chips(
          rules.allowed,
          (a) => _change(
              (r) => r.copyWith(
                  allowed: [for (final x in r.allowed) if (x != a) x]),
              '$a is no longer allowed')),
      _input(_site, 'Allow a website', 'Allow website', _siteError, _allowSite,
          helper: 'For a website that is blocked by mistake.'),
      const SizedBox(height: Space.s16),
      SwitchRow(
        title: 'Keep other browsers closed',
        subtitle: s.browsers.isEmpty
            ? 'Shield can only read Chrome. You have no other browser now.'
            : 'Shield can only read Chrome, not ${s.browsers.map((b) => _labels[b] ?? b).join(', ')}.',
        value: rules.blockBrowsers,
        onChanged: (v) => _change((r) => r.copyWith(blockBrowsers: v),
            v ? 'Other browsers stay closed' : 'Other browsers open'),
      ),
      ActionRow(
        title: 'Turn off Shield',
        icon: Icons.power_settings_new_sharp,
        destructive: true,
        onTap: () => _change((r) => r.copyWith(on: false), 'Shield is off'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    return Scaffold(
      body: CollapsingPage(title: 'Shield', slivers: [
        SliverList.list(children: [
          if (_failed)
            const Padding(
                padding: EdgeInsets.all(Space.gutter),
                child: Text("Couldn't read Shield's settings."))
          else if (s == null)
            const Padding(
                padding: EdgeInsets.all(Space.gutter),
                child: Skeleton(height: 96)),
          if (s != null && !s.shield.rules.on)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                      'Blocks adult websites in Chrome, from a public list your phone downloads every week, plus your own keywords.'),
                  const SizedBox(height: Space.s12),
                  Text(
                      'Pages are checked on this phone. Only the time of a blocked page is kept, never its address, and none of it is backed up or shown to friends.',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: Space.s24),
                  FilledButton(
                      onPressed: _turnOn, child: const Text('Turn on')),
                ],
              ),
            ),
          if (s != null && s.shield.rules.on) ..._on(s),
        ]),
      ]),
    );
  }
}

String _thousands(int n) => '$n'
    .replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
