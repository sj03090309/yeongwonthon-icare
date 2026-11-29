import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

const _prefix = 'icare:family:v1:';
final _inviteToken = RegExp(r'^[A-Za-z0-9_-]{1,200}$');

bool get familyLinkQrAvailable =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

String encodeFamilyLinkQr(String code) => '$_prefix$code';

String? decodeFamilyLinkQr(String? payload) {
  if (payload == null ||
      payload.length > _prefix.length + 200 ||
      !payload.startsWith(_prefix)) {
    return null;
  }
  final code = payload.substring(_prefix.length);
  return _inviteToken.firstMatch(code)?.end == code.length ? code : null;
}

class FamilyLinkQr extends StatelessWidget {
  const FamilyLinkQr(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 180,
    child: QrImageView(
      data: encodeFamilyLinkQr(code),
      version: QrVersions.auto,
      padding: const EdgeInsets.all(24),
      backgroundColor: Colors.white,
      semanticsLabel: '가족 연결 QR 코드',
    ),
  );
}

class FamilyLinkQrScanner extends StatefulWidget {
  const FamilyLinkQrScanner({super.key});

  @override
  State<FamilyLinkQrScanner> createState() => _FamilyLinkQrScannerState();
}

class _FamilyLinkQrScannerState extends State<FamilyLinkQrScanner>
    with WidgetsBindingObserver {
  final _controller = MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _returning = false;
  bool _invalid = false;
  bool _cameraUnavailable = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startCamera());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returning || !_controller.value.hasCameraPermission) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(_startCamera());
    } else if (state == AppLifecycleState.inactive) {
      unawaited(_stopCamera());
    }
  }

  Future<void> _startCamera() async {
    if (_returning || _cameraUnavailable || _controller.value.isStarting) {
      return;
    }
    try {
      await _controller.start();
      if (mounted &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        await _stopCamera();
      }
    } on Exception {
      if (mounted && !_returning) setState(() => _cameraUnavailable = true);
    }
  }

  Future<void> _stopCamera() async {
    try {
      await _controller.stop();
    } on Exception {
      if (mounted && !_returning) setState(() => _cameraUnavailable = true);
    }
  }

  void _detect(BarcodeCapture capture) {
    if (!mounted || _returning || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    for (final barcode in capture.barcodes) {
      final code = decodeFamilyLinkQr(barcode.rawValue);
      if (code != null) {
        _finish(code);
        return;
      }
    }
    if (!_invalid && capture.barcodes.isNotEmpty) {
      setState(() => _invalid = true);
    }
  }

  void _finish([String? code]) {
    if (_returning) return;
    _returning = true;
    Navigator.of(context).pop(code);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  Widget _cameraMessage(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  Widget _aimingFrame(BuildContext context, BoxConstraints constraints) {
    final size = min(240.0, constraints.biggest.shortestSide * .72);
    return IgnorePointer(
      child: Center(
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.black54, width: 2),
            borderRadius: BorderRadius.circular(22),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2),
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('가족 연결 QR 스캔')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _invalid
                    ? '아이케어 가족 연결 QR이 아니에요. 부모님 화면의 QR을 읽어 주세요.'
                    : '부모님 화면에 표시된 가족 연결 QR을 카메라에 맞춰 주세요.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
          Expanded(
            child: _cameraUnavailable
                ? _cameraMessage('카메라를 열 수 없어요. 코드를 직접 입력해 주세요.')
                : MobileScanner(
                    controller: _controller,
                    onDetect: _detect,
                    overlayBuilder: _aimingFrame,
                    errorBuilder: (_, error) => _cameraMessage(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? '카메라 권한을 허용하거나 코드를 직접 입력해 주세요.'
                          : '카메라를 열 수 없어요. 코드를 직접 입력해 주세요.',
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: TextButton(
              onPressed: () => _finish(),
              child: const Text('코드 직접 입력'),
            ),
          ),
        ],
      ),
    ),
  );
}
