import 'dart:async';
import 'dart:io';

import 'package:fitwatch/activityPage.dart';
import 'package:fitwatch/analysis.dart';
import 'package:fitwatch/dataLogs.dart';
import 'package:fitwatch/profilePage.dart';
import 'package:fitwatch/utilities/activity_provider.dart';
import 'package:fitwatch/utilities/prediction_provider.dart';
import 'package:fitwatch/utilities/sensorDataRepository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:convert';
import 'package:geolocator/geolocator.dart';

import 'package:fitwatch/globals.dart' as globals;
import 'package:wakelock_plus/wakelock_plus.dart';

enum ConnectionType { bluetooth, mqtt }

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePage();
}

class _HomePage extends ConsumerState<HomePage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // late BuildContext _scaffoldContext;
  int currentPageIndex = 0;
  /*
  late MqttServerClient _client;
  */
  String _status = "Disconnected";
  // List<Map<String, dynamic>> _dataHistory = [];
  final _sensorRepo = SensorDataRepository();
  // final SensorDataRepository _sensorRepo =
  //     SensorDataRepository(DatabaseHelper.instance);
  ConnectionType? selectedConnection;

  bool _isCollecting = false;

  final List<Map<String, dynamic>> _newDataBuffer = [];

  /*StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _mqttSubscription;*/

  List<ScanResult> _recordList = [];
  StreamSubscription? _btStateSubscription;
  bool _isScanning = false;
  PersistentBottomSheetController? _bottomSheetController;
  // final _bleDataBuffer = <Map<String, dynamic>>[]; //Buffer for ble data
  // --- DUAL DEVICE STATE MANAGEMENT ---
  BluetoothDevice? _device1;
  BluetoothDevice? _device2;
  StreamSubscription<List<int>>? _sub1;
  StreamSubscription<List<int>>? _sub2;

  // Buffers to hold the LATEST value from each device
  Map<String, dynamic> _lastDataDevice1 = {};
  Map<String, dynamic> _lastDataDevice2 = {};

  // --- NEW BUFFERS (Replace old _newDataBuffer logic) ---
  final List<Map<String, dynamic>> _bufferDevice1 = [];
  final List<Map<String, dynamic>> _bufferDevice2 = [];
  static const int _batchSize = 50; // Triggers DB write every 50 packets
  DateTime? _sessionStartTime; // Efficiently track duration

  @override
  void initState() {
    super.initState();

    // _loadSavedData();
    // _connectToMqtt();
  }

  // Future<void> _loadSavedData() async {
  //   final prefs = await SharedPreferences.getInstance();
  //   final savedData = prefs.getString('sensor_data_history');
  //   if (savedData != null) {
  //     setState(() {
  //       _dataHistory = List<Map<String, dynamic>>.from(
  //           jsonDecode(savedData).map((e) => Map<String, dynamic>.from(e)));
  //     });
  //   }
  // }

  // Future<void> _saveData() async {
  //   final prefs = await SharedPreferences.getInstance();

  //   await prefs.setString('sensor_data_history', jsonEncode(_dataHistory));
  // }
  void Function(void Function())? _sheetSetState;

  Future<void> startScanning() async {
    try {
      _recordList.clear();
      _isScanning = true;
      setState(() {});

      await FlutterBluePlus.stopScan();
      await FlutterBluePlus.startScan(
        timeout: Duration(seconds: 30),
        androidUsesFineLocation: true,
      );

      FlutterBluePlus.scanResults.listen((results) {
        bool updated = false;
        for (var result in results) {
          if (!_recordList
              .any((r) => r.device.remoteId == result.device.remoteId)) {
            _recordList.add(result);
            _sheetSetState?.call(() {});
            updated = true;
            print('Found ${result.device.advName}');
          }
        }
        if (updated) {
          setState(() {
            _bottomSheetController ??= _showDeviceListSheet();
          });
        }
      });
    } catch (e) {
      print("Scan error: $e");
    } finally {
      _isScanning = false;
      setState(() {});
    }
  }

  Future<bool> _requestPermissions() async {
    if (Platform.isAndroid) {
      final status = await Permission.locationWhenInUse.request();
      return status.isGranted;
    }
    return true;
  }

  void _connectViaBluetooth() async {
    // Initialize Bluetooth and check hardware support
    if (await FlutterBluePlus.isSupported == false) {
      print("Bluetooth not supported by this device");
      return;
    }

    //Request location permissions
    bool permissionGranted = await _requestPermissions();
    if (!permissionGranted) return;

    //Check if location services are enabled
    bool isLocationServiceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!isLocationServiceEnabled) {
      //show dialog and redirect to location settings
      showDialog(
          context: context,
          builder: (context) => AlertDialog(
                title: Text("Location Services Off"),
                content: Text(
                    "Please tuen on location services (GPS) to scan Bluetooth devices."),
                actions: [
                  TextButton(
                    onPressed: () async {
                      Navigator.of(context).pop();
                      await Geolocator
                          .openLocationSettings(); //opens device settings
                    },
                    child: Text("Open Settings"),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text("Cancel"),
                  ),
                ],
              ));
      return;
    }

