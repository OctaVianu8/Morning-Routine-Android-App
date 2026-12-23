import '../models/shield.dart';
import 'app_state.dart';
import 'habit_runner.dart';

/// Applies the easier changes whose wait is over. Not while the phone's clock
/// is set by hand: moving it forward must not end a wait. Never throws.
Future<({ShieldState? shield, bool autoTime})> applyDueChanges(
    AppState app) async {
  final runner = HabitRunner.instance;
  final autoTime = await runner.autoTime();
  if (autoTime) app.applyDueLimits();
  var state = await runner.shield();
  final shield = state?.shield;
  if (autoTime && shield != null && shield.due(DateTime.now())) {
    await runner.saveShield(Shield(shield.next!));
    state = await runner.shield();
  }
  return (shield: state, autoTime: autoTime);
}
