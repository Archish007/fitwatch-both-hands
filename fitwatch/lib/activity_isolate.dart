import 'dart:isolate';
import 'dart:typed_data';
import 'activity_predictor.dart';

void activityIsolateEntry(Map<String, dynamic> args) {
  final SendPort mainSendPort = args['sendPort'];
  final Uint8List modelBuffer = args['model'];

  final ReceivePort isolateReceivePort = ReceivePort();

  // Send isolate's SendPort back to main isolate
  mainSendPort.send(isolateReceivePort.sendPort);

  // Create predictor INSIDE isolate
  final predictor = ActivityPredictor(modelBuffer);

  isolateReceivePort.listen((message) {
    final List<Map<String, dynamic>> window = message['data'];
    final SendPort replyPort = message['replyPort'];

    final prediction = predictor.predictActivity(window);

    replyPort.send(prediction);
  });
}
