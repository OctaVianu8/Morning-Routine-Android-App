import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';

/// An app's own icon, or a globe for a website: fetching a site's logo would
/// tell someone which sites are visited here.
class AppIcon extends StatelessWidget {
  const AppIcon(this.package, {super.key, this.size = 24});
  const AppIcon.site({super.key, this.size = 24}) : package = null;
  final String? package;
  final double size;

  static final _loaded = <String, Uint8List>{};
  static final _loading = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> _load(String package) =>
      _loading[package] ??= HabitRunner.instance.appIcon(package).then((png) {
        if (png == null) {
          _loading.remove(package);
        } else {
          _loaded[package] = png;
        }
        return png;
      });

  Widget _plain(IconData icon) =>
      Icon(icon, size: size, color: Palette.textSecondary);

  @override
  Widget build(BuildContext context) {
    final p = package;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: p == null
            ? _plain(Icons.language_sharp)
            : FutureBuilder<Uint8List?>(
                // Without it a reused list row keeps the previous app's icon.
                key: ValueKey(p),
                initialData: _loaded[p],
                future: _loaded[p] == null ? _load(p) : null,
                builder: (context, snap) => snap.data == null
                    ? _plain(Icons.apps_sharp)
                    : Image.memory(snap.data!,
                        width: size,
                        height: size,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => _plain(Icons.apps_sharp)),
              ),
      ),
    );
  }
}
