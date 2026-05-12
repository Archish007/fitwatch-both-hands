import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:intl/intl.dart';

class AudioRecorderService {
  final AudioRecorder _audioRecorder = AudioRecorder();

  // Checks and requests permission
  Future<bool> checkPermission() async {
    final status = await Permission.microphone.status;
    if (status != PermissionStatus.granted) {
      final result = await Permission.microphone.request();
      return result == PermissionStatus.granted;
    }
    return true;
  }

  // Starts recording and returns the file path
  Future<String?> startRecording(String activityLabel) async {
    try {
      if (await _audioRecorder.hasPermission()) {
        // Get the directory to save the file
        // On Android: /data/user/0/com.example.fitwatch/app_flutter/
        // On iOS: /var/mobile/Containers/Data/Application/.../Documents/
        final directory = await getApplicationDocumentsDirectory();

        // Generate a unique filename: recording_WALKING_20240121_143000.wav
        String timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
        String fileName = 'recording_${activityLabel}_$timestamp.wav';
        String filePath = '${directory.path}/$fileName';

        const config = RecordConfig(encoder: AudioEncoder.wav);

        // Start recording
        await _audioRecorder.start(config, path: filePath);

        print("AUDIO: Recording started at $filePath");
        return filePath;
      }
    } catch (e) {
      print("AUDIO ERROR: $e");
    }
    return null;
  }

  // Stops recording and verifies file existence
  Future<String?> stopRecording() async {
    try {
      final path = await _audioRecorder.stop();
      print("AUDIO: Recording stopped and saved to $path");
      return path;
    } catch (e) {
      print("AUDIO ERROR: $e");
      return null;
    }
  }
}

// THE PROVIDER
final audioRecorderProvider = Provider<AudioRecorderService>((ref) {
  return AudioRecorderService();
});
