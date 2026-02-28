enum UiStatusKind { info, success, warn, error }

class BackupUiEvent {
  const BackupUiEvent({
    required this.kind,
    required this.message,
    this.actionHint,
  });

  final UiStatusKind kind;
  final String message;
  final String? actionHint;
}
