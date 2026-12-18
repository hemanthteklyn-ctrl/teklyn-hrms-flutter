import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/first_run_controller.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/first_run_components.dart';
import '../../widgets/onboarding_illustration.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pages = PageController();

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    final copy = AppLocalizations.of(context);
    final slides = [
      (title: copy.trackingTitle, description: copy.trackingDescription),
      (title: copy.requestsTitle, description: copy.requestsDescription),
      (title: copy.offlineTitle, description: copy.offlineDescription),
    ];

    return FirstRunScaffold(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const TeklynMark(size: 36),
                TextButton(
                  onPressed: flow.saving ? null : flow.finishOnboarding,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: FirstRunColors.secondary,
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(copy.skip),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              key: const ValueKey('onboarding_pages'),
              controller: _pages,
              itemCount: slides.length,
              itemBuilder: (context, index) {
                final slide = slides[index];
                final isLast = index == slides.length - 1;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 13, 20, 24),
                  children: [
                    OnboardingIllustration(index: index),
                    const SizedBox(height: 23),
                    Text(
                      slide.title,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 1.17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      slide.description,
                      style: const TextStyle(
                        color: FirstRunColors.secondary,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    if (flow.saveFailed) ...[
                      const SizedBox(height: 8),
                      Text(
                        copy.saveError,
                        style: const TextStyle(color: FirstRunColors.error),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        FirstRunDots(active: index),
                        const SizedBox(width: 12),
                        Flexible(
                          child: FirstRunButton(
                            label: isLast ? copy.getStarted : copy.next,
                            loading: isLast && flow.saving,
                            onPressed: isLast
                                ? flow.finishOnboarding
                                : () => _pages.animateToPage(
                                    index + 1,
                                    duration: const Duration(milliseconds: 270),
                                    curve: Curves.easeOut,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
