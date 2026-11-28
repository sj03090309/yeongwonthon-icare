import 'package:flutter/foundation.dart';

bool get androidRecoveryEnabled =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

enum RecoveryKind { connection, timeout, unexpected, informational }

class IcareRequestFailure implements Exception {
  const IcareRequestFailure(
    this.message, {
    this.kind = RecoveryKind.informational,
    this.statusCode,
  });

  static const connection = IcareRequestFailure(
    'Wi-Fi 또는 모바일 데이터를 확인해 주세요.',
    kind: RecoveryKind.connection,
  );
  static const timeout = IcareRequestFailure(
    '잠시 후 다시 불러와 주세요.',
    kind: RecoveryKind.timeout,
  );
  static const unexpected = IcareRequestFailure(
    '일시적인 문제가 발생했어요. 잠시 후 다시 시도해 주세요.',
    kind: RecoveryKind.unexpected,
  );

  factory IcareRequestFailure.from(Object error) => error is IcareRequestFailure
      ? error
      : androidRecoveryEnabled
      ? unexpected
      : IcareRequestFailure(error.toString());

  final String message;
  final RecoveryKind kind;
  final int? statusCode;

  String? get title => switch (kind) {
    RecoveryKind.connection => '연결이 원활하지 않아요',
    RecoveryKind.timeout => '응답이 늦어지고 있어요',
    RecoveryKind.unexpected || RecoveryKind.informational => null,
  };

  @override
  String toString() => message;
}
