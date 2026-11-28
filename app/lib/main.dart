import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as glass;
import 'package:material_ui/material_ui.dart';

import 'features/parent_home/design.dart';
import 'features/parent_home/parent_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await glass.LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  runApp(const IcareApp());
}

class IcareApp extends StatelessWidget {
  const IcareApp({
    super.key,
    this.designPreview = const bool.fromEnvironment('ICARE_DESIGN_PREVIEW'),
  });
  final bool designPreview;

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
      title: '아이케어 · 부모 홈',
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
      home: ParentHome(designPreview: designPreview),
    );
  }
}
