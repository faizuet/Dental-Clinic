import 'package:flutter/widgets.dart';

class ClinicStartup extends StatelessWidget {
  const ClinicStartup({super.key, required this.onReady});

  final WidgetBuilder onReady;

  @override
  Widget build(BuildContext context) => onReady(context);
}
