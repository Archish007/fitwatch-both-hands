import 'package:flutter_riverpod/legacy.dart';

// This provider holds the currently selected activity string.
// It defaults to null.
final predictionProvider = StateProvider<int?>((ref) => 0);
