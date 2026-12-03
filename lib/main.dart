import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/probe_repository.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: P.galleria,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const ConnectivityProbeApp());
}

class ConnectivityProbeApp extends StatelessWidget {
  const ConnectivityProbeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Connectivity Probe',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: FutureBuilder<ProbeRepository>(
        future: ProbeRepository.open(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                    child: Text('Non riesco ad aprire il database: ${snap.error}')),
              ),
            );
          }
          if (!snap.hasData) return const Scaffold();
          return HomeScreen(repo: snap.data!);
        },
      ),
    );
  }
}
