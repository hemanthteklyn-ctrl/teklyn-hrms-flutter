import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/first_run_controller.dart';
import '../../controllers/login_controller.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/first_run_components.dart';

class WorkspaceAccessPage extends StatelessWidget {
  const WorkspaceAccessPage({super.key});

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    final login = context.watch<LoginController>();
    final copy = AppLocalizations.of(context);
    final checking =
        flow.access == WorkspaceAccess.checking ||
        flow.access == WorkspaceAccess.waiting;
    return FirstRunScaffold(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const TeklynMark(size: 56),
              const SizedBox(height: 24),
              if (checking) ...[
                const CircularProgressIndicator(color: FirstRunColors.blue),
                const SizedBox(height: 16),
                Text(copy.checkingAccess, textAlign: TextAlign.center),
              ] else ...[
                Text(
                  flow.access == WorkspaceAccess.denied
                      ? copy.workspaceDenied
                      : copy.workspaceUnavailable,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FirstRunButton(
                  label: copy.retry,
                  showArrow: false,
                  onPressed: flow.saving || login.isBusy
                      ? null
                      : flow.verifyMembership,
                ),
              ],
              const SizedBox(height: 12),
              TextButton(
                onPressed: flow.saving || login.isBusy
                    ? null
                    : () => flow.selectWorkspace(null),
                child: Text(copy.changeWorkspace),
              ),
              TextButton(
                onPressed: flow.saving || login.isBusy ? null : login.signOut,
                child: Text(copy.signOut),
              ),
              if (flow.saveFailed || login.errorMessage != null)
                Text(
                  flow.saveFailed ? copy.saveError : login.errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: FirstRunColors.error),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
