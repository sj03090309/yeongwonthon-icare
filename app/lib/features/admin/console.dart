import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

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
  bool booting = true, demo = false, totp = false;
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
      var s = await api.call('session');
      demo = s['demo'] == true;
      totp = s['totp'] == true;
      if (Uri.base.queryParameters['demo'] == '1' && demo) {
        web.window.history.replaceState(
          web.window.history.state,
          '',
          Uri.base
              .replace(queryParameters: {}, fragment: Uri.base.fragment)
              .toString()
              .replaceFirst('?#', '#')
              .replaceFirst(RegExp(r'\?$'), ''),
        );
        if (s['authenticated'] != true) {
          s = await api.call('demo-session', method: 'POST', body: {});
        }
      }
      if (mounted) setState(() => operator = s['operator']);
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
    if (operator == null) {
      return Login(
        api: api,
        demo: demo,
        totp: totp,
        message: problem,
        recheck: start,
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
      operator: operator!,
      logout: signout,
    );
  }
}

class Login extends StatefulWidget {
  final ConsoleApi api;
  final bool demo, totp;
  final String? message;
  final VoidCallback recheck;
  final ValueChanged<String> onSigned;
  const Login({
    super.key,
    required this.api,
    required this.demo,
    required this.totp,
    required this.message,
    required this.recheck,
    required this.onSigned,
  });
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final user = TextEditingController(),
      password = TextEditingController(),
      otp = TextEditingController();
  bool busy = false, visible = false;
  String? error;
  @override
  void dispose() {
    user.dispose();
    password.dispose();
    otp.dispose();
    super.dispose();
  }

