import 'package:morning_glory/services/app_state.dart';

/// The app only ticks today, so tests go back to the day they want to fill.
extension Seed on AppState {
  void setDoneOn(String id, bool done, DateTime day) {
    clock = () => day;
    setDone(id, done);
    clock = DateTime.now;
  }
}
