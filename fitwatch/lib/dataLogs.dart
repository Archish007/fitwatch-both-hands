import 'dart:async';
import 'package:fitwatch/activity_predictor.dart';
import 'package:fitwatch/utilities/sensorDataRepository.dart';
import 'package:flutter/material.dart';
import 'package:fitwatch/session_data.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:riverpod/legacy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DataLogs extends ConsumerStatefulWidget {
  final String status;
  final SensorDataRepository sensorRepo;
  const DataLogs({super.key, required this.status, required this.sensorRepo});

  @override
  ConsumerState<DataLogs> createState() => _DataLogsState();
}

class _DataLogsState extends ConsumerState<DataLogs> {
  static const int pageSize = 100;
  final PagingController<int, Map<String, dynamic>> _pagingController =
      PagingController(firstPageKey: 0);

  final session = SessionData();
  late StreamSubscription<List<Map<String, dynamic>>> _dataSubscription;

  // ⚡️ NEW: Timer to pace the prediction loop (replaces Python's time.sleep)
  Timer? _predictionTimer;
  static const int _WINDOW_SIZE = 60; // 60 samples
  static const int _STRIDE = 60; // Non-overlapping windows

  final activityPredictorProvider = Provider<ActivityPredictor>((ref) {
    final predictor = ActivityPredictor();
    // Do NOT call predictor.loadModel() here, it's called in initState
    ref.onDispose(() => predictor.close());
    return predictor;
  });

  final activityStateProvider = StateProvider<String>((ref) => 'unknown');

