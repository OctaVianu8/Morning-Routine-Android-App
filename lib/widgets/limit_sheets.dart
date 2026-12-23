import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/app_pairs.dart';
import '../models/limit.dart';
import '../screens/alarm_edit_screen.dart' show dayNames;
import '../screens/blocked_screen.dart' show limitRoute;
import '../screens/earn_screen.dart';
import '../screens/habits_edit_screen.dart' show pickBlockedApps;
import '../screens/limit_edit_screen.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';

/// "30 min a day, asks why"
String rulesText(BuildContext context,
    {int? minutes, int? opens, LimitHours? hours, bool asksWhy = false}) {
  final text = [
    if (minutes == 0) 'always blocked',
    if (minutes != null && minutes > 0) '$minutes min a day',
    if (opens != null) '$opens opens a day',
    if (hours != null)
      [
        'blocked ${formatMinutesOfDay(context, hours.from)}–${formatMinutesOfDay(context, hours.to)}',
        if (hours.days.length < 7)
          (hours.days.toList()..sort()).map((d) => dayNames[d - 1]).join(' '),
      ].join(' '),
    if (asksWhy) 'asks why',
  ].join(', ');
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// "every day" or "Mon, Tue".
String daysText(Set<int> days) => days.length == 7
    ? 'every day'
    : (days.toList()..sort()).map((d) => dayNames[d - 1]).join(', ');

/// What a limit does, in plain sentences. [clock] writes minutes after midnight.
String limitSummary(List<String> targets,
    {required String Function(int) clock,
    int? minutes,
    int? opens,
    LimitHours? hours,
    bool asksWhy = false}) {
  final n = targets.length;
  final names = n > 3
      ? '${targets.take(2).join(', ')} and ${n - 2} more'
      : n == 1
          ? targets.single
          : '${targets.take(n - 1).join(', ')} and ${targets.last}';
  if (minutes == 0) return 'Blocks $names all the time.';
  // Only the first sentence names them.
  var first = true;
  String who() {
    final text = first ? names : (n == 1 ? 'it' : 'them');
    first = false;
    return text;
  }

  return [
    if (hours != null)
      'Blocks ${who()} from ${clock(hours.from)} to ${clock(hours.to)}'
          '${hours.to <= hours.from ? ' the next day' : ''}, ${daysText(hours.days)}.',
    if (minutes != null)
      'Allows ${who()} for ${durationText(Duration(minutes: minutes))} a day${n > 1 ? ' in total' : ''}.',
    if (opens != null)
      'Lets you open ${who()} $opens ${opens == 1 ? 'time' : 'times'} a day.',
    if (asksWhy) 'Asks why before opening ${who()}.',
  ].join(' ');
}

/// "A", "A, B" or "A + 2 more".
String targetsName(List<String> packages, List<String> sites,
    Map<String, String> labels) {
  final names = packages.isEmpty
      ? sites
      : [for (final p in packages) labels[p] ?? p];
  if (names.length < 3) return names.join(', ');
  return '${names.first} + ${names.length - 1} more';
}

Future<Map<String, String>> _launchable() async => {
      for (final a in await HabitRunner.instance.launchableApps())
        a.package: a.label,
    };

Future<T?> _sheet<T>(BuildContext context, List<Widget> children) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: children),
      ),
    );

/// "Balanced · Flexible"
String limitLabel(AppLimit limit, List<LimitPreset> presets) {
  final preset =
      presets.where((p) => p.id == limit.preset && limit.follows(p)).firstOrNull;
  return '${preset?.name ?? 'Custom'} · ${limit.strictness.label}';
}

String _fromText(DateTime from) {
  final now = DateTime.now();
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  return DateUtils.isSameDay(from, tomorrow)
      ? 'tomorrow'
      : formatShortDate(from);
}

/// "From tomorrow: 60 min a day"
String pendingText(BuildContext context, AppLimit limit) {
  final next = limit.pending!.limit;
  String rules(AppLimit l) => rulesText(context,
      minutes: l.minutes, opens: l.opens, hours: l.hours, asksWhy: l.asksWhy);
  final what = next == null
      ? 'deleted'
      : [
          if (rules(next) != rules(limit)) rules(next),
          if (!limit.packages.every(next.coversApp) ||
              !limit.sites.every(next.coversSite))
            'fewer apps or websites',
          if (next.strictness != limit.strictness) next.strictness.label,
        ].join(', ');
  return 'From ${_fromText(limit.pending!.from)}: $what';
}

/// How long 50 pushups open the pages the guard covers.
const guardMinutes = 10;

