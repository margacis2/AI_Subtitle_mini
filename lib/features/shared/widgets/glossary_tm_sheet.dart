import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/app_haptics.dart';
import '../../../data/database/app_database.dart';
import '../../../domain/services/translation_cache_glossary.dart';

/// Modal bottom sheet for managing the SQLite Custom Terminology Glossary
/// and inspecting/clearing the offline Translation Memory cache.
Future<void> showGlossaryAndTmSheet(
  BuildContext context, {
  String initialSourceLang = '*',
  String initialTargetLang = '*',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _GlossaryTmSheet(
      initialSourceLang: initialSourceLang,
      initialTargetLang: initialTargetLang,
    ),
  );
}

class _GlossaryTmSheet extends StatefulWidget {
  final String initialSourceLang;
  final String initialTargetLang;

  const _GlossaryTmSheet({
    required this.initialSourceLang,
    required this.initialTargetLang,
  });

  @override
  State<_GlossaryTmSheet> createState() => _GlossaryTmSheetState();
}

class _GlossaryTmSheetState extends State<_GlossaryTmSheet> {
  final AppDatabase _db = AppDatabase();
  List<GlossaryRule> _rules = [];
  int _tmCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final rows = await _db.getGlossaryTerms();
    final tm = await _db.getTranslationMemoryCount();
    if (!mounted) return;
    setState(() {
      _rules = rows.map(GlossaryRule.fromMap).toList();
      _tmCount = tm;
      _loading = false;
    });
  }

  Future<void> _addOrEditRule([GlossaryRule? existing]) async {
    final srcCtrl = TextEditingController(text: existing?.sourceTerm ?? '');
    final tgtCtrl = TextEditingController(text: existing?.targetTerm ?? '');
    final srcLangCtrl = TextEditingController(
      text: existing?.sourceLang ?? widget.initialSourceLang,
    );
    final tgtLangCtrl = TextEditingController(
      text: existing?.targetLang ?? widget.initialTargetLang,
    );
    bool caseSensitive = existing?.caseSensitive ?? false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add Glossary Term' : 'Edit Glossary Term'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: srcCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Source Term (e.g. AI Subtitle Mini)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tgtCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Preferred Translation (e.g. ஏஐ சப்டைட்டில்)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: srcLangCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Source (* = any)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: tgtLangCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Target (* = any)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: caseSensitive,
                  onChanged: (v) => setDialogState(() => caseSensitive = v ?? false),
                  title: const Text('Case-sensitive match'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && srcCtrl.text.trim().isNotEmpty && tgtCtrl.text.trim().isNotEmpty) {
      await _db.upsertGlossaryTerm(
        id: existing?.id ?? const Uuid().v4(),
        sourceTerm: srcCtrl.text.trim(),
        targetTerm: tgtCtrl.text.trim(),
        sourceLang: srcLangCtrl.text.trim().isEmpty ? '*' : srcLangCtrl.text.trim().toLowerCase(),
        targetLang: tgtLangCtrl.text.trim().isEmpty ? '*' : tgtLangCtrl.text.trim().toLowerCase(),
        caseSensitive: caseSensitive,
      );
      AppHaptics.light();
      await _reload();
    }
    srcCtrl.dispose();
    tgtCtrl.dispose();
    srcLangCtrl.dispose();
    tgtLangCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollCtrl) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.menu_book_rounded),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Terminology Glossary & Cache',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Term'),
                    onPressed: () => _addOrEditRule(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Translation Memory: $_tmCount cached cues',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Reuses previously translated segments for faster retries & batch runs.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _tmCount == 0
                          ? null
                          : () async {
                              await _db.clearTranslationMemory();
                              AppHaptics.selection();
                              await _reload();
                            },
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _rules.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No custom glossary terms yet.\nAdd character names, technical terms, or preferred Tamil/target phrases so translation keeps them consistent.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _rules.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final rule = _rules[i];
                            return ListTile(
                              title: Text('${rule.sourceTerm} → ${rule.targetTerm}'),
                              subtitle: Text(
                                '${rule.sourceLang.toUpperCase()} → ${rule.targetLang.toUpperCase()}'
                                '${rule.caseSensitive ? ' · Case-sensitive' : ''}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 19),
                                    onPressed: () => _addOrEditRule(rule),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 19,
                                      color: Colors.redAccent,
                                    ),
                                    onPressed: () async {
                                      await _db.deleteGlossaryTerm(rule.id);
                                      AppHaptics.light();
                                      await _reload();
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        );
      },
    );
  }
}
