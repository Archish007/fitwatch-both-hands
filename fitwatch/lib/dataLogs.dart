import 'dart:async';
//import 'package:fitwatch/activity_predictor.dart';
import 'package:fitwatch/timeProvider.dart';
import 'package:fitwatch/utilities/csvExporter.dart';
import 'package:fitwatch/utilities/prediction_provider.dart';
import 'package:fitwatch/utilities/sensorDataRepository.dart';
import 'package:flutter/material.dart';
import 'package:fitwatch/session_data.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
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
  final PagingController<int, Map<String, dynamic>> _pagingController1 =
      PagingController(firstPageKey: 0);
  List<Map<String, dynamic>> _liveData1 = [];
  Set<int> _liveIds1 = {};
  StreamSubscription? _sub1;

  // --- DEVICE 2 STATE ---
  final PagingController<int, Map<String, dynamic>> _pagingController2 =
      PagingController(firstPageKey: 0);
  List<Map<String, dynamic>> _liveData2 = [];
  Set<int> _liveIds2 = {};
  StreamSubscription? _sub2;

  final session = SessionData();

  // final activityPredictorProvider = Provider<ActivityPredictor>((ref) {
  //   final predictor = ActivityPredictor();
  //   // Do NOT call predictor.loadModel() here, it's called in initState
  //   ref.onDispose(() => predictor.close());
  //   return predictor;
  // });

  // Uint8List? _modelBuffer;

  // Future<void> _loadModelBuffer() async {
  //   final byteData = await rootBundle.load('assets/model.tflite');
  //   _modelBuffer = byteData.buffer.asUint8List();
  // }

  // Isolate? _activityIsolate;
  // SendPort? _activitySendPort;
  // final ReceivePort _mainReceivePort = ReceivePort();

  // Future<void> _startActivityIsolate() async {
  //   await _loadModelBuffer(); // STEP 2

  //   _activityIsolate = await Isolate.spawn(
  //     activityIsolateEntry,
  //     {
  //       'sendPort': _mainReceivePort.sendPort,
  //       'model': _modelBuffer!,
  //     },
  //   );

  //   _mainReceivePort.listen((message) {
  //     if (message is SendPort) {
  //       // Isolate ready
  //       _activitySendPort = message;
  //     } else if (message is String) {
  //       // Prediction received
  //       ref.read(activityStateProvider.notifier).state = message;
  //       ref.read(predictionTimeProvider.notifier).state =
  //           DateTime.now().toIso8601String();
  //     }
  //   });
  // }

  // final activityStateProvider = StateProvider<String>((ref) => 'unknown');
  // final predictionTimeProvider = StateProvider<String>((ref) => 'N/A');

  @override
  void initState() {
    super.initState();

    // Setup History Loader for Device 1
    _pagingController1.addPageRequestListener((pageKey) {
      _fetchPage(pageKey, 'device1_logs', _pagingController1, _liveIds1);
    });

    // Setup History Loader for Device 2
    _pagingController2.addPageRequestListener((pageKey) {
      _fetchPage(pageKey, 'device2_logs', _pagingController2, _liveIds2);
    });

    // WidgetsBinding.instance.addPostFrameCallback((_) async {
    //   _setupStreams();
    // });

    // 🧠 Load the ML model first, then start listening to data stream and pacing
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _setupDataStream();
      //_startPredictionPacing();
      // final predictor = ref.read(activityPredictorProvider);
      // try {
      //   await predictor.loadModel(); // Load the TFLite or ML model

      //   if (mounted) {
      //     // Display success dialog or use a simpler non-blocking indicator
      //     //print('✅ TFLite model loaded successfully.');
      //   }

      //    // Start accumulating raw data
      //    // Start the timed prediction loop
      // } catch (e) {
      //   if (mounted) {
      //     // showDialog(
      //     //   context: context,
      //     //   builder: (context) => AlertDialog(
      //     //     title: const Text('Error'),
      //     //     content: Text('❌ Failed to load model:\n$e'),
      //     //     actions: [
      //     //       TextButton(
      //     //         onPressed: () => Navigator.pop(context),
      //     //         child: const Text('OK'),
      //     //       ),
      //     //     ],
      //     //   ),
      //     // );
      //   }
      // }
    });
  }

  @override
  void dispose() {
    _pagingController1.dispose();
    _pagingController2.dispose();
    _sub1?.cancel();
    _sub2?.cancel();
    _uiUpdateTimer?.cancel(); // Always cancel!
    super.dispose();
  }

  void _setupDataStream() {
    _sub1 = widget.sensorRepo
        .getRealtimeDataStream(tableName: 'device1_logs')
        .listen((data) {
      if (!mounted || data.isEmpty) return;
      startActivityTimer();
      _updateLiveData(data, _pagingController1, (newData, newIds) {
        setState(() {
          _liveData1 = newData;
          _liveIds1 = newIds;
        });
      });
    });

    // DEVICE 2 STREAM
    _sub2 = widget.sensorRepo
        .getRealtimeDataStream(tableName: 'device2_logs')
        .listen((data) {
      if (!mounted || data.isEmpty) return;
      startActivityTimer();
      _updateLiveData(data, _pagingController2, (newData, newIds) {
        setState(() {
          _liveData2 = newData;
          _liveIds2 = newIds;
        });
      });
    });
    // if (_activitySendPort != null && session.liveData.length >= 60) {
    //   final window = session.liveData.take(60).toList();
    //   final replyPort = ReceivePort();

    //   _activitySendPort!.send({
    //     'data': window,
    //     'replyPort': replyPort.sendPort,
    //   });

    //   replyPort.listen((prediction) {
    //     ref.read(activityStateProvider.notifier).state = prediction;
    //   });
    // }
  }

  static const List<String> activityLabels = [
    'walk',
    'run',
    'sit',
    'stand',
    'stair down',
    'stair up',
    'clapping',
    'coughing',
    'drinking left',
    'drinking right',
    'knocking left',
    'knocking right',
    'phone call left',
    'phone call right',
    'cycling',
    'keyboard typing',
    'elevator up',
    'elevator down',
  ];
  String curActivity = 'unknown';
  int _throttledActivity = 0;
  Timer? _uiUpdateTimer;
  bool _isTimerRunning = false;

  void _compareAndUpdateActivity() {
    // 1. Get the current "live" value from your provider
    final int currentValue = ref.read(predictionProvider) ?? 0;

    // 2. Safety: Ignore if index is invalid (prevents the -1 crash)
    if (currentValue <= 0 || currentValue > activityLabels.length) return;

    setState(() {
      String newLabel = activityLabels[currentValue - 1];

      // 3. Compare with the PREVIOUS throttled value
      if (_throttledActivity != 0 && currentValue != _throttledActivity) {
        String oldLabel = activityLabels[_throttledActivity - 1];
        curActivity = "$oldLabel to $newLabel";
      } else {
        curActivity = newLabel;
      }

      // 4. Update the tracker for the next 3-second check
      _throttledActivity = currentValue;
    });
  }

  void startActivityTimer() {
    if (_isTimerRunning) return;
    _isTimerRunning = true;

    _uiUpdateTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      // 1. Run the comparison logic
      _compareAndUpdateActivity();
    });
  }

  void _updateLiveData(
      List<Map<String, dynamic>> data,
      PagingController<int, Map<String, dynamic>> controller,
      Function(List<Map<String, dynamic>>, Set<int>) onUpdate) {
    int? latestHistoryId = controller.itemList?.isNotEmpty == true
        ? controller.itemList!.first['id'] as int
        : null;

    if (latestHistoryId != null) {
      final newLive =
          data.where((entry) => entry['id'] > latestHistoryId).toList();
      final newIds = newLive.map((e) => e['id'] as int).toSet();
      onUpdate(newLive, newIds);
    } else {
      final newIds = data.map((e) => e['id'] as int).toSet();
      onUpdate(data, newIds);
    }
  }

  Future<void> _handleExport() async {
    try {
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(child: CircularProgressIndicator()),
      );

      ref.watch(timeProvider).setEnd();
      final exporter = ref.read(csvExporterProvider);
      await exporter.exportDataRange();

      // Hide loading indicator
      if (mounted) Navigator.pop(context);
    } catch (e) {
      // Hide loading and show error
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Export failed: $e")),
        );
      }
    }
  }

  Future<void> _fetchPage(
    int pageKey,
    String tableName,
    PagingController<int, Map<String, dynamic>> controller,
    Set<int> liveIds,
  ) async {
    try {
      final logs = await widget.sensorRepo.getRawData(
        tableName: tableName, // NEW PARAMETER
        limit: pageSize,
        beforeId: pageKey == 0 ? null : pageKey,
      );

      final filteredLogs =
          logs.where((row) => !liveIds.contains(row['id'])).toList();

      final isLastPage = filteredLogs.length < pageSize;

      if (isLastPage) {
        controller.appendLastPage(filteredLogs);
      } else {
        final nextPageKey = filteredLogs.last['id'];
        controller.appendPage(filteredLogs, nextPageKey);
      }
    } catch (error) {
      controller.error = error;
    }
  }