// Handle Bluetooth state changes
// note: if you have permissions issues you will get stuck at BluetoothAdapterState.unauthorized
    _btStateSubscription = FlutterBluePlus.adapterState.listen((state) async {
      if (state == BluetoothAdapterState.on) {
        // Ready to scan/connect
        print("Bluetooth is ON");
        await startScanning();
      } else if (Platform.isAndroid) {
        await FlutterBluePlus.turnOn();
      } else {
        // Handle disabled state
        print("Bluetooth is OFF");
      }
    });

// cancel to prevent duplicate listeners
    // subscription.cancel();
  }

  Future<void> _discoverServices(BluetoothDevice device, int slotIndex) async {
    try {
      List<BluetoothService> services = await device.discoverServices();

      // Find Service
      BluetoothService? targetService;
      try {
        targetService = services.firstWhere((service) => service.serviceUuid
            .toString()
            .toLowerCase()
            .replaceAll('-', '')
            .contains("4fafc20"));
      } catch (e) {
        print('Service not found for Device $slotIndex');
        return;
      }

      // Find Characteristic
      BluetoothCharacteristic? targetChar;
      try {
        targetChar = targetService.characteristics.firstWhere((c) =>
            c.characteristicUuid.toString().toLowerCase().contains("beb5483e"));
      } catch (e) {
        print('Characteristic not found for Device $slotIndex');
        return;
      }

      print(
          "Found characteristic for Slot $slotIndex: ${targetChar.characteristicUuid}");

      // 1. Process Initial Read (Gets data immediately without waiting for first notification)
      if (targetChar.properties.read) {
        await _processInitialBleRead(targetChar, slotIndex);
      }

      // 2. Setup Notifications (Uses the helper we just fixed)
      if (targetChar.properties.notify) {
        await _setupBleNotifications(targetChar, slotIndex);
      }
    } catch (e) {
      print("Discovery Error: $e");
    }
  }

  Future<void> _processInitialBleRead(
      BluetoothCharacteristic characteristic, int slotIndex) async {
    try {
      List<int> value = await characteristic.read();
      _processPacket(value, slotIndex); // UPDATED CALL
    } catch (e) {
      print('Error reading characteristic for Slot $slotIndex: $e');
    }
  }

  Future<void> _setupBleNotifications(
      BluetoothCharacteristic characteristic, int slotIndex) async {
    if (slotIndex == 1) {
      await _sub1?.cancel();
    } else {
      await _sub2?.cancel();
    }

    final subscription = characteristic.onValueReceived.listen((value) {
      _processPacket(value, slotIndex); // UPDATED CALL
    });

    if (slotIndex == 1) {
      _sub1 = subscription;
    } else {
      _sub2 = subscription;
    }

    try {
      await characteristic.setNotifyValue(true);
      print('BLE Notifications enabled for Slot $slotIndex');
    } catch (e) {
      print('Error enabling BLE notifications: $e');
    }
  }

  // Future<void> _flushBufferToDatabase() async {
  //   // 1. Create a safe copy of the data to write
  //   if (_dbBatchBuffer.isEmpty) return;

  //   final List<Map<String, dynamic>> batchToWrite = List.from(_dbBatchBuffer);

  //   // 2. Clear the main buffer immediately so new data can come in
  //   _dbBatchBuffer.clear();

  //   //print("Flushing ${batchToWrite.length} records to DB...");

  //   // 3. Write to DB using the method you just added
  //   // Note: This happens asynchronously, so it won't freeze the UI
  //   await _sensorRepo.insertBatch(batchToWrite);
  // }

  static const Map<int, String> activityLabelMap = {
    0: 'Walking',
    1: 'Running',
    2: 'Sitting',
    3: 'Standing',
    4: 'Stair Down',
    5: 'Stair Up',
  };
  // Add this to your class variables
  final List<Map<String, dynamic>> _dbBatchBuffer = [];

  void _processPacket(List<int> bytes, int slotIndex) {
    if (!_isCollecting) return;

    try {
      final String dataString = String.fromCharCodes(bytes).trim();
      if (dataString.isEmpty) return;

      final List<String> fields = dataString.split(',');

      // Ensure we have the minimum fields required for a prediction (index 2)
      if (fields.length < 3) return;

      // 1. Update the Prediction Provider immediately
      // We use tryParse to avoid crashes if the hardware sends malformed strings
      final int? label = int.tryParse(fields[2]);
      if (label != null) {
        // Use the notifier to update the state so listeners (like DataLogs) are alerted
        ref.read(predictionProvider.notifier).state = label;
      }

      // 2. Validate full packet length for database logging
      if (fields.length != 14) return;

      final Map<String, dynamic> logEntry = {
        'timestamp': DateTime.now().toIso8601String(),
        'activity': ref.read(activityProvider) ?? 'Unknown',
        'battery': int.tryParse(fields[0]) ?? 0,
        'imu_ts': int.tryParse(fields[1]) ?? 0,
        'label': label,
        'predicted_activity': int.tryParse(fields[3]) ?? 0,
        'steps': int.tryParse(fields[4]) ?? 0,
        'dist': double.tryParse(fields[5]) ?? 0.0,
        'speed': double.tryParse(fields[6]) ?? 0.0,
        'mag': double.tryParse(fields[7]) ?? 0.0,
        'ax': double.tryParse(fields[8]) ?? 0.0,
        'ay': double.tryParse(fields[9]) ?? 0.0,
        'az': double.tryParse(fields[10]) ?? 0.0,
        'gx': double.tryParse(fields[11]) ?? 0.0,
        'gy': double.tryParse(fields[12]) ?? 0.0,
        'gz': double.tryParse(fields[13]) ?? 0.0,
      };

      // 3. Buffer management
      if (slotIndex == 1) {
        _bufferDevice1.add(logEntry);
        if (_bufferDevice1.length >= _batchSize) _flushDevice1();
      } else {
        _bufferDevice2.add(logEntry);
        if (_bufferDevice2.length >= _batchSize) _flushDevice2();
      }
    } catch (e) {
      print("Parse Error in HomePage: $e");
    }
  }

  Future<void> _flushDevice1() async {
    if (_bufferDevice1.isEmpty) return;
    // Create a copy to write asynchronously
    final batch = List<Map<String, dynamic>>.from(_bufferDevice1);
    _bufferDevice1.clear();

    // Write to the specific table for Device 1
    await _sensorRepo.insertBatch('device1_logs', batch);
  }

  Future<void> _flushDevice2() async {
    if (_bufferDevice2.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(_bufferDevice2);
    _bufferDevice2.clear();

    // Write to the specific table for Device 2
    await _sensorRepo.insertBatch('device2_logs', batch);
  }

  // void _createMergedLogEntry() {
  //   final String timestamp = DateTime.now().toIso8601String();
  //   final activity = ref.read(activityProvider) ?? 'Unknown';

  //   // 1. Combine maps (this initially includes d1_activity and d2_activity)
  //   final Map<String, dynamic> mergedLog = {
  //     'timestamp': timestamp,
  //     'activity': activity,
  //     ..._lastDataDevice1, // Spreads d1_ keys
  //     ..._lastDataDevice2, // Spreads d2_ keys
  //   };

  //   // 2. Extract the specific strings (default to 'Wait' if missing)
  //   // String act1 = mergedLog['d1_activity'] ?? 'Wait';
  //   // String act2 = mergedLog['d2_activity'] ?? 'Wait';

  //   // // 3. Create the combined string for the valid 'activity' column
  //   // String combinedActivity;
  //   // if (act1 == 'Wait' && act2 == 'Wait') {
  //   //   combinedActivity = 'Wait';
  //   // } else if (act1 == act2) {
  //   //   combinedActivity = act1; // Both agree (e.g. "Walking")
  //   // } else if (act1 == 'Wait') {
  //   //   combinedActivity = act2; // Only Device 2 active
  //   // } else if (act2 == 'Wait') {
  //   //   combinedActivity = act1; // Only Device 1 active
  //   // } else {
  //   //   combinedActivity = "$act1 | $act2"; // Conflict (e.g. "Walking | Running")
  //   // }

  //   // // 4. Set the valid database column
  //   // mergedLog['activity'] = combinedActivity;

  //   // // 5. ⚠️ CRITICAL: Remove keys that don't exist in the database table
  //   mergedLog.remove('d1_activity');
  //   mergedLog.remove('d2_activity');

  //   _dbBatchBuffer.add(mergedLog);

  //   // 4. Check if buffer is full (Trigger the Batch Insert)
  //   if (_dbBatchBuffer.length >= 100) {
  //     _flushBufferToDatabase();
  //   }

  //   //_sensorRepo.insertRawData(mergedLog);
  // }

//Tap on any device -> stop the ongoing scanning process and then connect to the device
  Future<void> _connectToDevice(BluetoothDevice device) async {
    // 1. Check if we have a slot available
    int slotIndex = 0;
    if (_device1 == null) {
      slotIndex = 1;
    } else if (_device2 == null) {
      slotIndex = 2;
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Max 2 devices connected")));
      return;
    }

    try {
      FlutterBluePlus.stopScan();

      await device.connect();
      await device.requestMtu(256);

      device.connectionState.listen((BluetoothConnectionState state) {
        if (state == BluetoothConnectionState.disconnected) {
          _handleDisconnection(device);
        }
      });

      setState(() {
        if (slotIndex == 1) _device1 = device;
        if (slotIndex == 2) _device2 = device;

        // Update Status String based on connections
        if (_device1 != null && _device2 != null) {
          _status = "Both Connected";
        } else {
          _status = "Device $slotIndex Connected";
        }
        globals.isConnectedBle = true;
      });

      _showConnectionSuccessDialog(device, slotIndex);

      // Pass the slot index so we know which data buffer to fill
      await _discoverServices(device, slotIndex);
    } catch (e) {
      print('Connection Error: $e');
    }
  }

  void _handleDisconnection(BluetoothDevice device) {
    if (!mounted) return;
    setState(() {
      if (_device1 == device) {
        _device1 = null;
        _sub1?.cancel();
        _lastDataDevice1.clear();
      } else if (_device2 == device) {
        _device2 = null;
        _sub2?.cancel();
        _lastDataDevice2.clear();
      }

      if (_device1 == null && _device2 == null) {
        _status = "Disconnected";
        globals.isConnectedBle = false;
        _isCollecting = false;
      } else {
        _status = "Partial Connection";
      }
    });
  }

  /*Future<void> _connectToMqtt() async {
    setState(() {
      globals.isConnecting = true;
      _status = "Connecting...";
    });
    //Replace IP_ADDRESS with the actual MQTT broker IP

    _client =
        MqttServerClient.withPort('192.168.29.16', 'flutter_client', 1883);
    // MqttServerClient.withPort('192.168.0.141', 'flutter_client', 1883);

    _client.keepAlivePeriod = 30;
    _client.onConnected = _onConnected;
    _client.onDisconnected = _onDisconnected;

    try {
      await _client.connect();
      _client.subscribe('wearable/sensor_data', MqttQos.atLeastOnce);
      // _client.subscribe('sensor/esp', MqttQos.atLeastOnce);
      _client.updates?.listen((messages) {
        final message = messages[0].payload as MqttPublishMessage;
        final payload =
            MqttPublishPayload.bytesToStringAsString(message.payload.message);
        if (!mounted) return;
        _updateData(payload);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = "Connection failed";
        globals.isConnecting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('MQTT Connection Failed')),
      );
      return;
    }
  }*/

  void _onConnected() {
    if (!mounted) return;
    setState(() {
      _status = "Connected";
      globals.isConnecting = false;
      globals.isConnected = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("MQTT Connected")),
    );
  }

  void _onDisconnected() {
    if (!mounted) return;
    setState(() => _status = "Disconnected");
  }

  void _startCollection() {
    setState(() {
      _isCollecting = true;
      _sessionStartTime = DateTime.now(); // Mark start time

      // Clear buffers so we don't save old data
      _bufferDevice1.clear();
      _bufferDevice2.clear();
    });
    WakelockPlus.enable();
  }

  void _stopCollection() async {
    setState(() {
      _isCollecting = false;
    });
    WakelockPlus.disable();

    // 1. Flush any data remaining in the buffers
    await Future.wait([
      _flushDevice1(),
      _flushDevice2(),
    ]);

    // 2. Calculate duration efficiently (Start Time vs End Time)
    if (_sessionStartTime != null) {
      final now = DateTime.now();
      final durationSeconds = now.difference(_sessionStartTime!).inSeconds;
      final currentActivity = ref.read(activityProvider) ?? 'Unknown';

      if (durationSeconds > 0) {
        final today =
            "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
        final weekId = _sensorRepo.getWeekId(now);

        await _sensorRepo.updateDailySummary(
            today, currentActivity, durationSeconds);
        await _sensorRepo.updateWeeklySummary(
            weekId, currentActivity, durationSeconds);
      }
    }

    // 3. Cleanup old data
    await _sensorRepo.cleanupOldData();
  }

  void _updateData(String payload) {
    if (!_isCollecting) return; // Critical: Ignore all data when not collecting

    try {
      final data = jsonDecode(payload) as Map<String, dynamic>;
      // if (!mounted) return;
      // setState(() {
      //   _newDataBuffer.insert(0, {
      //     ...data,
      //     'activity': _currentActivity!,
      //   });
      // });
    } catch (e) {
      // print("Data parse error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    // print('ANALYSIS SCREEN DATA CHECK:');
    // print(
    //     'Total points: ${_isCollecting ? _newDataBuffer.length + _dataHistory.length : _dataHistory.length}');
    // if (_dataHistory.isNotEmpty) {
    //   print('First point acc_x: ${_dataHistory.first['acc_X']}');
    // }
    /*
    final ThemeData theme = Theme.of(context);
    */
    // _scaffoldContext = context;

    return Scaffold(
      key: _scaffoldKey,
      // extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // backgroundColor: const Color.fromARGB(255, 132, 169, 155),
        scrolledUnderElevation: 0.0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // backgroundColor: const Color.fromRGBO(96, 181, 255, 1),
        actions: [
          PopupMenuButton<ConnectionType>(
              initialValue: selectedConnection,
              onSelected: (ConnectionType connection) {
                setState(() {
                  selectedConnection = connection;
                });
                if (connection == ConnectionType.mqtt) {
                  //trigger MQTT connection
                  /*
                  _connectToMqtt();
                  */
                }
                if (connection == ConnectionType.bluetooth) {
                  _connectViaBluetooth();
                }
              },
              itemBuilder: (BuildContext context) =>
                  <PopupMenuEntry<ConnectionType>>[
                    const PopupMenuItem<ConnectionType>(
                      value: ConnectionType.mqtt,
                      child: Text('Connect via MQTT'),
                    ),
                    const PopupMenuItem<ConnectionType>(
                      value: ConnectionType.bluetooth,
                      child: Text("Connect via Bluetooth"),
                    )
                  ])
        ],
      ),
      bottomNavigationBar: NavigationBar(
        onDestinationSelected: (int index) {
          if (!mounted) return;
          setState(() {
            currentPageIndex = index;
          });
        },
        // indicatorColor: Color.fromRGBO(96, 181, 255, 1),
        indicatorColor: const Color.fromARGB(255, 132, 169, 155),
        selectedIndex: currentPageIndex,
        destinations: const <Widget>[
          NavigationDestination(
            selectedIcon: Icon(
              Icons.label_important,
              color: Colors.white,
            ),
            icon: Icon(Icons.label_important_outline),
            label: 'Activity',
          ),
          NavigationDestination(
            selectedIcon: Icon(
              Icons.insights,
              color: Colors.white,
            ),
            icon: Icon(Icons.insights_outlined),
            label: 'Data',
          ),
          // NavigationDestination(
          //     selectedIcon: Icon(
          //       Icons.analytics,
          //       color: Colors.white,
          //     ),
          //     icon: Icon(Icons.analytics_outlined),
          //     label: 'Analysis'),
          NavigationDestination(
            selectedIcon: Icon(
              Icons.person,
              color: Colors.white,
            ),
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
      body: Column(
        children: [
          if (globals.isConnecting || _isScanning)
            LinearProgressIndicator(
              color: Colors.white,
            ),
          Expanded(
            child: IndexedStack(
              index: currentPageIndex,
              children: [
                AnnotateActivity(
                  onStart: _startCollection,
                  onStop: _stopCollection,
                ),
                DataLogs(
                  // dataHistory: _isCollecting
                  //     ? [..._newDataBuffer, ..._dataHistory]
                  // : _dataHistory,
                  sensorRepo: _sensorRepo,
                  status: _status,
                ),
                // AnalysisScreen(
                //   // dataHistory: _isCollecting
                //   //     ? [..._newDataBuffer, ..._dataHistory]
                //   //     : _dataHistory,
                //   status: _status,
                // ),
                Profile(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PersistentBottomSheetController? _showDeviceListSheet() {
    final controller = _scaffoldKey.currentState?.showBottomSheet(
      elevation: 10,
      (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            _sheetSetState = setState;

            return Container(
              height: MediaQuery.of(context).size.height * 0.5,
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [BoxShadow(blurRadius: 10, color: Colors.black12)],
              ),
              child: Column(
                children: [
                  // --- HEADER ---
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Available Devices',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Row(
                        children: [
                          Icon(Icons.bluetooth,
                              color: _device1 != null
                                  ? Colors.blue
                                  : Colors.grey[300]),
                          const SizedBox(width: 4),
                          Icon(Icons.bluetooth,
                              color: _device2 != null
                                  ? Colors.blue
                                  : Colors.grey[300]),
                        ],
                      )
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(),

                  // --- LIST ---
                  Expanded(
                    child: _recordList.isEmpty
                        ? const Center(child: Text("Scanning..."))
                        : ListView.builder(
                            itemCount: _recordList.length,
                            itemBuilder: (context, index) {
                              final result = _recordList[index];
                              final device = result.device;

                              bool isConnected =
                                  (_device1?.remoteId == device.remoteId) ||
                                      (_device2?.remoteId == device.remoteId);

                              return Card(
                                color: isConnected
                                    ? Colors.green[50]
                                    : Colors.white,
                                elevation: 1,
                                child: ListTile(
                                  title: Text(device.advName.isNotEmpty
                                      ? device.advName
                                      : 'Unknown'),
                                  subtitle: Text(device.remoteId.toString()),
                                  trailing: isConnected
                                      ? const Icon(Icons.check_circle,
                                          color: Colors.green)
                                      : null,
                                  onTap: isConnected
                                      ? null
                                      : () async {
                                          await _connectToDevice(device);
                                          setState(() {});
                                        },
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    controller?.closed.then((_) {
      if (mounted) {
        setState(() {
          _bottomSheetController = null;
          _sheetSetState = null;
        });
      }
    });

    return controller;
  }

  void _showConnectionSuccessDialog(BluetoothDevice device, int slotIndex) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Connected!"),
        content: Text("Device linked to Slot $slotIndex"),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _bottomSheetController?.close();
    _btStateSubscription?.cancel();
    _sub1?.cancel();
    _sub2?.cancel();
    super.dispose();
    WakelockPlus.disable();
  }
}
