import 'package:flutter/material.dart';

@immutable
class BackupSemanticColors extends ThemeExtension<BackupSemanticColors> {
  const BackupSemanticColors({
    required this.infoBg,
    required this.infoFg,
    required this.successBg,
    required this.successFg,
    required this.warnBg,
    required this.warnFg,
    required this.errorBg,
    required this.errorFg,
  });

  final Color infoBg;
  final Color infoFg;
  final Color successBg;
  final Color successFg;
  final Color warnBg;
  final Color warnFg;
  final Color errorBg;
  final Color errorFg;

  @override
  BackupSemanticColors copyWith({
    Color? infoBg,
    Color? infoFg,
    Color? successBg,
    Color? successFg,
    Color? warnBg,
    Color? warnFg,
    Color? errorBg,
    Color? errorFg,
  }) {
    return BackupSemanticColors(
      infoBg: infoBg ?? this.infoBg,
      infoFg: infoFg ?? this.infoFg,
      successBg: successBg ?? this.successBg,
      successFg: successFg ?? this.successFg,
      warnBg: warnBg ?? this.warnBg,
      warnFg: warnFg ?? this.warnFg,
      errorBg: errorBg ?? this.errorBg,
      errorFg: errorFg ?? this.errorFg,
    );
  }

  @override
  BackupSemanticColors lerp(
    covariant ThemeExtension<BackupSemanticColors>? other,
    double t,
  ) {
    if (other is! BackupSemanticColors) {
      return this;
    }
    return BackupSemanticColors(
      infoBg: Color.lerp(infoBg, other.infoBg, t) ?? infoBg,
      infoFg: Color.lerp(infoFg, other.infoFg, t) ?? infoFg,
      successBg: Color.lerp(successBg, other.successBg, t) ?? successBg,
      successFg: Color.lerp(successFg, other.successFg, t) ?? successFg,
      warnBg: Color.lerp(warnBg, other.warnBg, t) ?? warnBg,
      warnFg: Color.lerp(warnFg, other.warnFg, t) ?? warnFg,
      errorBg: Color.lerp(errorBg, other.errorBg, t) ?? errorBg,
      errorFg: Color.lerp(errorFg, other.errorFg, t) ?? errorFg,
    );
  }
}
