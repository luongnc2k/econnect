import 'package:client/features/student/model/class_session.dart';
import 'package:client/features/student/view/widgets/class_list_items.dart';
import 'package:flutter/material.dart';

class UpcomingClassListWidget extends StatelessWidget {
  final List<ClassSession> classes;
  final ValueChanged<ClassSession>? onClassTap;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;

  const UpcomingClassListWidget({
    super.key,
    required this.classes,
    this.onClassTap,
    this.shrinkWrap = false,
    this.physics,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: padding,
      shrinkWrap: shrinkWrap,
      physics: physics,
      itemCount: classes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final session = classes[index];
        return ClassCompactTile(
          session: session,
          onTap: onClassTap != null ? () => onClassTap!(session) : null,
        );
      },
    );
  }
}