  Future<void> signin(bool demo) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final s = await widget.api.call(
        demo ? 'demo-session' : 'login',
        method: 'POST',
        body: demo
            ? {}
            : {
                'username': user.text.trim(),
                'password': password.text,
                'otp': otp.text.trim(),
              },
      );
      if (mounted) widget.onSigned(s['operator'] as String);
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
            constraints: const BoxConstraints(maxWidth: 870),
            child: LayoutBuilder(
              builder: (c, b) {
                final form = Padding(
                  padding: EdgeInsets.all(b.maxWidth > 700 ? 34 : 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const IcareMark(size: 35),
                          const SizedBox(width: 10),
                          Text('아이케어', style: font(20, w: FontWeight.w800)),
                        ],
                      ),
                      const SizedBox(height: 27),
                      Text('관리자 로그인', style: font(26, w: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text('발급받은 운영자 계정으로 접속하세요.', style: font(13, c: muted)),
                      const SizedBox(height: 22),
                      TextField(
                        controller: user,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: '운영자 ID'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: password,
                        obscureText: !visible,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) {
                          if (!widget.totp) signin(false);
                        },
                        decoration: InputDecoration(
                          labelText: '비밀번호',
                          suffixIcon: IconButton(
                            tooltip: visible ? '비밀번호 숨기기' : '비밀번호 표시',
                            onPressed: () => setState(() => visible = !visible),
                            icon: Icon(
                              visible
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                            ),
                          ),
                        ),
                      ),
                      if (widget.totp) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: otp,
                          keyboardType: TextInputType.number,
                          onSubmitted: (_) => signin(false),
                          decoration: const InputDecoration(
                            labelText: '인증 앱 6자리 코드',
                          ),
                        ),
                      ],
                      if (error != null || widget.message != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          error ?? widget.message!,
                          style: font(13, c: clay),
                        ),
                        if (widget.message != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Act('연결 다시 확인', onTap: widget.recheck),
                          ),
                      ],
                      const SizedBox(height: 20),
                      Act(
                        '로그인',
                        filled: true,
                        icon: Icons.login,
                        onTap: busy ? null : () => signin(false),
                      ),
                      if (widget.demo) ...[
                        const SizedBox(height: 9),
                        Act(
                          '합성 데이터로 둘러보기',
                          icon: Icons.preview_outlined,
                          onTap: busy ? null : () => signin(true),
                        ),
                      ],
                    ],
                  ),
                );
                return Container(
                  decoration: BoxDecoration(
                    color: white,
                    borderRadius: BorderRadius.circular(21),
                    border: Border.all(color: line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: b.maxWidth < 700
                      ? form
                      : IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: Container(
                                  color: pine,
                                  padding: const EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '아이케어 운영 콘솔',
                                        style: font(
                                          26,
                                          c: white,
                                          w: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        '회원 상태와 커뮤니티 신고를 확인하세요.',
                                        style: font(
                                          14,
                                          c: const Color(0xffdeebdf),
                                        ),
                                      ),
                                      const SizedBox(height: 24),
                                      const SizedBox(
                                        height: 160,
                                        child: Center(child: QueueArt()),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(child: form),
                            ],
                          ),
                        ),
                );
              },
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
  final String operator;
  final VoidCallback logout;
  const Workspace({
    super.key,
    required this.location,
    required this.navigate,
    required this.api,
    required this.demo,
    required this.operator,
    required this.logout,
  });
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  final scaffold = GlobalKey<ScaffoldState>();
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
    if (scaffold.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
    }
    widget.navigate(next, id);
  }

  void changed() => setState(() => version++);
  Widget side({bool compact = false}) {
    return Material(
      color: white,
      child: Container(
        width: compact ? 73 : 218,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: line)),
        ),
        padding: EdgeInsets.fromLTRB(
          compact ? 9 : 15,
          27,
          compact ? 9 : 15,
          16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: compact ? 6 : 8),
              child: Row(
                children: [
                  const IcareMark(size: 38),
                  if (!compact) ...[
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '아이케어',
                          style: font(22, w: FontWeight.w800, h: 1.2),
                        ),
                        Text(
                          '관리자 콘솔',
                          style: font(10.5, c: muted, w: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 38),
            for (var i = 0; i < pages.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Tooltip(
                  message: compact ? pages[i] : '',
                  child: Material(
                    color: page == i ? mint : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => go(i),
                      child: Semantics(
                        selected: page == i,
                        button: true,
                        label: compact ? pages[i] : null,
                        child: Container(
                          height: 45,
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 0 : 13,
                          ),
                          child: Row(
                            mainAxisAlignment: compact
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              Icon(
                                icons[i],
                                color: page == i ? pine : muted,
                                size: 20,
                              ),
                              if (!compact) ...[
                                const SizedBox(width: 11),
                                Text(
                                  pages[i],
                                  style: font(
                                    14,
                                    c: page == i ? pine : muted,
                                    w: page == i
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const Spacer(),
            const Divider(color: line),
            const SizedBox(height: 10),
            if (compact)
              Center(
                child: IconButton(
                  tooltip: '로그아웃',
                  onPressed: widget.logout,
                  icon: const Icon(Icons.logout, size: 19, color: muted),
                ),
              )
            else
              Row(
                children: [
                  const CircleAvatar(
                    radius: 17,
                    backgroundColor: mint,
                    child: Icon(Icons.person_outline, color: pine, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.operator,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: font(12.5, w: FontWeight.w700),
                        ),
                        Text('관리자', style: font(10.5, c: muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '로그아웃',
                    onPressed: widget.logout,
                    icon: const Icon(Icons.logout, size: 17, color: muted),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, b) {
      final mobile = b.maxWidth < 760, compact = !mobile && b.maxWidth < 1090;
      return Scaffold(
        key: scaffold,
        drawer: mobile
            ? Drawer(width: 235, child: SafeArea(child: side()))
            : null,
        body: SafeArea(
          child: Row(
            children: [
              if (!mobile) side(compact: compact),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 58,
                      decoration: const BoxDecoration(
                        color: white,
                        border: Border(bottom: BorderSide(color: line)),
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: mobile ? 13 : 30,
                      ),
                      child: Row(
                        children: [
                          if (mobile) ...[
                            IconButton(
                              tooltip: '메뉴 열기',
                              onPressed: () =>
                                  scaffold.currentState?.openDrawer(),
                              icon: const Icon(Icons.menu, size: 21),
                            ),
                            const SizedBox(width: 6),
                          ] else ...[
                            const Icon(
                              Icons.grid_view_rounded,
                              size: 15,
                              color: muted,
                            ),
                            const SizedBox(width: 9),
                          ],
                          Text(
                            mobile ? '아이케어' : '운영 콘솔',
                            style: font(12, c: muted),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 7),
                            child: Icon(
                              Icons.chevron_right,
                              size: 14,
                              color: muted,
                            ),
                          ),
                          Text(
                            pages[page],
                            style: font(12, w: FontWeight.w700),
                          ),
                          const Spacer(),
                          Tag(
                            widget.demo ? '시연 환경' : '운영 환경',
                            dot: true,
                            fg: widget.demo ? gold : green,
                            bg: widget.demo ? butter : mint,
                          ),
                        ],
                      ),
                    ),
                    Expanded(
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
                              if (id == null) pendingQueue++;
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
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