/// Before making something Locked easier: true once the pushups are done,
/// false to wait instead, null when the user backed out.
Future<bool?> askUnlock(BuildContext context, String title) async {
  final nav = Navigator.of(context);
  final pushups = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: const Text(
          "Making it easier takes $unlockPushups pushups. If you can't do them, it changes in $lockedWaitDays days."),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep it')),
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Wait $lockedWaitDays days')),
        TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('$unlockPushups pushups')),
      ],
    ),
  );
  if (pushups == null || !nav.mounted) return null;
  if (!pushups) return false;
  final done =
      await nav.push<bool>(limitRoute<bool>((_) => const EarnScreen()));
  return done == true ? true : null;
}

/// Every change to an existing limit; a null [next] deletes it. A Locked one
/// asks for the pushups first. False when the user backed out.
Future<bool> requestLimitChange(
    BuildContext context, String id, AppLimit? next, String done) async {
  final app = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final index = app.limits.indexWhere((l) => l.id == id);
  if (index < 0) return false;
  final before = app.limits[index];
  var unlocked = false;
  if (before.strictness == Strictness.locked &&
      (next == null || next.isEasierThan(before))) {
    final answer = await askUnlock(context, '${before.name} is Locked');
    if (answer == null) return false;
    unlocked = answer;
  }
  final from = app.changeLimit(id, next, unlocked: unlocked);
  sayWithUndo(
      messenger,
      from == null
          ? done
          : '${before.name} changes ${from.difference(DateTime.now()).inHours < 24 ? 'at midnight' : 'on ${_fromText(from)}'}',
      () => app.limits.any((l) => l.id == id)
          ? app.upsertLimit(before)
          : app.restoreLimit(before, index));
  return true;
}

void sayWithUndo(ScaffoldMessengerState messenger, String text, VoidCallback undo) {
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: undo)));
}

void _edit(NavigatorState nav, LimitEditScreen editor) =>
    nav.push(MaterialPageRoute<void>(builder: (_) => editor));

List<Widget> _presetButtons(BuildContext context, List<LimitPreset> presets,
    void Function(LimitPreset) onTap,
    {AppLimit? current}) {
  // Only one is suggested, whatever the saved list says.
  final suggested = presets.where((p) => p.suggested).firstOrNull;
  return [
    for (final p in presets)
      Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.s8),
        child: () {
          final chosen = current != null &&
              current.preset == p.id &&
              current.follows(p);
          final strictness = current != null &&
                  current.strictness.index > p.strictness.index
              ? current.strictness
              : p.strictness;
          final child = Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  [
                    p.name,
                    if (strictness != Strictness.flexible) strictness.label,
                    if (p == suggested) 'suggested',
                    if (chosen) 'current',
                  ].join(' · '),
                  textAlign: TextAlign.center),
              Text(
                  rulesText(context,
                      minutes: p.minutes,
                      opens: p.opens,
                      hours: p.hours,
                      asksWhy: p.asksWhy),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontFamily: 'Roboto', fontSize: 14, height: 1.3)),
            ]),
          );
          return Semantics(
            selected: chosen,
            // Only the one in use stands out; a filled suggestion looked selected.
            child: OutlinedButton(
                style: chosen
                    ? OutlinedButton.styleFrom(
                        side: const BorderSide(color: Palette.on, width: 2))
                    : null,
                onPressed: () => onTap(p),
                child: child),
          );
        }(),
      ),
  ];
}

Widget _title(String title, String subtitle) => Builder(
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.s16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(title, style: TypeScale.section)),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );

String targetsText(List<String> packages, List<String> sites,
        Map<String, String> labels) =>
    [for (final p in packages) labels[p] ?? p, ...sites].join(', ');

/// The preset sheet for a target that has no limit yet. [addTo] also offers
/// putting it into one of those limits.
Future<void> newLimitSheet(BuildContext context,
    {required String name,
    required List<String> packages,
    required List<String> sites,
    required Map<String, String> labels,
    List<AppLimit> addTo = const []}) async {
  final app = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final presets = app.limitPresets;
  AppLimit blank() =>
      AppLimit(id: newLimitId(), name: name, packages: packages, sites: sites);

  await _sheet<void>(context, [
    Builder(builder: (sheet) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(name, targetsText(packages, sites, labels)),
        ..._presetButtons(sheet, presets, (p) {
          final limit = blank().withPreset(p);
          app.upsertLimit(limit);
          Navigator.pop(sheet);
          sayWithUndo(messenger, '$name: ${p.name}', () => app.deleteLimit(limit.id));
        }),
        TextButton(
          onPressed: () {
            Navigator.pop(sheet);
            final start = presets.where((p) => p.suggested).firstOrNull;
            final draft = blank();
            _edit(
                nav,
                LimitEditScreen(
                    draft: start == null ? draft : draft.withPreset(start)));
          },
          child: const Text('Customize...'),
        ),
        for (final l in addTo)
          TextButton(
            onPressed: () {
              Navigator.pop(sheet);
              _edit(nav,
                  LimitEditScreen(existing: l, packages: packages, sites: sites));
            },
            child: Text('Add to ${l.name}', textAlign: TextAlign.center),
          ),
      ]);
    }),
  ]);
}

