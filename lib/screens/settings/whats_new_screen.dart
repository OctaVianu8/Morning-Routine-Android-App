import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/changelog.dart';

/// Settings → What's new: CHANGELOG.md, newest version first.
class WhatsNewScreen extends StatefulWidget {
  const WhatsNewScreen({super.key});

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  late final _releases =
      rootBundle.loadString('CHANGELOG.md').then(parseChangelog);

  @override
  Widget build(BuildContext context) => Scaffold(
        body: FutureBuilder(
          future: _releases,
          builder: (context, snapshot) =>
              CollapsingPage(title: "What's new", slivers: [
            if (snapshot.hasError)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(Space.gutter),
                  child: Text("Couldn't open the list."),
                ),
              ),
            SliverList.list(children: [
              for (final (i, r) in (snapshot.data ?? const <Release>[]).indexed) ...[
                SectionHeader(r.version, first: i == 0),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(r.date,
                          style: const TextStyle(color: Palette.textSecondary)),
                      for (final n in r.notes)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.s12),
                          child: Text.rich(TextSpan(
                              style: const TextStyle(fontSize: 16, height: 1.4),
                              children: [
                                TextSpan(
                                    text: n.bold,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                TextSpan(
                                    text: n.text,
                                    style: const TextStyle(
                                        color: Palette.textSecondary)),
                              ])),
                        ),
                    ],
                  ),
                ),
              ],
            ]),
          ]),
        ),
      );
}
