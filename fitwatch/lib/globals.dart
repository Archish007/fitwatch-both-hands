library;

import 'package:flutter/material.dart';

String name = "";
String age = "";
String height = "";
String weight = "";
String uid = "";
bool isConnected = false;
bool isConnecting = false;
bool isConnectedBle = false;

final Map<String, List<Color>> defaultActivities = {
  'WALK': [Colors.blue, Colors.blue.shade200],
  'RUN': [Colors.red, Colors.red.shade200],
  'SIT': [Colors.amber, Colors.amber.shade200],
  'STAND': [Colors.orange, Colors.orange.shade200],
  'STAIR_DOWN': [Colors.deepOrange, Colors.deepOrange.shade200],
  'STAIR_UP': [Colors.lightGreen, Colors.lightGreen.shade200],
  'CLAPPING': [Colors.pink, Colors.pink.shade200],
  'COUGHING': [Colors.purple, Colors.purple.shade200],
  'DRINKING_LEFT': [Colors.cyan, Colors.cyan.shade200],
  'DRINKING_RIGHT': [Colors.teal, Colors.teal.shade200],
  'KNOCKING_LEFT': [Colors.indigo, Colors.indigo.shade200],
  'KNOCKING_RIGHT': [Colors.blueGrey, Colors.blueGrey.shade200],
  'PHONE_CALL_LEFT': [Colors.lightBlue, Colors.lightBlue.shade200],
  'PHONE_CALL_RIGHT': [Colors.indigoAccent, Colors.indigoAccent.shade200],
  'CYCLING': [Colors.green, Colors.green.shade200],
  'KEYBOARD_TYPING': [Colors.grey, Colors.grey.shade300],
  'ELEVATOR_UP': [Colors.deepPurple, Colors.deepPurple.shade200],
  'ELEVATOR_DOWN': [Colors.brown, Colors.brown.shade200],
};
