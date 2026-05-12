import 'package:flutter_riverpod/legacy.dart';

import 'package:flutter/material.dart';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitwatch/globals.dart' as globals;

// This provider holds the currently selected activity string.
// It defaults to null.
final activityProvider = StateProvider<String?>((ref) => null);

final activityListProvider =
    StateNotifierProvider<ActivityListNotifier, Map<String, List<Color>>>(
        (ref) {
  return ActivityListNotifier();
});

class ActivityListNotifier extends StateNotifier<Map<String, List<Color>>> {
  // Initialize with what is currently in globals
  ActivityListNotifier() : super(Map.from(globals.defaultActivities)) {
    _init();
  }

  static const String _prefsKey = 'custom_activities_list';

  /// Initial load: Syncs SharedPreferences -> Globals -> Provider State
  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String>? customKeys = prefs.getStringList(_prefsKey);

    if (customKeys != null) {
      for (var key in customKeys) {
        if (!globals.defaultActivities.containsKey(key)) {
          globals.defaultActivities[key] = _generateColor(key);
        }
      }
      // Update the local provider state to match the now-updated globals
      state = Map.from(globals.defaultActivities);
    }
  }

  // --- HELPER METHODS ---

  int getIndex(String key) {
    return state.keys.toList().indexOf(key);
  }

  List<Color> _generateColor(String key) {
    final Random random = Random(key.hashCode);
    final Color baseColor =
        Colors.primaries[random.nextInt(Colors.primaries.length)];
    return [baseColor, baseColor.withOpacity(0.6)];
  }

  // --- MUTATION METHODS ---

  Future<void> addActivity(String name) async {
    final String key = name.trim().replaceAll(' ', '_').toUpperCase();
    if (key.isEmpty || globals.defaultActivities.containsKey(key)) return;

    final colors = _generateColor(key);

    // 1. Update Globals
    globals.defaultActivities[key] = colors;

    // 2. Update Provider State
    state = Map.from(globals.defaultActivities);

    // 3. Persist
    await _saveToPrefs();
  }

  Future<void> deleteActivity(String key) async {
    // Determine if it was a custom activity (we don't delete hardcoded ones)
    // You might want a separate list in globals for "originalDefaults"
    // but for now, we'll just check if it's in the current state

    if (state.containsKey(key)) {
      // 1. Update Globals
      globals.defaultActivities.remove(key);

      // 2. Update Provider State
      state = Map.from(globals.defaultActivities);

      // 3. Persist
      await _saveToPrefs();
    }
  }

  Future<void> _saveToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    List<String> customKeys = state.keys.toList();
    await prefs.setStringList(_prefsKey, customKeys);
  }
}
