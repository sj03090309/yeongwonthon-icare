import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/android_auth_gate.dart';
import 'features/auth/auth_page.dart';
import 'features/parent_home/design.dart';
import 'features/parent_home/parent_home.dart';
import 'features/parent_home/session_store.dart';
import 'features/settings/theme_preferences.dart';
import 'platform/activity_batch.dart';
import 'platform/activity_collector.dart';
import 'platform/app_policy_bridge.dart';
import 'platform/collection_bridge.dart';
import 'platform/collection_runner.dart';
import 'platform/device_bridge.dart';

@pragma('vm:entry-point')
Future<void> collectionWorker(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  var ok = false;
  final client = http.Client();
  try {
    if (args.length == 3) {
      final base = args[0], child = args[1], scope = args[2];
      ok = await CollectionRunner(
        base: base,
        childId: child,
        session: SecureSessionStore('$base#child'),
        bridge: CollectionBridge(base, child, scope: scope),
        collector: ActivityCollector(DeviceBridge(), UsageBatchBuilder()),
        client: client,
        appPolicy: AppPolicyBridge(),
      ).run();
    }
  } finally {
    client.close();
    await const MethodChannel('icare/collection-worker')
        .invokeMethod<void>('complete', ok);
  }
}

Future<void> main() => runIcareApp(const IcareApp());

Future<void> runIcareApp(IcareApp app) async {
  WidgetsFlutterBinding.ensureInitialized();
  await glass.LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  final themeMode = _isAndroid
      ? await ThemePreferences.loadMode()
      : ThemeMode.light;
  var androidAuth = app.androidAuth;
  if (app._usesAndroidAuth && androidAuth == null) {
    await Supabase.initialize(
      url: 'https://huwyumreafiiovbhzjhs.supabase.co',
      publishableKey: 'sb_publishable_3jj8pvjMySYEqW2BiE6Tpg_478Sl7XH',
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUriPredicate: AndroidAuthGate.isSignupCallback,
      ),
    );
    androidAuth = Supabase.instance.client.auth;
  }
  runApp(
    IcareApp(
      key: app.key,
      designPreview: app.designPreview,
      parentHomeEntry: app.parentHomeEntry,
      androidAuth: androidAuth,
      initialThemeMode: themeMode,
    ),
  );
}

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class IcareApp extends StatefulWidget {
  const IcareApp({
    super.key,
    this.designPreview = const bool.fromEnvironment('ICARE_DESIGN_PREVIEW'),
    this.parentHomeEntry = const bool.fromEnvironment(
      'ICARE_PARENT_HOME_ENTRY',
    ),
    this.androidAuth,
    this.initialThemeMode = ThemeMode.system,
  });
  final bool designPreview;
  final bool parentHomeEntry;
  final GoTrueClient? androidAuth;
  final ThemeMode initialThemeMode;

  bool get _usesAndroidAuth => _isAndroid && !designPreview && !parentHomeEntry;

  @override
  State<IcareApp> createState() => _IcareAppState();
}

class _IcareAppState extends State<IcareApp> {
  late final ThemePreferences _themePreferences = ThemePreferences(
    widget.initialThemeMode,
  );

  static final _lightTheme = _theme(Brightness.light, IcareColors.light);
  static final _darkTheme = _theme(Brightness.dark, IcareColors.dark);

  static ThemeData _theme(Brightness brightness, IcareColors palette) =>
      ThemeData(
        useMaterial3: true,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: Palette.brand,
              brightness: brightness,
            ).copyWith(
              primary: palette.brand,
              onPrimary: palette.onBrand,
              primaryContainer: palette.mint,
              onPrimaryContainer: palette.ink,
              surface: palette.paper,
              surfaceContainer: palette.white,
              onSurface: palette.ink,
              onSurfaceVariant: palette.muted,
              outline: palette.line,
            ),
        fontFamily: parentFontFamily,
        scaffoldBackgroundColor: palette.paper,
        splashFactory: InkRipple.splashFactory,
      );

  @override
  void dispose() {
    _themePreferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAndroid) return _materialApp(ThemeMode.light);
    return ThemePreferencesScope(
      preferences: _themePreferences,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _themePreferences,
        builder: (_, mode, _) => _materialApp(mode),
      ),
    );
  }

  Widget _materialApp(ThemeMode mode) => MaterialApp(
    title: '아이케어',
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: _lightTheme,
    darkTheme: _darkTheme,
    themeMode: mode,
    builder: (context, child) => ColoredBox(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF0E1611)
          : const Color(0xFFE1E9E3),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ScrollConfiguration(
            behavior: const MaterialScrollBehavior().copyWith(
              physics: MediaQuery.disableAnimationsOf(context)
                  ? null
                  : const BouncingScrollPhysics(),
              overscroll: false,
            ),
            child: child!,
          ),
        ),
      ),
    ),
    home: !widget._usesAndroidAuth
        ? ParentHome(designPreview: widget.designPreview)
        : switch (widget.androidAuth) {
            final auth? => AndroidAuthGate(auth: auth),
            null => const AuthPage(),
          },
  );
}
