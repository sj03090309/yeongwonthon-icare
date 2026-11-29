import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../child/child_connection_page.dart';
import '../parent_home/account_settings_page.dart';
import '../parent_home/community_connection.dart';
import '../parent_home/design.dart';
import '../parent_home/parent_home.dart';
import '../parent_home/recovery_notice.dart';
import '../parent_home/request_failure.dart';
import 'auth_page.dart';

enum _AccountRole { admin, user }

_AccountRole? _roleOf(User? user) => switch (user?.appMetadata['role']) {
  'admin' => _AccountRole.admin,
  'user' => _AccountRole.user,
  _ => null,
};

class AndroidAuthGate extends StatefulWidget {
  const AndroidAuthGate({super.key, required this.auth});

  static final _signupRedirect = Uri(
    scheme: 'kr.icare.icare-home',
    host: 'auth-confirmed',
  );

  static bool isSignupCallback(Uri uri) =>
      uri.scheme == _signupRedirect.scheme &&
      uri.authority == _signupRedirect.authority &&
      uri.path == _signupRedirect.path &&
      uri.queryParameters['code']?.isNotEmpty == true;

  final GoTrueClient auth;

  @override
  State<AndroidAuthGate> createState() => _AndroidAuthGateState();
}

class _AndroidAuthGateState extends State<AndroidAuthGate> {
  late final StreamSubscription<AuthState> _events;
  User? _user;
  var _restoring = false;
  var _signingOut = false;
  var _revision = 0;

  @override
  void initState() {
    super.initState();
    _events = widget.auth.onAuthStateChange.listen(
      _onAuthState,
      onError: (_) {},
    );
    if (widget.auth.currentSession != null) {
      _restoring = true;
      unawaited(_restoreUser());
    }
  }

  Future<void> _restoreUser() async {
    final revision = ++_revision;
    try {
      final response = await widget.auth.getUser();
      if (!mounted || revision != _revision) return;
      _showUser(response.user);
    } on Exception {
      if (mounted && revision == _revision) _showUser(null);
    }
  }

  void _onAuthState(AuthState state) {
    if (!mounted) return;
    switch (state.event) {
      case AuthChangeEvent.signedOut:
        _showUser(null);
      case AuthChangeEvent.signedIn:
      case AuthChangeEvent.tokenRefreshed:
      case AuthChangeEvent.userUpdated:
        final session = state.session;
        if (!_signingOut &&
            session != null &&
            session.accessToken == widget.auth.currentSession?.accessToken) {
          _showUser(session.user);
        }
      default:
        break;
    }
  }

  void _showUser(User? user) {
    final role = _roleOf(user);
    if (_user != null && (_user?.id != user?.id || _roleOf(_user) != role)) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    _revision++;
    setState(() {
      _user = role == null ? null : user;
      _restoring = false;
    });
  }

  Future<String?> _login(String email, String password) async {
    try {
      final response = await widget.auth.signInWithPassword(
        email: email,
        password: password,
      );
      return await _finishSignIn(response);
    } on AuthException catch (error) {
      return switch (error.code) {
        'invalid_credentials' => '이메일 또는 비밀번호를 확인해 주세요.',
        'email_not_confirmed' => '이메일 인증을 완료한 뒤 로그인해 주세요.',
        'over_request_rate_limit' => '잠시 후에 다시 시도해 주세요.',
        _ => '로그인할 수 없어요. 잠시 후에 다시 시도해 주세요.',
      };
    } on Exception {
      return '서버에 연결하지 못했어요. 연결 상태를 확인해 주세요.';
    }
  }

  Future<String?> _finishSignIn(AuthResponse response) async {
    if (!mounted) return null;
    final session = response.session;
    if (session == null ||
        session.accessToken != widget.auth.currentSession?.accessToken) {
      return '로그인 세션을 시작하지 못했어요. 다시 시도해 주세요.';
    }
    final user = session.user;
    if (_roleOf(user) == null) {
      await _clearSession();
      return '이 계정의 앱 권한이 설정되어 있지 않아요.';
    }
    _showUser(user);
    return null;
  }

