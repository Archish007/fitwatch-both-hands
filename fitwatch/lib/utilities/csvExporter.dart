import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:file_saver/file_saver.dart';
import 'package:fitwatch/timeProvider.dart';
import 'package:fitwatch/utilities/activity_provider.dart';
import 'package:fitwatch/utilities/sensorDataRepository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final csvExporterProvider = Provider((ref) {
  return CsvExporter(SensorDataRepository(), ref);
});

class CsvExporter {
  final SensorDataRepository _repo;
  final Ref ref;

  CsvExporter(this._repo, this.ref);

  Future<void> exportDataRange() async {
    final activity = ref.read(activityProvider);
    final timeManager = ref.read(timeProvider);
    final start = timeManager.startTime;
    final end = timeManager.endTime;

    if (start == null) {
      throw Exception("Start time is not set. Cannot export.");
    }

    final effectiveEnd = end ?? DateTime.now();

    // 1. Fetch RAW data
    final List<Map<String, dynamic>> rawData =
        await _repo.getDataForExport(start, effectiveEnd);

    if (rawData.isEmpty) {
      throw Exception("No data found for this time range.");
    }

    // 2. Separate the data back into two lists
    final List<Map<String, dynamic>> d1List =
        rawData.where((row) => row['device'] == 'Device_1').toList();

    final List<Map<String, dynamic>> d2List =
        rawData.where((row) => row['device'] == 'Device_2').toList();

    // 3. Define Wide Headers (Added predicted columns)
    final List<String> headers = [
      'timestamp',
      'activity_label',
      'D1_timestamp',
      'D1_label',
      'D1_acc_X',
      'D1_acc_Y',
      'D1_acc_Z',
      'D1_gyro_X',
      'D1_gyro_Y',
      'D1_gyro_Z',
      'D2_timestamp',
      'D2_label',
      'D2_acc_X',
      'D2_acc_Y',
      'D2_acc_Z',
      'D2_gyro_X',
      'D2_gyro_Y',
      'D2_gyro_Z',
    ];
    List<List<dynamic>> rows = [];
    rows.add(headers);

    // 4. Merge Logic
    int maxLength =
        d1List.length > d2List.length ? d1List.length : d2List.length;

    for (int i = 0; i < maxLength; i++) {
      final d1 = i < d1List.length ? d1List[i] : null;
      final d2 = i < d2List.length ? d2List[i] : null;

      final String timestamp = d1?['timestamp'] ?? d2?['timestamp'] ?? '';
      final String actLabel =
          d1?['activity'] ?? d2?['activity'] ?? activity ?? '';

      // --- Helper to convert Int -> String Label ---
      // String getPredictedLabel(Map<String, dynamic>? deviceData) {
      //   if (deviceData == null || deviceData['predicted_activity'] == null) {
      //     return '';
      //   }
      //   int index = deviceData['predicted_activity'] as int;
      //   if (index >= 0 && index < _activityLabels.length) {
      //     return _activityLabels[index - 1]; // Assuming 0 means "Unknown"
      //   }
      //   return 'Unknown ($index)'; // Fallback for bad indices
      // }

      rows.add([
        timestamp,
        actLabel,
        // --- Device 1 Data ---
        d1?['imu_ts'] ?? '',
        d1?['predicted_activity'], // NEW VALUE
        d1?['ax'] ?? '', d1?['ay'] ?? '', d1?['az'] ?? '',
        d1?['gx'] ?? '', d1?['gy'] ?? '', d1?['gz'] ?? '',
        // --- Device 2 Data ---
        d2?['imu_ts'] ?? '',
        d2?['predicted_activity'], // NEW VALUE
        d2?['ax'] ?? '', d2?['ay'] ?? '', d2?['az'] ?? '',
        d2?['gx'] ?? '', d2?['gy'] ?? '', d2?['gz'] ?? '',
      ]);
    }

    // 5. Generate and Save CSV
    String csvString = const ListToCsvConverter().convert(rows);
    Uint8List bytes = Uint8List.fromList(csvString.codeUnits);

    final fileName =
        'fitwatch_merged_${start.month}-${start.day}_${start.hour}-${start.minute}';

    await FileSaver.instance.saveAs(
      name: fileName,
      bytes: bytes,
      fileExtension: 'csv',
      mimeType: MimeType.csv,
    );
  }
}
