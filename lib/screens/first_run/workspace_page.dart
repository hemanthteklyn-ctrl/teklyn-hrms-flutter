import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../config/app_router.dart';
import '../../controllers/first_run_controller.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../models/workspace.dart';
import '../../services/workspace_service.dart';
import '../../widgets/first_run_components.dart';

enum _Lookup { idle, loading, valid, invalid, unavailable }

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key});

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  final _field = TextEditingController();
  Timer? _debounce;
  int _attempt = 0;
  bool _scanning = false;
  _Lookup _state = _Lookup.idle;
  WorkspacePreview? _preview;

  void _updateCode(String input, {bool immediate = false}) {
    _debounce?.cancel();
    final attempt = ++_attempt;
    final code = WorkspaceService.normalizeCode(input);
    setState(() {
      _preview = null;
      _state = input.trim().isEmpty && !immediate
          ? _Lookup.idle
          : _Lookup.loading;
    });
    if (_state == _Lookup.idle) return;
    if (immediate) {
      unawaited(_validate(code, attempt));
    } else {
      _debounce = Timer(
        const Duration(milliseconds: 420),
        () => _validate(code, attempt),
      );
    }
  }

  Future<void> _validate(String? code, int attempt) async {
    if (code == null) {
      setState(() => _state = _Lookup.invalid);
      return;
    }
    try {
      final result = await context.read<WorkspaceService>().lookupCode(code);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _preview = result;
        _state = result == null ? _Lookup.invalid : _Lookup.valid;
      });
    } catch (_) {
      if (!mounted || attempt != _attempt) return;
      setState(() => _state = _Lookup.unavailable);
    }
  }

  Future<void> _scan() async {
    if (_scanning) return;
    _scanning = true;
    FocusScope.of(context).unfocus();
    try {
      final payload = await context.push<String>(AppRoutes.scanWorkspace);
      if (!mounted || payload == null) return;
      final rawCode = WorkspaceService.codeFromQr(payload);
      final code = WorkspaceService.normalizeCode(rawCode) ?? rawCode;
      _field.text = code.length > 64 ? code.substring(0, 64) : code;
      _updateCode(code, immediate: true);
    } finally {
      _scanning = false;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    final copy = AppLocalizations.of(context);
    final preview = _preview;
    final invalid = _state == _Lookup.invalid;
    return FirstRunScaffold(
      footer: FirstRunButton(
        label: copy.continueAction,
        loading: flow.saving,
        onPressed: preview == null ? null : () => flow.selectWorkspace(preview),
      ),
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
        children: [
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: TeklynMark(size: 56),
          ),
          const SizedBox(height: 20),
          Text(
            copy.joinTitle,
            style: const TextStyle(
              fontSize: 32,
              height: 1.14,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 9),
          Text(
            copy.joinDescription,
            style: const TextStyle(
              color: FirstRunColors.secondary,
              fontSize: 15,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 25),
          Text(
            copy.companyCode,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Semantics(
            label: copy.companyCode,
            child: TextField(
              key: const ValueKey('company_code'),
              controller: _field,
              enabled: !flow.saving,
              style: const TextStyle(
                color: FirstRunColors.ink,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              textDirection: TextDirection.ltr,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(64)],
              decoration: firstRunInput(
                hint: copy.companyCodePlaceholder,
                icon: Icons.apartment_rounded,
                invalid: invalid,
                active: _state == _Lookup.valid,
              ),
              onChanged: _updateCode,
              onSubmitted: (value) => _updateCode(value, immediate: true),
            ),
          ),
          const SizedBox(height: 5),
          if (invalid)
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: FirstRunColors.error,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      copy.invalidCode,
                      style: const TextStyle(
                        color: FirstRunColors.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              copy.codeHint,
              style: const TextStyle(
                color: FirstRunColors.secondary,
                fontSize: 12,
              ),
            ),
          if (_state == _Lookup.loading) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      color: FirstRunColors.blue,
                      strokeWidth: 2,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(copy.checkingCode)),
                ],
              ),
            ),
          ],
          if (_state == _Lookup.unavailable) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                copy.lookupUnavailable,
                style: const TextStyle(color: FirstRunColors.error),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => _updateCode(_field.text, immediate: true),
                child: Text(copy.retry),
              ),
            ),
          ],
          if (preview != null) ...[
            const SizedBox(height: 11),
            _WorkspacePreviewCard(preview: preview),
          ],
          if (flow.saveFailed) ...[
            const SizedBox(height: 10),
            Text(
              copy.saveError,
              style: const TextStyle(color: FirstRunColors.error),
            ),
          ],
          const SizedBox(height: 17),
          Row(
            children: [
              const Expanded(child: Divider(color: FirstRunColors.border)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Text(
                  copy.or,
                  style: const TextStyle(
                    color: FirstRunColors.secondary,
                    fontSize: 12,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: FirstRunColors.border)),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: flow.saving ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
            label: Text(copy.scanCode),
            style: OutlinedButton.styleFrom(
              foregroundColor: FirstRunColors.ink,
              minimumSize: const Size(0, 51),
              side: const BorderSide(color: FirstRunColors.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspacePreviewCard extends StatelessWidget {
  const _WorkspacePreviewCard({required this.preview});

  final WorkspacePreview preview;

  @override
  Widget build(BuildContext context) {
    final location = preview.location;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: FirstRunColors.successSurface,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          children: [
            const TeklynMark(size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preview.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (location != null && location.isNotEmpty)
                    Text(
                      location,
                      style: const TextStyle(
                        color: FirstRunColors.secondary,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.check_circle_outline_rounded,
              size: 20,
              color: FirstRunColors.success,
            ),
          ],
        ),
      ),
    );
  }
}
