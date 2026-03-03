import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../workflow_models.dart';

class WorkflowStatusIcon extends StatefulWidget {
  const WorkflowStatusIcon({
    required this.state,
    required this.onTap,
    this.progress,
    this.constraintHint,
    this.reducedMotion,
    super.key,
  });

  final SmartWorkflowState state;
  final VoidCallback onTap;
  final SyncProgress? progress;
  final ConstraintHint? constraintHint;
  final bool? reducedMotion;

  @override
  State<WorkflowStatusIcon> createState() => _WorkflowStatusIconState();
}

class _WorkflowStatusIconState extends State<WorkflowStatusIcon>
    with TickerProviderStateMixin {
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  int _shakeTick = 0;

  @override
  void initState() {
    super.initState();
    _syncAnimations(previous: null);
  }

  @override
  void didUpdateWidget(covariant WorkflowStatusIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimations(previous: oldWidget.state);
  }

  @override
  void dispose() {
    _spinController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _syncAnimations({SmartWorkflowState? previous}) {
    final bool reduced = _isReducedMotion;
    if (widget.state == SmartWorkflowState.syncing && !reduced) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      _spinController.stop();
      _spinController.value = 0;
    }

    final bool pulseState =
        widget.state == SmartWorkflowState.healthy ||
        widget.state == SmartWorkflowState.deferredConstraints;
    if (pulseState && !reduced) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      _pulseController.stop();
      _pulseController.value = 0;
    }

    if (previous != widget.state &&
        widget.state == SmartWorkflowState.error &&
        !reduced) {
      setState(() {
        _shakeTick += 1;
      });
    }
  }

  bool get _isReducedMotion {
    if (widget.reducedMotion != null) {
      return widget.reducedMotion!;
    }
    return MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final ({IconData icon, Color color, String tooltip}) visual = _visualFor(
      widget.state,
      context,
    );
    final Widget icon = RotationTransition(
      turns: _spinController,
      child: Icon(visual.icon, color: visual.color, size: 18),
    );
    final Animation<double> scale = Tween<double>(begin: 1, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    return IconButton(
      onPressed: widget.onTap,
      tooltip: visual.tooltip,
      icon: TweenAnimationBuilder<double>(
        key: ValueKey<int>(_shakeTick),
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        builder: (BuildContext context, double t, Widget? child) {
          final double dx = math.sin(t * math.pi * 6) * 3.5 * (1 - t);
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: ScaleTransition(
          scale: scale,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: visual.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: icon,
          ),
        ),
      ),
    );
  }

  ({IconData icon, Color color, String tooltip}) _visualFor(
    SmartWorkflowState state,
    BuildContext context,
  ) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    switch (state) {
      case SmartWorkflowState.syncing:
        return (
          icon: Icons.sync,
          color: scheme.primary,
          tooltip: 'Syncing',
        );
      case SmartWorkflowState.healthy:
        return (
          icon: Icons.cloud_done,
          color: scheme.tertiary,
          tooltip: 'Up to date',
        );
      case SmartWorkflowState.deferredConstraints:
        return (
          icon: Icons.cloud_off,
          color: Colors.orange.shade700,
          tooltip: 'Waiting for constraints',
        );
      case SmartWorkflowState.error:
        return (
          icon: Icons.error_outline,
          color: scheme.error,
          tooltip: 'Needs attention',
        );
      case SmartWorkflowState.authRequired:
        return (
          icon: Icons.lock_outline,
          color: scheme.onSurfaceVariant,
          tooltip: 'Login required',
        );
      case SmartWorkflowState.idle:
        return (
          icon: Icons.cloud_queue,
          color: scheme.onSurfaceVariant,
          tooltip: 'Idle',
        );
    }
  }
}
