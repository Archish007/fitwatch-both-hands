import 'package:tflite_flutter/tflite_flutter.dart';
import 'dart:math';

// ------------------- GLOBAL NORMALIZATION CONSTANTS -------------------
// IMPORTANT: You MUST replace these placeholder values with the actual
// Mean (mu) and Standard Deviation (sigma) calculated from the ENTIRE
// training dataset used for your 'model.tflite' file.

// Order: Acc_X, Acc_Y, Acc_Z, Gyro_X, Gyro_Y, Gyro_Z
const List<double> _MEANS = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
const List<double> _STDS = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0];
const List<String> _FEATURE_KEYS = [
  'acc_x',
  'acc_y',
  'acc_z',
  'gyro_x',
  'gyro_y',
  'gyro_z'
];

// ------------------- TIME CONSTANTS (Matching Python's Config) -------------------
// This defines the expected data acquisition rate.
const int SAMPLING_RATE_HZ = 30; // 30 Hz (30 samples per second)

// This interval (approx. 33ms) is the equivalent of the Python script's time.sleep(1/30).
// The external calling code (e.g., a Timer.periodic in Flutter) should use this
// duration to pace the prediction loop.
Duration PREDICTION_INTERVAL =
    Duration(milliseconds: (1000 / SAMPLING_RATE_HZ).round());
// ----------------------------------------------------------------------------------

class ActivityPredictor {
  late Interpreter _interpreter;

  // Updated labels to match the decoded output of the Python script (1-based: 1 to 6)
  // These correspond to the model output indices (0-based: 0 to 5)
  final List<String> _labels = [
    'Walking', // Index 0 (Python Label 1)
    'Running', // Index 1 (Python Label 2)
    'Sitting', // Index 2 (Python Label 3)
    'Standing', // Index 3 (Python Label 4)
    'Stair Down', // Index 4 (Python Label 5)
    'Stair Up', // Index 5 (Python Label 6)
  ];

  bool _isLoaded = false;

  Future<void> loadModel() async {
    try {
      _interpreter = await Interpreter.fromAsset('assets/model.tflite');
      _isLoaded = true;
      print('✅ TFLite model loaded successfully.');
    } catch (e) {
      print('❌ Failed to load model: $e');
      rethrow;
    }
  }

  /// dataList: List<Map<String, dynamic>>
  /// Each map must contain acc_x, acc_y, acc_z, gyro_x, gyro_y, gyro_z
  Future<String> predictActivity(List<Map<String, dynamic>> dataList) async {
    if (!_isLoaded) {
      throw Exception("Model not loaded. Call loadModel() first.");
    }

    // Ensure exactly 60 samples — pad or trim
    const int sequenceLength = 60;
    List<Map<String, dynamic>> processed = List.from(dataList);

    if (processed.length > sequenceLength) {
      // Trim: take the latest 60 samples
      processed = processed.sublist(processed.length - sequenceLength);
    } else if (processed.length < sequenceLength) {
      // Pad with zeros if less than 60
      final missing = sequenceLength - processed.length;
      final zeroMap = {
        'acc_x': 0.0,
        'acc_y': 0.0,
        'acc_z': 0.0,
        'gyro_x': 0.0,
        'gyro_y': 0.0,
        'gyro_z': 0.0
      };
      processed =
          List<Map<String, dynamic>>.filled(missing, zeroMap, growable: true) +
              processed;
    }

    // --- NEW LOGIC: Apply Normalization and Build 3D Tensor ---
    final inputData = <List<double>>[];

    for (var row in processed) {
      final normalizedRow = <double>[];
      for (int i = 0; i < _FEATURE_KEYS.length; i++) {
        final key = _FEATURE_KEYS[i];
        final rawValue = (row[key] ?? 0.0).toDouble();

        // Z-score Normalization: z = (x - mu) / sigma
        final normalizedValue = (rawValue - _MEANS[i]) / _STDS[i];

        normalizedRow.add(normalizedValue);
      }
      inputData.add(normalizedRow);
    }

    // Final input tensor shape: [1, 60, 6]
    final input = [inputData];
    // -----------------------------------------------------------

    // Prepare output shape (e.g., [1, 6] for 6 categories)
    final output =
        List.filled(_labels.length, 0.0).reshape([1, _labels.length]);

    // Run inference
    _interpreter.run(input, output);

    // Postprocess: find highest probability index (0 to 5)
    final List<double> probs = List<double>.from(output[0]);
    final int maxIndex = probs.indexOf(probs.reduce(max));

    // Return the label corresponding to the max index
    if (maxIndex >= 0 && maxIndex < _labels.length) {
      return _labels[maxIndex];
    } else {
      return "Unknown Activity";
    }
  }

  void close() {
    if (_isLoaded) _interpreter.close();
  }
}
