import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/auth_page.dart';
import 'features/parent_home/design.dart';
import 'features/parent_home/parent_home.dart';
import 'features/parent_home/session_store.dart';
import 'platform/activity_batch.dart';
import 'platform/activity_collector.dart';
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
        collector: ActivityCollector(
          DeviceBridge(),
          UsageBatchBuilder(
            publicApps: const {
              'com.google.android.youtube': PublicApp('YouTube', 'content'),
              'com.google.android.apps.youtube.kids': PublicApp(
                'YouTube Kids',
                'content',
              ),
              'com.mojang.minecraftpe': PublicApp('Minecraft', 'game'),
              'com.roblox.client': PublicApp('Roblox', 'game'),
              'com.duolingo': PublicApp('Duolingo', 'education'),
            },
          ),
        ),
        client: client,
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
  if (app._usesAndroidAuth) {
    await Supabase.initialize(
      url: 'https://huwyumreafiiovbhzjhs.supabase.co',
      publishableKey: 'sb_publishable_3jj8pvjMySYEqW2BiE6Tpg_478Sl7XH',
    );
  }
  runApp(app);
}

class IcareApp extends StatelessWidget {
  const IcareApp({
    super.key,
    this.designPreview = const bool.fromEnvironment('ICARE_DESIGN_PREVIEW'),
    this.parentHomeEntry = const bool.fromEnvironment(
      'ICARE_PARENT_HOME_ENTRY',
    ),
  });
  final bool designPreview;
  final bool parentHomeEntry;

  bool get _usesAndroidAuth =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !designPreview &&
      !parentHomeEntry;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(seedColor: Palette.brand).copyWith(
      primary: Palette.brand,
      onPrimary: Palette.white,
      surface: Palette.paper,
      onSurface: Palette.ink,
      onSurfaceVariant: Palette.muted,
      outline: Palette.line,
    );
    return MaterialApp(
      title: '아이케어',
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        fontFamily: parentFontFamily,
        scaffoldBackgroundColor: Palette.paper,
        splashFactory: InkRipple.splashFactory,
      ),
      builder: (context, child) => ColoredBox(
        color: const Color(0xFFE1E9E3),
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
      home: _usesAndroidAuth
          ? const AuthPage()
          : ParentHome(designPreview: designPreview),
    );
  }
}
