import 'package:fitwatch/utilities/sharedPrefsUtils.dart';
import 'package:flutter/material.dart';
import 'package:fitwatch/loginPage.dart';
import 'package:fitwatch/profilePage.dart';
import 'package:fitwatch/profileSetUp.dart';
import 'package:fitwatch/home.dart';
import 'package:fitwatch/session_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String initialScreen = await getInitialRoute();
  SessionData().liveData = [];
  SessionData().liveIds = {};
  runApp(
    ProviderScope(
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        debugShowCheckedModeBanner: false,
        initialRoute: initialScreen,
        routes: {
          'login': (context) => Login(),
          // 'register': (context) => Register(),
          'profile': (context) => Profile(),
          'profileSetUp': (context) => ProfileSetUp(),
          'home': (context) => HomePage(),
        },
      ),
    ),
  );
}
