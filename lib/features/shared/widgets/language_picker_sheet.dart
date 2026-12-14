import 'package:flutter/material.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../domain/services/language_catalogue_service.dart';

/// Searchable bottom-sheet language selector displaying native names, ISO codes,
/// and recently used languages.
Future<LanguageEntry?> showLanguagePickerSheet({
  required BuildContext context,
  required String title,
  required List<LanguageEntry> languages,
  String? selectedCode,
  List<String> recentCodes = const [],
  bool allowNone = false,
  String noneLabel = 'No Translation (Keep Original)',
}) {
  return showModalBottomSheet<LanguageEntry?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _LanguagePickerSheet(
      title: title,
      languages: languages,
      selectedCode: selectedCode,
      recentCodes: recentCodes,
      allowNone: allowNone,
      noneLabel: noneLabel,
    ),
  );
}

class _LanguagePickerSheet extends StatefulWidget {
  final String title;
  final List<LanguageEntry> languages;
  final String? selectedCode;
  final List<String> recentCodes;
  final bool allowNone;
  final String noneLabel;

  const _LanguagePickerSheet({
    required this.title,
    required this.languages,
    this.selectedCode,
    this.recentCodes = const [],
    this.allowNone = false,
    required this.noneLabel,
  });

  @override
  State<_LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

class _LanguagePickerSheetState extends State<_LanguagePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = widget.languages
        .where((l) => l.matchesQuery(_query))
        .toList();

    final recentEntries = _query.isEmpty
        ? widget.recentCodes
            .map((code) => widget.languages.where((l) => l.code == code).firstOrNull)
            .whereType<LanguageEntry>()
            .toList()
        : const <LanguageEntry>[];

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space16,
                AppTokens.space16,
                AppTokens.space16,
                AppTokens.space8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(widget.title, style: theme.textTheme.titleLarge),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.space16,
                vertical: AppTokens.space4,
              ),
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search language, native name, or code...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            if (widget.allowNone && _query.isEmpty)
              ListTile(
                leading: const Icon(Icons.do_not_disturb_on_outlined),
                title: Text(widget.noneLabel),
                trailing: widget.selectedCode == null
                    ? const Icon(Icons.check_rounded, color: AppTokens.brandPrimary)
                    : null,
                onTap: () => Navigator.pop(
                  context,
                  const LanguageEntry(code: '', name: 'None', nativeName: ''),
                ),
              ),
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  if (recentEntries.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: Text(
                        'RECENT',
                        style: theme.textTheme.labelMedium?.copyWith(
                          letterSpacing: 0.9,
                        ),
                      ),
                    ),
                    ...recentEntries.map((entry) => _buildTile(entry, theme)),
                    const Divider(),
                  ],
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(AppTokens.space24),
                      child: Center(child: Text('No matching languages found')),
                    )
                  else
                    ...filtered.map((entry) => _buildTile(entry, theme)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTile(LanguageEntry entry, ThemeData theme) {
    final isSelected = entry.code == widget.selectedCode;
    return ListTile(
      title: Text(entry.name),
      subtitle: Text('${entry.nativeName} • ${entry.code.toUpperCase()}'),
      trailing: isSelected
          ? const Icon(Icons.check_rounded, color: AppTokens.brandPrimary)
          : null,
      onTap: () => Navigator.pop(context, entry),
    );
  }
}