  Future<String?> _signup(String email, String password) async {
    try {
      final response = await widget.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: AndroidAuthGate._signupRedirect.toString(),
      );
      if (response.session != null) return await _finishSignIn(response);
      return null;
    } on AuthException catch (error) {
      return _signupError(error);
    } on Exception {
      return '서버에 연결하지 못했어요. 연결 상태를 확인해 주세요.';
    }
  }

  Future<String?> _resendSignup(String email) async {
    try {
      await widget.auth.resend(
        email: email,
        type: OtpType.signup,
        emailRedirectTo: AndroidAuthGate._signupRedirect.toString(),
      );
      return null;
    } on AuthException catch (error) {
      return _signupError(error);
    } on Exception {
      return '서버에 연결하지 못했어요. 연결 상태를 확인해 주세요.';
    }
  }

  String _signupError(AuthException error) => switch (error.code) {
    'email_address_not_authorized' => '현재 프로젝트 팀에 등록된 이메일로 가입할 수 있어요.',
    'email_address_invalid' => '사용할 수 있는 이메일 주소를 입력해 주세요.',
    'weak_password' => '다른 비밀번호를 입력해 주세요.',
    'signup_disabled' || 'email_provider_disabled' => '현재 이메일 회원가입이 닫혀 있어요.',
    'over_email_send_rate_limit' ||
    'over_request_rate_limit' => '잠시 후 인증 메일을 다시 요청해 주세요.',
    _ => '인증 메일을 요청하지 못했어요. 이메일을 확인한 뒤 다시 시도해 주세요.',
  };

  Future<void> _clearSession() async {
    try {
      await widget.auth.signOut(scope: SignOutScope.local);
    } on Exception {
      // The SDK clears the local session before requesting remote sign-out.
    }
  }

  Future<void> _logout() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    await _clearSession();
    if (!mounted) return;
    _signingOut = false;
    _showUser(null);
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    super.dispose();
  }

  void _openChild() {
    final apiBase = ParentHome.serviceApiBase;
    if (apiBase.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('서비스 주소를 확인하고 다시 시도해 주세요.')));
      return;
    }
    unawaited(ChildConnectionPage.open(context, apiBase: apiBase));
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final role = _roleOf(user);
    if (_restoring || _signingOut) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(semanticsLabel: '세션 확인 중'),
        ),
      );
    }
    if (user == null || role == null) {
      return AuthPage(
        onLogin: _login,
        onSignup: _signup,
        onResendSignup: _resendSignup,
        onOpenChild: _openChild,
      );
    }

    final isAdmin = role == _AccountRole.admin;
    return Scaffold(
      appBar: AppBar(
        title: Text(isAdmin ? '관리자' : '일반 사용자'),
        actions: [TextButton(onPressed: _logout, child: const Text('로그아웃'))],
      ),
      body: isAdmin
          ? ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  '관리자 전용 화면',
                  style: lettering(24, weight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Text('운영 도구는 기존 관리자 콘솔에서 사용해 주세요.', style: lettering(15)),
                const SizedBox(height: 24),
                Semantics(
                  header: true,
                  child: Text(
                    '내 정보',
                    style: lettering(17, weight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 8),
                if (user.email case final email?)
                  Text(
                    email,
                    style: lettering(15, color: Palette.of(context).muted),
                  ),
                const AccountSettingsEntry(),
              ],
            )
          : _LiveParentHome(
              key: ValueKey(user.id),
              accessToken: widget.auth.currentSession?.accessToken,
            ),
    );
  }
}

class _LiveParentHome extends StatefulWidget {
  const _LiveParentHome({super.key, required this.accessToken});

  final String? accessToken;

  @override
  State<_LiveParentHome> createState() => _LiveParentHomeState();
}

class _LiveParentHomeState extends State<_LiveParentHome> {
  late final _base = ParentHome.serviceApiBase;
  late final _connection = CommunityConnection(_base);
  bool _connecting = false;
  IcareRequestFailure? _failure;

  @override
  void initState() {
    super.initState();
    if (_base.isNotEmpty) unawaited(_connect());
  }

  @override
  void didUpdateWidget(covariant _LiveParentHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_base.isNotEmpty && widget.accessToken != oldWidget.accessToken) {
      unawaited(_connect());
    }
  }

  Future<void> _connect() async {
    if (_connecting) return;
    final token = widget.accessToken;
    if (token == null) return;
    setState(() {
      _connecting = true;
      _failure = null;
    });
    try {
      await _connection.signInSupabase(token);
    } catch (error) {
      if (mounted) _failure = IcareRequestFailure.from(error);
    } finally {
      if (mounted) {
        setState(() => _connecting = false);
        if (widget.accessToken != token) unawaited(_connect());
      }
    }
  }

  @override
  void dispose() {
    _connection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_base.isEmpty) {
      return const Center(child: Text('앱의 서비스 서버 주소가 설정되지 않았어요.'));
    }
    return ListenableBuilder(
      listenable: _connection,
      builder: (context, _) {
        if (_connection.supportId != null && widget.accessToken != null) {
          return ParentHome(connection: _connection, disposeConnection: false);
        }
        if (_connecting) {
          return const Center(
            child: CircularProgressIndicator(semanticsLabel: '서비스 연결 중'),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            RecoveryNotice.forFailure(
              _failure ?? const IcareRequestFailure('서비스 연결을 다시 확인해 주세요.'),
              title: '아이케어 서비스에 연결하지 못했어요',
              onRetry: _connect,
            ),
          ],
        );
      },
    );
  }
}
