import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand_art.dart';
import 'overview.dart';
import 'ui.dart';
import 'worklist.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IcareConsole());
}

typedef ConsoleLocation = ({int page, String? id});

class _ConsoleParser extends RouteInformationParser<ConsoleLocation> {
  const _ConsoleParser();
  @override
  Future<ConsoleLocation> parseRouteInformation(RouteInformation info) {
    final parts = info.uri.pathSegments.where((p) => p.isNotEmpty).toList();
    final page = parts.isEmpty ? -1 : paths.indexOf(parts.first);
    return SynchronousFuture((
      page: page < 0 ? 0 : page,
      id: page > 0 && parts.length == 2 ? parts[1] : null,
    ));
  }

  @override
  RouteInformation restoreRouteInformation(ConsoleLocation location) =>
      RouteInformation(
        uri: Uri(pathSegments: ['', paths[location.page], ?location.id]),
      );
}

class _ConsoleRouter extends RouterDelegate<ConsoleLocation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<ConsoleLocation> {
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  @override
  ConsoleLocation currentConfiguration = (page: 0, id: null);

  @override
  Future<void> setNewRoutePath(ConsoleLocation configuration) {
    currentConfiguration = configuration;
    return SynchronousFuture(null);
  }

  void navigate(int page, [String? id]) {
    final next = (page: page, id: id);
    if (next == currentConfiguration) return;
    currentConfiguration = next;
    notifyListeners();
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    pages: [
      MaterialPage<void>(
        key: const ValueKey('console'),
        child: SessionGate(location: currentConfiguration, navigate: navigate),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

class IcareConsole extends StatefulWidget {
  const IcareConsole({super.key});
  @override
  State<IcareConsole> createState() => _IcareConsoleState();
}

class _IcareConsoleState extends State<IcareConsole> {
  final router = _ConsoleRouter();
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routeInformationParser: const _ConsoleParser(),
    routerDelegate: router,
    title: '아이케어 · 관리자 콘솔',
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'NotoSansKR',
      scaffoldBackgroundColor: paper,
      colorScheme: ColorScheme.fromSeed(seedColor: pine).copyWith(
        primary: pine,
        onPrimary: white,
        surface: white,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: line,
      ),
      dividerColor: line,
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: font(13, c: white),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 13,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

class SessionGate extends StatefulWidget {
  final ConsoleLocation location;
  final void Function(int, [String?]) navigate;
  const SessionGate({
    super.key,
    required this.location,
    required this.navigate,
  });
  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  late final SemanticsHandle accessibility;
  final api = ConsoleApi();
  bool booting = true, demo = false, totp = false, ready = false;
  String? operator, problem;
  @override
  void initState() {
    super.initState();
    accessibility = SemanticsBinding.instance.ensureSemantics();
    api.onExpired = () {
      if (mounted) {
        setState(() {
          operator = null;
          problem = '세션이 만료되었습니다. 다시 로그인해 주세요.';
        });
      }
    };
    start();
  }

  @override
  void dispose() {
    accessibility.dispose();
    api.onExpired = null;
    api.client.close();
    super.dispose();
  }

  Future<void> start() async {
    setState(() {
      booting = true;
      problem = null;
    });
    try {
      final s = await api.openWorkspace();
      demo = s['demo'] == true;
      totp = s['totp'] == true;
      if (mounted) {
        setState(() {
          operator = s['operator'];
          ready = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    } finally {
      if (mounted) setState(() => booting = false);
    }
  }

  Future<void> signout() async {
    try {
      await api.call('logout', method: 'POST', body: {});
      if (mounted) {
        widget.navigate(0);
        setState(() {
          operator = null;
          problem = null;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (booting) return Scaffold(body: Center(child: waiting()));
    if (!ready || (demo && operator == null)) {
      return Scaffold(
        body: Center(
          child: MessageBox(problem ?? '콘솔을 여는 중입니다.', retry: start),
        ),
      );
    }
    if (operator == null) {
      return Login(
        api: api,
        totp: totp,
        message: problem,
        onSigned: (s) => setState(() {
          operator = s;
          problem = null;
        }),
      );
    }
    return Workspace(
      location: widget.location,
      navigate: widget.navigate,
      api: api,
      demo: demo,
      logout: demo ? null : signout,
    );
  }
}

class Login extends StatefulWidget {
  const Login({
    super.key,
    required this.api,
    required this.totp,
    required this.message,
    required this.onSigned,
  });
  final ConsoleApi api;
  final bool totp;
  final String? message;
  final ValueChanged<String> onSigned;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final user = TextEditingController(),
      password = TextEditingController(),
      otp = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    user.dispose();
    password.dispose();
    otp.dispose();
    super.dispose();
  }

  Future<void> signIn() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final session = await widget.api.call(
        'login',
        method: 'POST',
        body: {
          'username': user.text.trim(),
          'password': password.text,
          'otp': otp.text.trim(),
        },
      );
      if (mounted) widget.onSigned(session['operator'] as String);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Panel(
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: IcareMark(size: 38),
                    ),
                    const SizedBox(height: 22),
                    Text('운영자 로그인', style: font(26, w: FontWeight.w800)),
                    const SizedBox(height: 18),
                    TextField(
                      controller: user,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(labelText: '운영자 ID'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      decoration: const InputDecoration(labelText: '비밀번호'),
                      onSubmitted: (_) {
                        if (!widget.totp) signIn();
                      },
                    ),
                    if (widget.totp) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: otp,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '인증 앱 6자리 코드',
                        ),
                        onSubmitted: (_) => signIn(),
                      ),
                    ],
                    if (error ?? widget.message case final message?)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(message, style: font(13, c: clay)),
                      ),
                    const SizedBox(height: 18),
                    Act('로그인', filled: true, onTap: busy ? null : signIn),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

const pages = ['운영 현황', '회원 관리', '신고 처리'];
const paths = ['overview', 'members', 'moderation'];
const icons = [
  Icons.dashboard_outlined,
  Icons.people_alt_outlined,
  Icons.outlined_flag,
];

class Workspace extends StatefulWidget {
  final ConsoleLocation location;
  final void Function(int, [String?]) navigate;
  final ConsoleApi api;
  final bool demo;
  final VoidCallback? logout;
  const Workspace({
    super.key,
    required this.location,
    required this.navigate,
    required this.api,
    required this.demo,
    required this.logout,
  });
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  int version = 0, pendingQueue = 0, refresh = 0;
  late final Timer refreshTimer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        setState(() => refresh++);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() => refresh++);
  }

  @override
  void dispose() {
    refreshTimer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  int get page => widget.location.page;
  String? get selected => widget.location.id;

  void go(int next, [String? id]) {
    widget.navigate(next, id);
  }

  void changed() => setState(() => version++);
  Widget navItem(int index, bool compact) {
    final active = index == page;
    return Material(
      color: Colors.transparent,
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => go(index),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 9 : 16,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: active ? pine : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icons[index], size: 17, color: active ? white : muted),
                const SizedBox(width: 7),
                Text(
                  pages[index],
                  style: font(
                    13,
                    w: active ? FontWeight.w700 : FontWeight.w600,
                    c: active ? white : muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget header(bool compact) {
    final nav = Row(
      mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (var i = 0; i < pages.length; i++)
          if (compact)
            Expanded(child: navItem(i, true))
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: navItem(i, false),
            ),
      ],
    );
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: white,
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1328),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 15 : 36),
            child: Column(
              children: [
                SizedBox(
                  height: compact ? 51 : 69,
                  child: Row(
                    children: [
                      const IcareMark(size: 33),
                      const SizedBox(width: 10),
                      Text('아이케어', style: font(20, w: FontWeight.w800)),
                      Container(
                        height: 16,
                        width: 1,
                        color: line,
                        margin: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      Text(
                        '운영 콘솔',
                        style: font(13, c: muted, w: FontWeight.w600),
                      ),
                      if (!compact) ...[const SizedBox(width: 36), nav],
                      const Spacer(),
                      Tag(
                        widget.demo ? '로컬 시연' : '운영 환경',
                        dot: true,
                        bg: mint,
                        fg: pine,
                      ),
                      if (widget.logout != null)
                        IconButton(
                          tooltip: '로그아웃',
                          onPressed: widget.logout,
                          icon: const Icon(Icons.logout, size: 18),
                        ),
                    ],
                  ),
                ),
                if (compact)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: nav,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            header(box.maxWidth < 750),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1328),
                  child: IndexedStack(
                    index: page,
                    children: [
                      Overview(
                        active: page == 0,
                        refresh: refresh,
                        api: widget.api,
                        demo: widget.demo,
                        version: version,
                        openMembers: () => go(1),
                        openCases: (id) {
                          pendingQueue++;
                          go(2, id);
                        },
                      ),
                      Worklist(
                        api: widget.api,
                        members: true,
                        active: page == 1,
                        refresh: refresh,
                        version: version,
                        selection: page == 1 ? selected : null,
                        select: (id) => go(1, id),
                        changed: changed,
                      ),
                      Worklist(
                        api: widget.api,
                        members: false,
                        active: page == 2,
                        refresh: refresh,
                        pendingQueue: pendingQueue,
                        version: version,
                        selection: page == 2 ? selected : null,
                        select: (id) => go(2, id),
                        changed: changed,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
