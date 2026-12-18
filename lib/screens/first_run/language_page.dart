import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/first_run_controller.dart';
import '../../l10n/app_languages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/first_run_components.dart';

class LanguagePage extends StatefulWidget {
  const LanguagePage({super.key});

  @override
  State<LanguagePage> createState() => _LanguagePageState();
}

class _LanguagePageState extends State<LanguagePage> {
  String _selection = 'en';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final flow = context.watch<FirstRunController>();
    final copy = AppLocalizations.of(context);
    final languages = appLanguages.where((language) {
      return language.name.toLowerCase().contains(_query) ||
          language.nativeName.toLowerCase().contains(_query);
    }).toList();
    return FirstRunScaffold(
      footer: FirstRunButton(
        label: copy.continueAction,
        loading: flow.saving,
        pill: true,
        onPressed: () => flow.chooseLanguage(_selection),
      ),
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 15, 20, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TeklynMark(size: 44),
                  const SizedBox(height: 10),
                  Text(
                    copy.chooseLanguage,
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    copy.languageDescription(appLanguages.length),
                    style: const TextStyle(
                      color: FirstRunColors.secondary,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    style: const TextStyle(
                      color: FirstRunColors.ink,
                      fontSize: 14,
                    ),
                    decoration: firstRunInput(
                      hint: copy.searchLanguages,
                      icon: Icons.search_rounded,
                    ),
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                  ),
                  if (flow.saveFailed) ...[
                    const SizedBox(height: 8),
                    Text(
                      copy.saveError,
                      style: const TextStyle(color: FirstRunColors.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.builder(
              itemCount: languages.isEmpty ? 1 : languages.length,
              itemBuilder: (context, index) {
                if (languages.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(copy.noLanguages),
                  );
                }
                final language = languages[index];
                final selected = language.code == _selection;
                final subtitle = switch (language.code) {
                  'hi' || 'gu' || 'mr' => copy.india,
                  'ar' => copy.rightToLeft,
                  _ => language.nativeName,
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_query.isEmpty && (index == 0 || index == 7))
                      Padding(
                        padding: const EdgeInsets.only(top: 5, bottom: 8),
                        child: Text(
                          index == 0 ? copy.suggested : copy.allLanguages,
                          style: const TextStyle(
                            color: FirstRunColors.secondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    Semantics(
                      selected: selected,
                      button: true,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: flow.saving
                              ? null
                              : () =>
                                    setState(() => _selection = language.code),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        language.name,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle,
                                        style: const TextStyle(
                                          color: FirstRunColors.secondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  color: selected
                                      ? FirstRunColors.blue
                                      : const Color(0xFFCBD5E1),
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: FirstRunColors.border),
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