// --- HELPER: Extract specific activity from merged string ---
  String _getDeviceActivity(String? fullActivity, String prefix) {
    if (fullActivity == null) return 'unknown';
    if (!fullActivity.contains('|'))
      return fullActivity; // Legacy or single data

    final parts = fullActivity.split('|');
    if (parts.isEmpty) return 'unknown';

    // If prefix is d1, take first part. If d2, take second part.
    if (prefix == 'd1_') return parts[0].trim();
    if (prefix == 'd2_' && parts.length > 1) return parts[1].trim();

    return parts[0].trim(); // Fallback
  }

  Widget _buildDataRow(Map<String, dynamic> data) {
    // Dynamically fetch keys based on prefix (d1_ax, d2_ax, etc.)
    final ax = data['ax'] ?? 0.0;
    final ay = data['ay'] ?? 0.0;
    final az = data['az'] ?? 0.0;
    final gx = data['gx'] ?? 0.0;
    final gy = data['gy'] ?? 0.0;
    final gz = data['gz'] ?? 0.0;
    final activityStr = data['activity'] ?? 'unknown';

    // Parse the merged activity string
    //final activityStr = _getDeviceActivity(data['activity'], prefix);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.grey[200]!))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Timestamp
          SizedBox(
            width: 60,
            child: Text(
              data['timestamp'].toString().split('T').last.split('.').first,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          // Accelerometer
          _buildSensorChip('A',
              '${ax.toStringAsFixed(1)}/${ay.toStringAsFixed(1)}/${az.toStringAsFixed(1)}'),
          // Gyroscope
          _buildSensorChip('G',
              '${gx.toStringAsFixed(1)}/${gy.toStringAsFixed(1)}/${gz.toStringAsFixed(1)}'),
          // Activity Label
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _getActivityColor(activityStr),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              activityStr.length > 3
                  ? activityStr.substring(0, 3).toUpperCase()
                  : activityStr.toUpperCase(),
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
    // Normalize string to match keys regardless of case or spaces/underscores
    String normalizedActivity = activity.toLowerCase().replaceAll('_', ' ');

    switch (normalizedActivity) {
      // --- PREDEFINED ACTIVITIES (Keep these to enforce your specific theme) ---
      case 'walking':
        return Colors.blue;
      case 'walking upstairs':
      case 'stair up':
        return const Color.fromARGB(255, 112, 198, 86);
      case 'walking downstairs':
      case 'stair down':
        return Colors.red;
      case 'sitting':
        return Colors.amber;
      case 'standing':
        return Colors.orange;
      case 'laying':
        return const Color.fromARGB(255, 109, 66, 183);
      case 'riding cycle':
        return Colors.teal;
      case 'riding motorcycle':
        return Colors.deepPurple;
      case 'phone call':
        return Colors.indigo;
      case 'washing hands':
        return Colors.cyan;
      case 'clapping':
        return Colors.pink;
      case 'opening jar':
        return Colors.brown;
      case 'holding tv remote':
        return Colors.blueGrey;
      case 'switching lights':
      case 'switching on/off lights':
        return Colors.lime;
      case 'keyboard typing':
        return Colors.grey; // Specific choice for typing

      // --- DYNAMIC / USER ADDED ACTIVITIES ---
      default:
        // This generates a stable, consistent color based on the text characters.
        // "Jumping" will always result in the same color, "Boxing" will result in another.
        return Colors
            .primaries[activity.hashCode.abs() % Colors.primaries.length];
    }
  }

  // --- REUSABLE VIEW FOR EACH TAB ---
  Widget _buildDeviceView(List<Map<String, dynamic>> liveData,
      PagingController<int, Map<String, dynamic>> controller) {
    return Column(
      children: [
        const SizedBox(height: 15),
        // Inside _buildDeviceView...
        Row(
          children: [
            const Text("Prediction: ",
                style: TextStyle(fontWeight: FontWeight.bold)),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 5),
              child: Text(
                curActivity,
                key: ValueKey<String>(
                    curActivity), // Crucial for the animation to trigger
                style: TextStyle(
                  color:
                      curActivity.contains('to') ? Colors.orange : Colors.blue,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),

        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text("CURRENT READING",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ),
        ),
        const SizedBox(height: 8),
        // Show latest live data or placeholder
        liveData.isNotEmpty
            ? _buildDataRow(liveData.first)
            : _buildDataRow({'timestamp': '--:--:--', 'activity': 'wait'}),

        const Divider(height: 20, thickness: 1),

        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text("LIVE BUFFER",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ),
        ),

        // Live Data List
        if (liveData.isNotEmpty)
          Flexible(
            flex: 2,
            child: ListView.builder(
              itemCount: liveData.length,
              itemBuilder: (context, index) => _buildDataRow(liveData[index]),
            ),
          ),

        const Divider(height: 1),
        Padding(
          padding: EdgeInsets.all(8.0),
          child: Row(
            children: [
              Text("HISTORY",
                  style: TextStyle(
                      fontWeight: FontWeight.bold, color: Colors.grey)),
              TextButton.icon(
                onPressed: _handleExport,
                icon: const Icon(Icons.download, size: 18),
                label: const Text("Export CSV"),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ),

        // History List (Shared Controller, Different View)
        Flexible(
          flex: 3,
          child: PagedListView<int, Map<String, dynamic>>(
            pagingController: controller,
            builderDelegate: PagedChildBuilderDelegate<Map<String, dynamic>>(
              itemBuilder: (context, item, index) => _buildDataRow(item),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2, // 2 Devices
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false, // Don't show back button if nested
          toolbarHeight: 0, // Hide standard toolbar, keep only TabBar
          bottom: const TabBar(
            labelColor: Colors.blue,
            unselectedLabelColor: Colors.grey,
            indicatorColor: Colors.blue,
            tabs: [
              Tab(icon: Icon(Icons.watch), text: "Device 1"),
              Tab(icon: Icon(Icons.watch_outlined), text: "Device 2"),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildDeviceView(
                _liveData1, _pagingController1), // View for Device 1 columns
            _buildDeviceView(
                _liveData2, _pagingController2), // View for Device 2 columns
          ],
        ),
      ),
    );
  }
}
