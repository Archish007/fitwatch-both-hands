// ignore_for_file: use_build_context_synchronously

import 'package:fitwatch/timeProvider.dart';
import 'package:fitwatch/utilities/activity_provider.dart';
import 'package:fitwatch/widgets/gradientButton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fitwatch/globals.dart' as globals;

class AnnotateActivity extends ConsumerStatefulWidget {
  final Function() onStart;
  final Function() onStop;

  const AnnotateActivity({
    super.key,
    required this.onStart,
    required this.onStop,
  });

  @override
  ConsumerState<AnnotateActivity> createState() => _AnnotateActivityState();
}

class _AnnotateActivityState extends ConsumerState<AnnotateActivity>
    with WidgetsBindingObserver {
  String? _selectedActivity;
  bool _isCollecting = false;

  // Controller for the new activity input
  final TextEditingController _activityController = TextEditingController();

  // Key for SharedPreferences
  static const String _prefsKey = 'custom_activities_list';

  // Keep a separate map of defaults so we can distinguish custom ones easily
  // Updated default activities based on your new list

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // --------- PERISTENCE LOGIC END ---------

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _activityController.dispose();
    super.dispose();
  }

  void _handleActivitySelect(String activity) {
    ref.read(activityProvider.notifier).state = activity;
    setState(() {
      _selectedActivity = activity;
    });
    if (_isCollecting) {
      widget.onStart();
    }
  }

  void _handleStartPressed(BuildContext context) async {
    if (_selectedActivity == null) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Activity Required"),
          content: const Text("Please select an activity before starting."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("OK"),
            )
          ],
        ),
      );
    } else {
      widget.onStart();
      ref.read(timeProvider).setStart();
      setState(() => _isCollecting = true);
      FlutterForegroundTask.startService(
        notificationTitle: 'FitWatch is Recording',
        notificationText: 'Activity: $_selectedActivity',
      );
    }
  }

  void _handleStopPressed() {
    widget.onStop();
    setState(() => _isCollecting = false);
  }

  // @override
  // void didChangeAppLifecycleState(AppLifecycleState state) {
  //   if (state == AppLifecycleState.paused ||
  //       state == AppLifecycleState.detached) {
  //     if (_isCollecting) {
  //       print("App closing/pausing - Force stopping recording");
  //       _handleStopPressed();
  //     }
  //   }
  // }

  void _confirmDelete(String key) {
    // Basic safety check: Don't show delete for original hardcoded defaults
    // if you want to protect them (Logic also handled in Provider)
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete Activity"),
        content: Text(
            "Are you sure you want to remove '${key.replaceAll('_', ' ')}'?"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel")),
          TextButton(
            onPressed: () {
              ref.read(activityListProvider.notifier).deleteActivity(key);
              Navigator.pop(context);
            },
            child: const Text("Delete", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activitiesMap = ref.watch(activityListProvider);
    final activityKeys = activitiesMap.keys.toList();
    final selectedActivity = ref.watch(activityProvider);
    return Stack(
      children: [
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white10,
                Color.fromRGBO(224, 224, 224, 1),
              ],
              stops: [0.09, 0.55],
            ),
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          body: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    "Human Activity Monitoring and Recognition",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontFamily: 'Merriweather',
                        fontSize: 35,
                        color: Colors.black87,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),

                  _buildAddActivityRow(),

                  const SizedBox(height: 20),

                  // Activity Buttons Grid
                  ..._buildActivityButtons(),

                  const SizedBox(height: 0),
                  _buildCollectionStatus(),
                  const SizedBox(height: 8),
                  _buildControlButtons(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddActivityRow() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _activityController,
            decoration: InputDecoration(
              hintText: "Add custom activity...",
              filled: true,
              fillColor: Colors.white70,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (value) {
              ref.read(activityListProvider.notifier).addActivity(value);
              _activityController.clear();
            },
          ),
        ),
        const SizedBox(width: 10),
        ElevatedButton(
          onPressed: () {
            ref
                .read(activityListProvider.notifier)
                .addActivity(_activityController.text);
            _activityController.clear();
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.black87,
            shape: const CircleBorder(),
            padding: const EdgeInsets.all(16),
          ),
          child: const Icon(Icons.add, color: Colors.white),
        ),
      ],
    );
  }

  List<Widget> _buildActivityButtons() {
    final activitiesMap = ref.watch(activityListProvider);

    List<Widget> buttonRows = [];
    List<Widget> currentRow = [];

    activitiesMap.entries.toList().asMap().forEach((index, entry) {
      final isSelected = _selectedActivity == entry.key;
      final isActive = _isCollecting && isSelected;

      double fontSize = entry.key.length > 15 ? 14 : 18;

      currentRow.add(
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4.0),
            child: GestureDetector(
              onLongPress: () => _confirmDelete(entry.key),
              child: RaisedGradientButton(
                isActive: isActive,
                isSelected: isSelected,
                gradient: LinearGradient(
                  colors: entry.value,
                ),
                onPressed: () => _handleActivitySelect(entry.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Text(
                    entry.key.replaceAll('_', ' '),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.black87,
                        fontSize: fontSize,
                        fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      if (currentRow.length == 2 || index == activitiesMap.length - 1) {
        if (currentRow.length == 1 && index == activitiesMap.length - 1) {
          currentRow.add(const Expanded(child: SizedBox()));
        }

        buttonRows.add(Row(children: currentRow));
        buttonRows.add(const SizedBox(height: 10));
        currentRow = [];
      }
    });

    return buttonRows;
  }

  Widget _buildCollectionStatus() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _isCollecting
          ? Text(
              "Recording: ${_selectedActivity?.replaceAll('_', ' ')}",
              key: ValueKey(_selectedActivity),
              style: const TextStyle(
                color: Colors.green,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            )
          : const Text(
              'Select an activity',
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 16,
              ),
            ),
    );
  }

  Widget _buildControlButtons() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ElevatedButton.icon(
            onPressed: () {
              if (globals.isConnected || globals.isConnectedBle) {
                if (_isCollecting) {
                  _handleStopPressed();
                } else {
                  _handleStartPressed(context);
                }
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text("Waiting for the connection...")),
                );
              }
            },
            icon: Icon(
              _isCollecting ? Icons.stop : Icons.play_arrow,
              color: Colors.white,
            ),
            label: Text(
              _isCollecting ? "Stop" : "Start",
              style: const TextStyle(color: Colors.white),
            ),
            style: ElevatedButton.styleFrom(
              elevation: 5,
              backgroundColor: _isCollecting ? Colors.red : Colors.green,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }
}
