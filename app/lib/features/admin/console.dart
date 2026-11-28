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
      fontFamily: 'Pretendard',
      scaffoldBackgroundColor: paper,
      colorScheme: ColorScheme.fromSeed(seedColor: accent).copyWith(
        primary: accent,
        onPrimary: white,
        surface: white,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: line,
        outlineVariant: line,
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
  bool signingOut = false;
  String? operator, problem;
  @override
  void initState() {
    super.initState();
    accessibility = SemanticsBinding.instance.ensureSemantics();
    api.onExpired = () {
      if (mounted && operator != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        ScaffoldMessenger.of(context).clearSnackBars();
        operator = null;
        unawaited(start(expired: true));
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

  Future<void> start({bool expired = false}) async {
    setState(() {
      booting = true;
      ready = false;
      problem = null;
    });
    try {
      final s = await api.openWorkspace();
      if (mounted) {
        setState(() {
          demo = s['demo'] == true;
          totp = s['totp'] == true;
          operator = s['authenticated'] == true ? s['operator'] : null;
          if (expired && operator == null) {
            problem = '세션이 만료되었습니다. 다시 로그인해 주세요.';
          }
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
    if (signingOut) return;
    setState(() => signingOut = true);
    try {
      await api.call('logout', method: 'POST', body: {});
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        ScaffoldMessenger.of(context).clearSnackBars();
        Router.neglect(context, () => widget.navigate(0));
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
    } finally {
      if (mounted) setState(() => signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (booting) return Scaffold(body: Center(child: waiting()));
    if (!ready || (api.quickSession && operator == null)) {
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
      logout: signingOut ? null : signout,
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
    final username = user.text.trim(), code = otp.text.trim();
    if (username.isEmpty || password.text.isEmpty) {
      setState(() => error = '운영자 ID와 비밀번호를 입력해 주세요.');
      return;
    }
    if (widget.totp && !RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => error = '인증 앱의 6자리 코드를 입력해 주세요.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final session = await widget.api.call(
        'login',
        method: 'POST',
        body: {'username': username, 'password': password.text, 'otp': code},
      );
      final operator = session['operator'];
      if (session['authenticated'] != true || operator is! String) {
        throw const ApiFailure(0, '서버에서 로그인 상태를 확인할 수 없습니다.');
      }
      if (mounted) widget.onSigned(operator);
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
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: '운영자 ID'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: widget.totp
                          ? TextInputAction.next
                          : TextInputAction.done,
                      decoration: const InputDecoration(labelText: '비밀번호'),
                      onSubmitted: widget.totp ? null : (_) => signIn(),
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
                        child: Semantics(
                          liveRegion: true,
                          child: Text(message, style: font(13, c: critical)),
                        ),
                      ),
                    const SizedBox(height: 18),
                    Act(
                      busy ? '로그인 중' : '로그인',
                      filled: true,
                      onTap: busy ? null : signIn,
                    ),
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
  Widget header(bool compact) {
    final nav = SlidingSegments(pages, page, (index) => go(index));
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const IcareMark(size: 29),
        const SizedBox(width: 9),
        Text('아이케어', style: font(18, w: FontWeight.w700)),
        const SizedBox(width: 9),
        Flexible(
          child: Text('운영 콘솔', style: font(12, c: muted)),
        ),
      ],
    );
    final environment = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(color: healthy, shape: BoxShape.circle),
          child: SizedBox.square(dimension: 6),
        ),
        const SizedBox(width: 6),
        Text(
          widget.demo ? '로컬 시연' : (widget.api.quickSession ? '로컬 연결' : '운영 환경'),
          style: font(12, c: muted),
        ),
        if (!widget.api.quickSession)
          IconButton(
            tooltip: '로그아웃',
            onPressed: widget.logout,
            icon: const Icon(Icons.logout, size: 18),
          ),
      ],
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: white,
        border: Border(bottom: BorderSide(color: line, width: .7)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1328),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 36),
            child: Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: compact ? 48 : 66),
                  child: Row(
                    children: [
                      Expanded(child: brand),
                      if (!compact) SizedBox(width: 324, child: nav),
                      if (!compact)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: environment,
                          ),
                        )
                      else
                        environment,
                    ],
                  ),
                ),
                if (compact)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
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
            header(
              box.maxWidth < 790 ||
                  MediaQuery.textScalerOf(context).scale(13) > 18,
            ),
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
