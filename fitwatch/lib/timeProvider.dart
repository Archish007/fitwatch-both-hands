import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

class TimeManager extends ChangeNotifier {
  // --- The Two Variables ---
  DateTime? startTime;
  DateTime? endTime;

  // --- The Functions ---

  void setStart() {
    startTime = DateTime.now();
    endTime = null; // Reset end time if we restart
    notifyListeners(); // Tells widgets to update
  }

  void setEnd() {
    endTime = DateTime.now();
    notifyListeners();
  }

  void reset() {
    startTime = null;
    endTime = null;
    notifyListeners();
  }
}

// --- The Global Access Point ---
final timeProvider = ChangeNotifierProvider<TimeManager>((ref) {
  return TimeManager();
});
