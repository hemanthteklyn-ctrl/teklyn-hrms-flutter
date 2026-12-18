import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../controllers/first_run_controller.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/first_run_components.dart';

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    final copy = AppLocalizations.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1, -.4),
              end: Alignment(1, .5),
              colors: [
                Color(0xFF1E40E6),
                Color(0xFF3157F7),
                FirstRunColors.purple,
              ],
              stops: [0, .48, 1],
            ),
          ),
          child: SafeArea(
            child: SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    const Spacer(flex: 4),
                    const TeklynMark(size: 96, inverted: true),
                    const SizedBox(height: 17),
                    Text(
                      copy.appName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.8,
                      ),
                    ),
                    const SizedBox(height: 17),
                    Text(
                      copy.splashTagline,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFDBE2FF),
                        fontSize: 15,
                        height: 1.4,
                      ),
                    ),
                    const Spacer(flex: 5),
                    if (flow.startupFailed) ...[
                      Text(
                        copy.startupError,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                      TextButton(
                        onPressed: flow.initialize,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                        ),
                        child: Text(copy.retry),
                      ),
                    ] else
                      const FirstRunDots(active: 0, onGradient: true),
                    const SizedBox(height: 10),
                    Text(
                      copy.splashCredit,
                      style: const TextStyle(
                        color: Color(0xFFDBE2FF),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 26),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
