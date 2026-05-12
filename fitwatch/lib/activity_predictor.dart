import 'package:tflite_flutter/tflite_flutter.dart';
import 'dart:math';
import 'dart:typed_data';

// ------------------- GLOBAL NORMALIZATION CONSTANTS -------------------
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

class ActivityPredictor {
  late Interpreter _interpreter;

  static const int _sequenceLength = 60;

  final List<String> _labels = [
    'Walking',
    'Running',
    'Sitting',
    'Standing',
    'Stair Down',
    'Stair Up',
  ];

  /// 🔹 Model is created directly from buffer (isolate-safe)
  ActivityPredictor(Uint8List modelBuffer) {
    _interpreter = Interpreter.fromBuffer(modelBuffer);
  }

  /// 🔹 Synchronous — isolate friendly
  String predictActivity(List<Map<String, dynamic>> dataList) {
    List<Map<String, dynamic>> processed = List.from(dataList);

    // Ensure exactly 60 samples
    if (processed.length > _sequenceLength) {
      processed = processed.sublist(processed.length - _sequenceLength);
    } else if (processed.length < _sequenceLength) {
      final zeroMap = {
        'acc_x': 0.0,
        'acc_y': 0.0,
        'acc_z': 0.0,
        'gyro_x': 0.0,
        'gyro_y': 0.0,
        'gyro_z': 0.0,
      };
      processed = List<Map<String, dynamic>>.filled(
            _sequenceLength - processed.length,
            zeroMap,
          ) +
          processed;
    }

    // Normalize + build tensor
    final inputData = <List<double>>[];

    for (final row in processed) {
      final normalizedRow = <double>[];

      for (int i = 0; i < _FEATURE_KEYS.length; i++) {
        final key = _FEATURE_KEYS[i];
        final rawValue = (row[key] ?? 0.0).toDouble();
        final normalized = (rawValue - _MEANS[i]) / _STDS[i];
        normalizedRow.add(normalized);
      }

      inputData.add(normalizedRow);
    }

    // Shape: [1, 60, 6]
    final input = [inputData];
    final output =
        List.filled(_labels.length, 0.0).reshape([1, _labels.length]);

    _interpreter.run(input, output);

    final probs = List<double>.from(output[0]);
    final int maxIndex = probs.indexOf(probs.reduce(max));

    // 🚫 Label logic intentionally unchanged
    if (maxIndex > 0 && maxIndex <= _labels.length) {
      return _labels[maxIndex - 1];
    } else {
      return "Unknown Activity";
    }
  }

  void close() {
    _interpreter.close();
  }
}
