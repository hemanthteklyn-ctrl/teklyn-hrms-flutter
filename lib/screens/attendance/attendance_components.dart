import 'package:flutter/material.dart';

import '../../widgets/first_run_components.dart';

const attendanceBackground = Color(0xFFF5F7FB);
const attendanceSuccess = Color(0xFF0DAE6B);
const attendanceOrange = Color(0xFFC45B12);

class AttendanceCard extends StatelessWidget {
  const AttendanceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(15),
    this.color = Colors.white,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: color,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: FirstRunColors.border),
      ),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class AttendanceMetric extends StatelessWidget {
  const AttendanceMetric(this.icon, this.label, this.value, {super.key});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => AttendanceCard(
    color: attendanceBackground,
    padding: const EdgeInsets.all(10),
    child: Row(
      children: [
        Icon(icon, color: FirstRunColors.blue, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                label,
                style: const TextStyle(
                  color: FirstRunColors.secondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class AttendanceSheet extends StatelessWidget {
  const AttendanceSheet({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

Future<T?> showAttendanceSheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (_) => child,
    );
