import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../app/theme/liquid_glass_chrome.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/utils/app_haptics.dart';
import '../../../core/utils/external_url_launcher.dart';
import '../../../data/database/app_database.dart';
import '../../../data/remote/ai_server_client.dart';
import '../../../domain/entities/performance_profile.dart';
import '../../../domain/entities/server_config.dart';
import '../../providers.dart';

class CloudServerScreen extends ConsumerStatefulWidget {
  const CloudServerScreen({super.key});

  @override
  ConsumerState<CloudServerScreen> createState() => _CloudServerScreenState();
}

class _CloudServerScreenState extends ConsumerState<CloudServerScreen> {
  final Map<String, ServerConnectionStatus> _testResults = {};
  final Set<String> _testingIds = {};

  Future<void> _testServer(AiServerConfig config) async {
    setState(() => _testingIds.add(config.id));
    final result = await AiServerClient().testConnection(config);
    if (!mounted) return;
    setState(() {
      _testingIds.remove(config.id);
      _testResults[config.id] = result;
    });
  }

  Future<void> _openEditorSheet({AiServerConfig? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? 'My PC Whisper Server');
    final urlCtrl = TextEditingController(text: existing?.baseUrl ?? 'http://192.168.1.100');
    final portCtrl = TextEditingController(text: existing?.port?.toString() ?? '8000');
    final modelCtrl = TextEditingController(text: existing?.transcriptionModelId ?? 'small');
    final transModelCtrl = TextEditingController(text: existing?.translationModelId ?? 'default');
    final timeoutCtrl = TextEditingController(text: (existing?.timeoutSeconds ?? 120).toString());
    final retriesCtrl = TextEditingController(text: (existing?.retryCount ?? 2).toString());
    final headerCtrl = TextEditingController(text: existing?.authHeaderName ?? 'Authorization');
    final existingKey = existing != null ? await AiServerClient().readApiKey(existing.id) : null;
    final apiKeyCtrl = TextEditingController(text: existingKey ?? '');

    var mode = existing?.mode ?? ExecutionMode.userHostedServer;
    var format = existing?.apiFormat ?? ServerApiFormat.aiSubServer;

    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing == null ? 'Add Remote AI Endpoint' : 'Edit Remote AI Endpoint',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    SegmentedButton<ExecutionMode>(
                      segments: const [
                        ButtonSegment(value: ExecutionMode.userHostedServer, label: Text('User Server')),
                        ButtonSegment(value: ExecutionMode.cloudApi, label: Text('Cloud API')),
                      ],
                      selected: {mode == ExecutionMode.local ? ExecutionMode.userHostedServer : mode},
                      onSelectionChanged: (sel) {
                        setSheetState(() {
                          mode = sel.first;
                          if (mode == ExecutionMode.cloudApi) {
                            format = ServerApiFormat.openAiCompatible;
                            if (urlCtrl.text.contains('192.168')) {
                              urlCtrl.text = 'https://api.openai.com';
                              portCtrl.clear();
                              modelCtrl.text = 'whisper-1';
                            }
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Profile Name'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ServerApiFormat>(
                      initialValue: format,
                      decoration: const InputDecoration(labelText: 'Request Format'),
                      items: ServerApiFormat.values
                          .map((f) => DropdownMenuItem(value: f, child: Text(f.displayName, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => format = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: urlCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Base URL',
                              hintText: 'https://... or http://192.168.x.x',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: portCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Port'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: apiKeyCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'API Key / Bearer Token (Keystore Encrypted)',
                        hintText: 'Optional for local LAN server',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: modelCtrl,
                            decoration: const InputDecoration(labelText: 'Transcription Model ID'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: transModelCtrl,
                            decoration: const InputDecoration(labelText: 'Translation Model ID'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: timeoutCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Timeout (sec)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: retriesCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Retries'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: headerCtrl,
                            decoration: const InputDecoration(labelText: 'Auth Header'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () async {
                        final now = DateTime.now();
                        final id = existing?.id ?? const Uuid().v4();
                        final parsedPort = int.tryParse(portCtrl.text.trim());
                        final cfg = AiServerConfig(
                          id: id,
                          name: nameCtrl.text.trim().isEmpty ? 'Remote Server' : nameCtrl.text.trim(),
                          mode: mode,
                          apiFormat: format,
                          baseUrl: urlCtrl.text.trim(),
                          port: parsedPort,
                          transcriptionModelId: modelCtrl.text.trim().isEmpty ? 'small' : modelCtrl.text.trim(),
                          translationModelId: transModelCtrl.text.trim().isEmpty ? 'default' : transModelCtrl.text.trim(),
                          timeoutSeconds: int.tryParse(timeoutCtrl.text.trim()) ?? 120,
                          retryCount: int.tryParse(retriesCtrl.text.trim()) ?? 2,
                          authHeaderName: headerCtrl.text.trim().isEmpty ? 'Authorization' : headerCtrl.text.trim(),
                          isActive: existing?.isActive ?? true,
                          createdAt: existing?.createdAt ?? now,
                          updatedAt: now,
                        );
                        await AppDatabase().saveServerConfig(cfg);
                        await AiServerClient().saveApiKey(id, apiKeyCtrl.text);
                        ref.invalidate(serverConfigsProvider);
                        ref.invalidate(activeServerConfigProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text('Save Server Configuration'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showSetupGuide() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Self-Hosted Server Guide (PC / Termux / Colab)',
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('1. PC / Workstation (LAN)', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 6),
                    Text(
                      'Install Python 3.10+, open the repo server/ folder, and run:\n'
                      'pip install -r requirements.txt\n'
                      'AISUB_API_TOKEN="your-secret" python app.py\n'
                      'Then connect using http://<PC-LAN-IP> and port 8000.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('2. Termux (Local or Secondary Device)', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 6),
                    Text(
                      'pkg install python clang cmake ffmpeg\n'
                      'pip install fastapi uvicorn python-multipart faster-whisper pydantic\n'
                      'AISUB_WHISPER_MODEL=tiny python app.py',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('3. Google Colab GPU (Temporary Tunnel)', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 6),
                    Text(
                      'Colab notebooks do NOT provide a permanent public URL. Start server/app.py in a GPU runtime, expose port 8000 via cloudflared or ngrok, and paste the active session URL here.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  ExternalUrlLauncher.openUrl(
                    context,
                    AppUpdateService.serverSetupGuideUrl,
                  );
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Open Full Server Setup Guide (GitHub)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final configsAsync = ref.watch(serverConfigsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: StudioAppBar(
        title: const Text('AI Execution & Remote Servers'),
        actions: [
          IconButton(
            icon: const Icon(Icons.open_in_new_rounded),
            tooltip: 'Open Server Setup Guide (GitHub)',
            onPressed: () => ExternalUrlLauncher.openUrl(
              context,
              AppUpdateService.serverSetupGuideUrl,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.menu_book_rounded),
            tooltip: 'PC / Termux / Colab Setup Guide',
            onPressed: () {
              AppHaptics.light();
              _showSetupGuide();
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          AppHaptics.light();
          _openEditorSheet();
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Server'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Text(
            'DEFAULT EXECUTION MODE',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...ExecutionMode.values.map((m) {
                    return RadioListTile<ExecutionMode>(
                      contentPadding: EdgeInsets.zero,
                      value: m,
                      groupValue: settings.defaultExecutionMode,
                      title: Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(m.description, style: const TextStyle(fontSize: 12)),
                      onChanged: (val) {
                        if (val != null) {
                          ref.read(settingsProvider.notifier).setExecutionMode(val);
                        }
                      },
                    );
                  }),
                  if (settings.defaultExecutionMode != ExecutionMode.local)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withAlpha(25),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.amber.withAlpha(100)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.privacy_tip_outlined, color: Colors.amber, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Remote mode uploads extracted audio to your selected endpoint only when you start a job.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'CONFIGURED ENDPOINTS',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: _showSetupGuide,
                icon: const Icon(Icons.terminal_rounded, size: 16),
                label: const Text('Quick Guide'),
              ),
              TextButton.icon(
                onPressed: () => ExternalUrlLauncher.openUrl(
                  context,
                  AppUpdateService.serverSetupGuideUrl,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Server Setup Guide (GitHub)'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          configsAsync.when(
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            error: (e, _) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Text('Error: $e'))),
            data: (configs) {
              if (configs.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 36, color: Colors.grey),
                        const SizedBox(height: 8),
                        const Text('No Cloud API or User-Hosted Servers Configured'),
                        const SizedBox(height: 4),
                        Text(
                          'Local AI works 100% offline. Add a server only if you want remote GPU acceleration.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              }

              return Column(
                children: configs.map((cfg) {
                  final testing = _testingIds.contains(cfg.id);
                  final status = _testResults[cfg.id];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  cfg.mode == ExecutionMode.cloudApi ? Icons.cloud_outlined : Icons.dns_outlined,
                                  color: cfg.isActive ? theme.colorScheme.primary : Colors.grey,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(cfg.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                      Text(
                                        cfg.effectiveEndpoint,
                                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                      ),
                                    ],
                                  ),
                                ),
                                if (cfg.isActive)
                                  Chip(
                                    label: const Text('ACTIVE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                    backgroundColor: theme.colorScheme.primaryContainer,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${cfg.mode.displayName} · Model: ${cfg.transcriptionModelId} · Timeout: ${cfg.timeoutSeconds}s',
                              style: theme.textTheme.bodySmall,
                            ),
                            if (status != null) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: (status.ok ? Colors.green : Colors.redAccent).withAlpha(22),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  status.ok
                                      ? '${status.message}${status.deviceAccelerator != null ? ' · ${status.deviceAccelerator}' : ''}'
                                      : status.message,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: status.ok ? Colors.green : Colors.redAccent,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (!cfg.isActive)
                                  FilledButton.tonal(
                                    onPressed: () async {
                                      await AppDatabase().setActiveServerConfig(cfg.id);
                                      ref.invalidate(serverConfigsProvider);
                                      ref.invalidate(activeServerConfigProvider);
                                    },
                                    child: const Text('Set Active'),
                                  ),
                                OutlinedButton.icon(
                                  onPressed: testing ? null : () => _testServer(cfg),
                                  icon: testing
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.network_check_rounded, size: 16),
                                  label: const Text('Test'),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined),
                                  tooltip: 'Edit',
                                  onPressed: () => _openEditorSheet(existing: cfg),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                                  tooltip: 'Delete',
                                  onPressed: () async {
                                    await AppDatabase().deleteServerConfig(cfg.id);
                                    await AiServerClient().saveApiKey(cfg.id, '');
                                    ref.invalidate(serverConfigsProvider);
                                    ref.invalidate(activeServerConfigProvider);
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}
