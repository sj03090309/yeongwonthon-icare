import 'package:material_ui/material_ui.dart';

import '../settings/theme_preferences.dart';
import 'design.dart';

class AccountSettingsEntry extends StatelessWidget {
  const AccountSettingsEntry({super.key});

  @override
  Widget build(BuildContext context) {
    if (ThemePreferencesScope.maybeOf(context) == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: IcareInsetGroup(
        children: [
          IcareInsetAction(
            icon: Icons.settings_outlined,
            title: '설정',
            subtitle: '화면 모드 · 글자 크기',
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const AccountSettingsPage()),
            ),
          ),
        ],
      ),
    );
  }
}

class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key});

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  static const _modes = {
    ThemeMode.system: '시스템 설정',
    ThemeMode.light: '라이트 모드',
    ThemeMode.dark: '다크 모드',
  };

  bool _saving = false;

  Future<void> _select(ThemePreferences preferences, ThemeMode? mode) async {
    if (_saving || mode == null || mode == preferences.mode) return;
    setState(() => _saving = true);
    try {
      await preferences.setMode(mode);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('화면 모드를 저장하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ThemePreferencesScope.maybeOf(context);
    final colors = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            if (preferences != null) ...[
              Semantics(
                header: true,
                child: Text(
                  '화면 모드',
                  style: lettering(17, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              RadioGroup<ThemeMode>(
                groupValue: preferences.mode,
                onChanged: (mode) => _select(preferences, mode),
                child: IcareInsetGroup(
                  children: [
                    for (final option in _modes.entries)
                      RadioListTile<ThemeMode>(
                        title: Text(option.value),
                        subtitle: option.key == ThemeMode.system
                            ? const Text('기기의 화면 모드를 따라가요.')
                            : null,
                        value: option.key,
                        enabled: !_saving,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
            Semantics(
              header: true,
              child: Text('접근성', style: lettering(17, weight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            IcareInsetGroup(
              children: [
                ListTile(
                  leading: Icon(Icons.format_size_rounded, color: colors.brand),
                  title: const Text('글자 크기'),
                  subtitle: const Text('기기의 글자 크기 설정에 맞춰 본문이 커져요.'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
