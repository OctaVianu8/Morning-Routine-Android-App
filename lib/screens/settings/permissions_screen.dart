import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';

/// Settings → Permissions & reliability. (Stub: filled in by the settings
/// restructure.) Pushed from the Today warning banner too.
class PermissionsScreen extends StatelessWidget {
  const PermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: CollapsingPage(title: 'Permissions', slivers: []),
      );
}
