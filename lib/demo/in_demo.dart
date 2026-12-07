import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the app is running the demo. [DemoSession] overrides it with true;
/// everywhere else it is false. Nothing the demo shows is stored, so a feature
/// that writes a flag (What's new) asks this first.
final inDemoProvider = Provider<bool>((ref) => false);
