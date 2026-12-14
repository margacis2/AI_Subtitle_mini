import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_tokens.dart';
import '../../../domain/entities/user_settings.dart';
import '../../providers.dart';

class AppLanguageOption {
  final String code;
  final String name;
  final String nativeName;
  final String greeting;

  const AppLanguageOption({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.greeting,
  });
}

const List<AppLanguageOption> appLanguageOptions = [
  AppLanguageOption(code: 'en', name: 'English', nativeName: 'English', greeting: 'Welcome to AI Sub Mini'),
  AppLanguageOption(code: 'ta', name: 'Tamil', nativeName: 'தமிழ்', greeting: 'AI Sub Mini-க்கு வரவேற்கிறோம்'),
  AppLanguageOption(code: 'hi', name: 'Hindi', nativeName: 'हिन्दी', greeting: 'AI Sub Mini में आपका स्वागत है'),
  AppLanguageOption(code: 'es', name: 'Spanish', nativeName: 'Español', greeting: 'Bienvenido a AI Sub Mini'),
  AppLanguageOption(code: 'fr', name: 'French', nativeName: 'Français', greeting: 'Bienvenue dans AI Sub Mini'),
  AppLanguageOption(code: 'de', name: 'German', nativeName: 'Deutsch', greeting: 'Willkommen bei AI Sub Mini'),
  AppLanguageOption(code: 'ja', name: 'Japanese', nativeName: '日本語', greeting: 'AI Sub Mini へようこそ'),
  AppLanguageOption(code: 'ko', name: 'Korean', nativeName: '한국어', greeting: 'AI Sub Mini에 오신 것을 환영합니다'),
  AppLanguageOption(code: 'zh', name: 'Chinese', nativeName: '中文', greeting: '欢迎使用 AI Sub Mini'),
  AppLanguageOption(code: 'ar', name: 'Arabic', nativeName: 'العربية', greeting: 'مرحباً بك في AI Sub Mini'),
];

class AppLanguageScreen extends ConsumerWidget {
  final bool isOnboarding;

  const AppLanguageScreen({super.key, this.isOnboarding = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selected = appLanguageOptions.firstWhere(
      (o) => o.code == settings.appLocaleCode,
      orElse: () => appLanguageOptions.first,
    );

    return Scaffold(
      appBar: isOnboarding ? null : AppBar(title: const Text('App Language & Style')),
      body: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [const Color(0xFF0A1020), const Color(0xFF0E172A), const Color(0xFF090D16)]
                  : [const Color(0xFFEEF2FF), const Color(0xFFF8FAFC), const Color(0xFFE0F2FE)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isOnboarding) ...[
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [AppTokens.brandPrimary, AppTokens.brandAccent],
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.translate_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Text(
                      isOnboarding ? 'Choose Your App Language' : 'Preferred App Language',
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    AnimatedSwitcher(
                      duration: AppTokens.animNormal,
                      child: Text(
                        selected.greeting,
                        key: ValueKey(selected.code),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppTokens.brandAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SegmentedButton<AppThemeStyle>(
                      segments: const [
                        ButtonSegment(
                          value: AppThemeStyle.liquidGlass,
                          icon: Icon(Icons.auto_awesome_rounded, size: 16),
                          label: Text('Liquid Glass'),
                        ),
                        ButtonSegment(
                          value: AppThemeStyle.studio,
                          icon: Icon(Icons.layers_outlined, size: 16),
                          label: Text('Material Studio'),
                        ),
                      ],
                      selected: {settings.themeStyle},
                      onSelectionChanged: (s) => notifier.setThemeStyle(s.first),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: appLanguageOptions.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final opt = appLanguageOptions[index];
                    final isSelected = opt.code == settings.appLocaleCode;
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Material(
                          color: isSelected
                              ? AppTokens.brandPrimary.withValues(alpha: isDark ? 0.24 : 0.14)
                              : (isDark
                                  ? Colors.white.withValues(alpha: 0.06)
                                  : Colors.white.withValues(alpha: 0.72)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isSelected
                                  ? AppTokens.brandAccent.withValues(alpha: 0.75)
                                  : Colors.white.withValues(alpha: isDark ? 0.14 : 0.6),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: ListTile(
                            title: Text(
                              opt.nativeName,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text('${opt.name} (${opt.code.toUpperCase()})'),
                            trailing: isSelected
                                ? const Icon(Icons.check_circle_rounded, color: AppTokens.brandAccent)
                                : const Icon(Icons.circle_outlined, size: 20),
                            onTap: () => notifier.setAppLocale(opt.code),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () {
                      notifier.setAppLocale(settings.appLocaleCode);
                      if (isOnboarding) {
                        context.go('/home');
                      } else {
                        context.pop();
                      }
                    },
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(isOnboarding ? 'Continue to AI Sub Mini' : 'Save Language'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