/// "Limit" on a usage row.
Future<void> limitTargetSheet(BuildContext context,
    {String? package, String? site, required String label}) async {
  final labels = await _launchable();
  if (!context.mounted) return;
  final limits = context.read<AppState>().limits;
  final t = withPairs([?package], [?site],
      installed: labels.keys.toSet(), limits: limits);
  await newLimitSheet(context,
      name: label,
      packages: t.packages,
      sites: t.sites,
      labels: labels,
      addTo: limits);
}

/// "Add limit": social media in one go, or pick apps first.
Future<void> addLimitSheet(BuildContext context) async {
  final labels = await _launchable();
  if (!context.mounted) return;
  final limits = context.read<AppState>().limits;
  final installed = labels.keys.toSet();
  final social = unlimitedSocial(installed, limits);
  final choice = await _sheet<String>(context, [
    Builder(
      builder: (sheet) => Column(children: [
        if (social.length >= 2)
          ActionRow(
              title: 'Social media',
              subtitle: social.map((p) => labels[p] ?? p).join(', '),
              icon: Icons.forum_sharp,
              onTap: () => Navigator.pop(sheet, 'social')),
        ActionRow(
            title: 'Choose apps',
            icon: Icons.apps_sharp,
            onTap: () => Navigator.pop(sheet, 'apps')),
        ActionRow(
            title: 'Customize...',
            subtitle: 'Websites and your own rules',
            icon: Icons.tune_sharp,
            onTap: () => Navigator.pop(sheet, 'custom')),
      ]),
    ),
  ]);
  if (choice == null || !context.mounted) return;
  if (choice == 'custom') {
    return _edit(Navigator.of(context), const LimitEditScreen());
  }
  var packages = social;
  if (choice == 'apps') {
    final picked = await pickBlockedApps(context, const []);
    if (picked == null || picked.isEmpty || !context.mounted) return;
    packages = picked;
  }
  final t =
      withPairs(packages, const [], installed: installed, limits: limits);
  await newLimitSheet(context,
      name: choice == 'social'
          ? 'Social media'
          : targetsName(t.packages, t.sites, labels),
      packages: t.packages,
      sites: t.sites,
      labels: labels);
}

/// The three levels, each with what it means.
class StrictnessPicker extends StatelessWidget {
  const StrictnessPicker(
      {super.key, required this.value, required this.onChanged});
  final Strictness value;
  final ValueChanged<Strictness> onChanged;

  @override
  Widget build(BuildContext context) => RadioGroup<Strictness>(
        groupValue: value,
        onChanged: (v) => onChanged(v ?? value),
        child: Column(children: [
          for (final s in Strictness.values)
            RadioListTile<Strictness>(
              value: s,
              contentPadding: EdgeInsets.zero,
              title: Text(s.label),
              subtitle: Text(s.about),
            ),
        ]),
      );
}

Future<void> strictnessSheet(BuildContext context, Strictness value,
        String subtitle, ValueChanged<Strictness> onChanged) =>
    _sheet<void>(context, [
      Builder(
        builder: (sheet) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _title('How hard to change', subtitle),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Space.gutter, 0, Space.gutter, Space.s16),
                child: StrictnessPicker(
                  value: value,
                  onChanged: (s) {
                    Navigator.pop(sheet);
                    onChanged(s);
                  },
                ),
              ),
            ]),
      ),
    ]);

/// Tapping a limit: switch its preset or level, edit it or delete it.
Future<void> limitSheet(BuildContext context, AppLimit limit) {
  final app = context.read<AppState>();
  final nav = Navigator.of(context);
  return _sheet<void>(context, [
    Builder(builder: (sheet) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _title(
            limit.name,
            [
              limitLabel(limit, app.limitPresets),
              rulesText(sheet,
                  minutes: limit.minutes,
                  opens: limit.opens,
                  hours: limit.hours,
                  asksWhy: limit.asksWhy),
            ].join('\n')),
        ..._presetButtons(sheet, app.limitPresets, (p) {
          Navigator.pop(sheet);
          requestLimitChange(
              context, limit.id, limit.withPreset(p), '${limit.name}: ${p.name}');
        }, current: limit),
        NavRow(
          title: 'How hard to change',
          value: limit.strictness.label,
          onTap: () {
            Navigator.pop(sheet);
            strictnessSheet(
                context,
                limit.strictness,
                limit.name,
                (s) => requestLimitChange(context, limit.id,
                    limit.withStrictness(s), '${limit.name}: ${s.label}'));
          },
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(sheet);
            _edit(nav, LimitEditScreen(existing: limit));
          },
          child: const Text('Customize...'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Palette.negative),
          onPressed: () {
            Navigator.pop(sheet);
            requestLimitChange(context, limit.id, null, 'Limit deleted');
          },
          child: const Text('Delete'),
        ),
      ]);
    }),
  ]);
}