  @override
  void initState() {
    super.initState();

    _pagingController.addPageRequestListener((pageKey) {
      _fetchPage(pageKey);
    });

    // 🧠 Load the ML model first, then start listening to data stream and pacing
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final predictor = ref.read(activityPredictorProvider);
      try {
        await predictor.loadModel(); // Load the TFLite or ML model

        if (mounted) {
          // Display success dialog or use a simpler non-blocking indicator
          print('✅ TFLite model loaded successfully.');
        }

        _setupDataStream(); // Start accumulating raw data
        _startPredictionPacing(); // Start the timed prediction loop
      } catch (e) {
        if (mounted) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Error'),
              content: Text('❌ Failed to load model:\n$e'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _pagingController.dispose();
    _dataSubscription.cancel();
    _predictionTimer?.cancel(); // ⚡️ NEW: Cancel the prediction timer
    super.dispose();
  }

  // 1️⃣ Refactored to accumulate raw data and sync IDs for history
  void _setupDataStream() {
    _dataSubscription =
        widget.sensorRepo.getRealtimeDataStream().listen((data) {
      if (!mounted || data.isEmpty) return;

      setState(() {
        // Accumulate incoming data into the buffer
        session.liveData.addAll(data);

        // 🔑 FIX: This is the essential step for history sync!
        // It updates the set of IDs currently in the live buffer.
        // This set is used by _fetchPage to filter out these records.
        session.liveIds = session.liveData.map((e) => e['id'] as int).toSet();

        // NOTE: The buffer is NOT truncated here. It grows until
        // _startPredictionPacing consumes it with the _STRIDE.
      });
    });
  }

  // 2️⃣ NEW: Paced prediction loop using PREDICTION_INTERVAL
  void _startPredictionPacing() {
    // PREDICTION_INTERVAL is imported from 'activity_predictor.dart'
    _predictionTimer = Timer.periodic(PREDICTION_INTERVAL, (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }

      // Check for enough data to fill a non-overlapping window
      if (session.liveData.length >= _WINDOW_SIZE) {
        // Extract the window (latest 60 samples)
        final dataWindow =
            session.liveData.sublist(session.liveData.length - _WINDOW_SIZE);

        // Predict
        try {
          final predictor = ref.read(activityPredictorProvider);
          final prediction = await predictor.predictActivity(dataWindow);

          // Update Riverpod state
          ref.read(activityStateProvider.notifier).state = prediction;

          // 🧠 Advance the buffer by _STRIDE (60) - Matches Python's stride=60
          // This ensures non-overlapping predictions
          setState(() {
            // Remove the processed data from the beginning of the buffer
            // Use sublist to keep only the remaining data
            session.liveData = session.liveData.sublist(_STRIDE);
          });
        } catch (e) {
          print('Prediction error: $e');
        }
      } else {
        // Data buffer is still filling up. Wait for the next interval.
        print('Buffer filling: ${session.liveData.length}/$_WINDOW_SIZE');
      }
    });
  }

  Future<void> _fetchPage(int pageKey) async {
    try {
      final logs = await widget.sensorRepo.getRawData(
        limit: pageSize,
        beforeId: pageKey == 0 ? null : pageKey,
      );
      // This is where session.liveIds is used to filter out live data
      final filteredLogs =
          logs.where((row) => !session.liveIds.contains(row['id'])).toList();
      final isLastPage = filteredLogs.length < pageSize;
      if (isLastPage) {
        _pagingController.appendLastPage(filteredLogs);
      } else {
        final nextPageKey = filteredLogs.last['id'];
        _pagingController.appendPage(filteredLogs, nextPageKey);
      }
    } catch (error) {
      _pagingController.error = error;
    }
  }

  Widget _buildDataRow(Map<String, dynamic> data) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.grey[200]!))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          SizedBox(
            width: 60,
            child: Text(
              data['timestamp'].toString().split('T').last.split('.').first,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          _buildSensorChip(
              'A',
              '${(data['acc_x'] ?? 0.0).toStringAsFixed(1)}'
                  '/${(data['acc_y'] ?? 0.0).toStringAsFixed(1)}'
                  '/${(data['acc_z'] ?? 0.0).toStringAsFixed(1)}'),
          _buildSensorChip(
              'G',
              '${(data['gyro_x'] ?? 0.0).toStringAsFixed(1)}'
                  '/${(data['gyro_y'] ?? 0.0).toStringAsFixed(1)}'
                  '/${(data['gyro_z'] ?? 0.0).toStringAsFixed(1)}'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _getActivityColor(data['activity']),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              data['activity'].toString().substring(0, 3).toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSensorChip(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 10)),
        Text(value, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Color _getActivityColor(String activity) {
    // This color mapping needs to be updated to match the new predicted labels (Walking, Running, etc.)
    switch (activity.toLowerCase()) {
      case 'walking':
        return Colors.blue;
      case 'running':
        return Colors.green;
      case 'stair down':
        return Colors.red;
      case 'stair up':
        return Colors.deepOrange;
      case 'sitting':
        return Colors.amber;
      case 'standing':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final predictedActivity = ref.watch(activityStateProvider);
    return Scaffold(
      // AppBar commented out for brevity, but kept in original code
      // appBar: ...,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                Row(
                  children: [
                    Text("Prediction: $predictedActivity",
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 25),
                const Text("CURRENT READING",
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                session.liveData.isNotEmpty
                    ? _buildDataRow(session.liveData.first)
                    : _buildDataRow({
                        'timestamp': '--:--:--',
                        'acc_x': 0.0,
                        'acc_y': 0.0,
                        'acc_z': 0.0,
                        'gyro_x': 0.0,
                        'gyro_y': 0.0,
                        'gyro_z': 0.0,
                        'activity': 'waiting'
                      }),
              ],
            ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.all(8.0),
            child: Text("LIVE DATA",
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          if (session.liveData.isNotEmpty)
            Flexible(
              flex: 2,
              child: ListView.builder(
                // shrinkWrap: true,
                itemCount: session.liveData.length,
                itemBuilder: (context, index) =>
                    _buildDataRow(session.liveData[index]),
              ),
            ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.all(8.0),
            child:
                Text("HISTORY", style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          Flexible(
            flex: 3,
            child: PagedListView<int, Map<String, dynamic>>(
              pagingController: _pagingController,
              builderDelegate: PagedChildBuilderDelegate<Map<String, dynamic>>(
                itemBuilder: (context, item, index) => _buildDataRow(item),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
