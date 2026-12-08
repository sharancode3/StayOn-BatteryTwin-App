import 'package:equatable/equatable.dart';

enum ExportMode {
  saveSaf('SAVE_SAF'),
  share('SHARE');

  const ExportMode(this.channelValue);
  final String channelValue;
}

enum ExportStatus {
  saved('EXPORT_SAVED'),
  shared('EXPORT_SHARED'),
  canceled('EXPORT_CANCELED'),
  unavailable('INTENT_NOT_RESOLVED'),
  failed('EXPORT_FAILED');

  const ExportStatus(this.code);
  final String code;
}

class ExportExecutionResult extends Equatable {
  const ExportExecutionResult({
    required this.status,
    required this.message,
    this.fileName,
  });

  final ExportStatus status;
  final String message;
  final String? fileName;

  @override
  List<Object?> get props => [status, message, fileName];
}

/// Port for user-initiated local JSON/CSV export via Android Storage Access
/// Framework or Android Share Sheet without broad storage permissions (`WF-12`).
abstract interface class EvidenceExportPort {
  Future<ExportExecutionResult> exportSanitizedFile({
    required String fileName,
    required String mimeType,
    required String content,
    required ExportMode mode,
  });
}
