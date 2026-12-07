import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'clinic_startup_stub.dart' as stub;
import 'theme/app_colors.dart';

class ClinicStartup extends StatefulWidget {
  const ClinicStartup({super.key, required this.onReady});

  final WidgetBuilder onReady;

  @override
  State<ClinicStartup> createState() => _ClinicStartupState();
}

class _ClinicStartupState extends State<ClinicStartup> {
  static const _channel = MethodChannel('com.nabidental.nabiDentalApp/services');
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isMacOS) {
      _ready = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    setState(() => _error = null);
    try {
      final result = await _channel.invokeMethod<String>('ensureStarted');
      if (!mounted) {
        return;
      }
      if (result == 'ready' || result == 'skipped') {
        setState(() => _ready = true);
        return;
      }
      setState(() => _error = result ?? 'Nabi Dental Clinic could not start.');
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = 'Nabi Dental Clinic could not start. Wait a moment and open it again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS || _ready) {
      return stub.ClinicStartup(onReady: widget.onReady);
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Nabi Dental Clinic',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: AppColors.text),
                  ),
                  const SizedBox(height: 16),
                  if (_error == null) ...[
                    const CircularProgressIndicator(color: AppColors.primary),
                    const SizedBox(height: 16),
                    const Text(
                      'Starting the clinic...',
                      style: TextStyle(color: AppColors.muted, fontSize: 16),
                    ),
                  ] else ...[
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.text, fontSize: 16)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _start, child: const Text('Try again')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
