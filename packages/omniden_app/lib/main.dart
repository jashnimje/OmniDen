import 'package:flutter/material.dart';
import 'package:omniden_engine/omniden_engine.dart';

void main() => runApp(const OmniDenApp());

class OmniDenApp extends StatelessWidget {
  const OmniDenApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Omni Den',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00F5D4),
          brightness: Brightness.dark,
        ),
      ),
      home: const Scaffold(
        body: Center(child: Text('Omni Den engine $omnidenEngineVersion')),
      ),
    );
  }
}
