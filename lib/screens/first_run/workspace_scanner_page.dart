import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../config/app_router.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/first_run_components.dart';

class WorkspaceScannerPage extends StatefulWidget {
  const WorkspaceScannerPage({super.key});

  @override
  State<WorkspaceScannerPage> createState() => _WorkspaceScannerPageState();
}

class _WorkspaceScannerPageState extends State<WorkspaceScannerPage> {
  bool _closed = false;

  void _onDetect(BarcodeCapture capture) {
    if (!mounted || _closed) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (barcode.format != BarcodeFormat.qrCode ||
          value == null ||
          value.trim().isEmpty) {
        continue;
      }
      _close(value);
      break;
    }
  }

  void _close([String? value]) {
    if (_closed) return;
    _closed = true;
    if (context.canPop()) {
      context.pop(value);
    } else {
      // A direct link has no caller waiting for a scan result.
      context.go(AppRoutes.workspace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = AppLocalizations.of(context);
    final isSupported =
        kIsWeb ||
        switch (defaultTargetPlatform) {
          TargetPlatform.android ||
          TargetPlatform.iOS ||
          TargetPlatform.macOS => true,
          _ => false,
        };
    return Scaffold(
      backgroundColor: FirstRunColors.ink,
      appBar: AppBar(
        backgroundColor: FirstRunColors.ink,
        foregroundColor: Colors.white,
        title: Text(copy.scanCode),
        leading: CloseButton(onPressed: _close),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: isSupported
                  ? MobileScanner(
                      onDetect: _onDetect,
                      errorBuilder: (context, error) => _ScannerMessage(
                        error.errorCode ==
                                MobileScannerErrorCode.permissionDenied
                            ? copy.cameraDenied
                            : copy.cameraUnavailable,
                      ),
                      overlayBuilder: (context, constraints) => IgnorePointer(
                        child: Center(
                          child: FractionallySizedBox(
                            widthFactor: .64,
                            heightFactor: .58,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : _ScannerMessage(copy.cameraUnavailable),
            ),
            if (isSupported)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Text(
                  copy.qrInstruction,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: _close,
                child: Text(copy.cancel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScannerMessage extends StatelessWidget {
  const _ScannerMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );
}
