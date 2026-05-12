import 'package:flutter/material.dart';
import 'package:fitwatch/utilities/sharedPrefsUtils.dart';
import 'package:flutter_login/flutter_login.dart';

class Login extends StatefulWidget {
  const Login({super.key});

  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final uidController = TextEditingController();
  late String uid;

  @override
  void dispose() {
    uidController.dispose();
    super.dispose();
  }

  Future<String?> onLogin(LoginData data) async {
    return null;
  }

  Future<String?> onRecoverPassword(String name) async {
    return null;
  }

  Future<String?> onSignup(SignupData data) async {
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Color.fromRGBO(188, 219, 242, 1),
      body: FlutterLogin(
        onLogin: onLogin,
        onRecoverPassword: onRecoverPassword,
        onSignup: onSignup,
        title: 'FitWatch',
        onSubmitAnimationCompleted: () =>
            Navigator.pushReplacementNamed(context, 'profileSetUp'),
        theme: LoginTheme(
          titleStyle: const TextStyle(
            color: Colors.black,
            fontFamily: 'Quicksand', // Ensure this font is in your pubspec.yaml
            letterSpacing: 4,
            fontSize: 35,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
