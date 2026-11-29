import 'package:material_ui/material_ui.dart';

import '../parent_home/design.dart';
import 'auth_read_along.dart';
import 'auth_signup_motion.dart';

enum _Screen {
  login,
  email,
  code,
  password,
  confirmation,
  registered,
  loginPreview,
  child,
}

class AuthPage extends StatefulWidget {
  const AuthPage({
    super.key,
    this.onLogin,
    this.onSignup,
    this.onResendSignup,
    this.onOpenChild,
  });

  final Future<String?> Function(String email, String password)? onLogin;
  final Future<String?> Function(String email, String password)? onSignup;
  final Future<String?> Function(String email)? onResendSignup;
  final VoidCallback? onOpenChild;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  static const _exampleEmail = 'icare@example.com';
  static const _examplePassword = 'Icare!2026';
  static const _exampleCode = '482916';
  static const _surface = Color(0xFFFCFDFA);
  static const _fieldSurface = Color(0xFFF0F3EF);
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  IcareColors get _colors => Palette.of(context);
  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  final _scroll = ScrollController();
  final _loginEmail = TextEditingController();
  final _loginPassword = TextEditingController();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _childCode = TextEditingController();
  final _codeFocus = FocusNode();

  var _screen = _Screen.login;
  var _signupEmail = '';
  String? _error;
  var _codeVerified = false;
  var _showLoginPassword = false;
  var _showNewPassword = false;
  var _childCodePreviewed = false;
  var _submittingLogin = false;
  var _submittingSignup = false;
  var _resentSignup = false;

  bool get _liveSignup => widget.onSignup != null;

  void _show(_Screen screen) {
    FocusScope.of(context).unfocus();
    setState(() {
      _screen = screen;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (screen == _Screen.code && !_codeVerified) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _screen == _Screen.code) _codeFocus.requestFocus();
      });
    }
  }

  void _back() {
    if (_submittingSignup) return;
    switch (_screen) {
      case _Screen.code:
        _show(_Screen.email);
      case _Screen.password:
        _show(_liveSignup ? _Screen.email : _Screen.code);
      case _Screen.child:
        _childCode.clear();
        _childCodePreviewed = false;
        _show(_Screen.login);
      case _Screen.email:
      case _Screen.confirmation:
      case _Screen.registered:
      case _Screen.loginPreview:
        _show(_Screen.login);
      case _Screen.login:
        break;
    }
  }

  void _fail(String message) => setState(() => _error = message);

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _submitLogin() async {
    if (_submittingLogin) return;
    final email = _loginEmail.text.trim();
    final password = _loginPassword.text;
    if (!_emailPattern.hasMatch(email)) {
      _fail('이메일 주소를 확인해 주세요.');
      return;
    }
    if (password.isEmpty) {
      _fail('비밀번호를 입력해 주세요.');
      return;
    }
    final login = widget.onLogin;
    if (login == null) {
      _loginPassword.clear();
      _showLoginPassword = false;
      _show(_Screen.loginPreview);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _submittingLogin = true;
      _error = null;
    });
    final error = await login(email, password);
    if (!mounted) return;
    if (error == null) _loginPassword.clear();
    setState(() {
      _submittingLogin = false;
      _error = error;
    });
  }

  void _continueSignup() {
    final address = _email.text.trim();
    if (!_emailPattern.hasMatch(address)) {
      _fail('이메일 주소를 확인해 주세요.');
      return;
    }
    if (_signupEmail != address) {
      _signupEmail = address;
      _code.clear();
      _codeVerified = false;
      _password.clear();
      _showNewPassword = false;
    }
    _show(_liveSignup ? _Screen.password : _Screen.code);
  }

  void _verifyCode() {
    if (_codeVerified) {
      _show(_Screen.password);
      return;
    }
    if (_code.text != _exampleCode) {
      _fail(
        _code.text.length < _exampleCode.length
            ? '인증번호 6자리를 입력해 주세요.'
            : '코드가 달라요. 아래의 예시 코드를 입력해 주세요.',
      );
      _codeFocus.requestFocus();
      return;
    }
    _codeFocus.unfocus();
    setState(() {
      _codeVerified = true;
      _error = null;
    });
  }

  Future<void> _register() async {
    if (_submittingSignup) return;
    if (authPasswordScore(_password.text) < 4) {
      _fail('위의 비밀번호 조건을 모두 채워 주세요.');
      return;
    }
    final signup = widget.onSignup;
    if (signup != null) {
      FocusScope.of(context).unfocus();
      setState(() {
        _submittingSignup = true;
        _error = null;
      });
      final error = await signup(_signupEmail, _password.text);
      if (!mounted) return;
      setState(() {
        _submittingSignup = false;
        _error = error;
      });
      if (error != null) return;
      _password.clear();
      _showNewPassword = false;
      _resentSignup = false;
      _loginEmail.text = _signupEmail;
      _show(_Screen.confirmation);
      return;
    }
    _email.clear();
    _code.clear();
    _password.clear();
    _signupEmail = '';
    _codeVerified = false;
    _showNewPassword = false;
    _show(_Screen.registered);
  }

  Future<void> _resendSignup() async {
    final resend = widget.onResendSignup;
    if (_submittingSignup || resend == null) return;
    setState(() {
      _submittingSignup = true;
      _resentSignup = false;
      _error = null;
    });
    final error = await resend(_signupEmail);
    if (!mounted) return;
    setState(() {
      _submittingSignup = false;
      _error = error;
      _resentSignup = error == null;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _loginEmail.dispose();
    _loginPassword.dispose();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _childCode.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboard,
    bool? passwordVisible,
    VoidCallback? togglePassword,
    VoidCallback? submit,
    ValueChanged<String>? onChanged,
    bool enabled = true,
  }) => TextField(
    enabled: enabled,
    controller: controller,
    keyboardType: keyboard,
    textInputAction: submit == null
        ? TextInputAction.next
        : TextInputAction.done,
    obscureText: passwordVisible == false,
    autocorrect: passwordVisible == null && keyboard == null,
    enableSuggestions: passwordVisible == null,
    style: lettering(16),
    onChanged: onChanged ?? (_) => _clearError(),
    onSubmitted: submit == null ? null : (_) => submit(),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: lettering(15, color: _colors.muted),
      hintStyle: lettering(16, color: _colors.muted),
      filled: true,
      fillColor: _dark ? _colors.white : _fieldSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: _colors.brand, width: 1.25),
      ),
      suffixIcon: togglePassword == null
          ? null
          : IconButton(
              onPressed: togglePassword,
              tooltip: passwordVisible == true ? '비밀번호 숨기기' : '비밀번호 보기',
              color: _colors.muted,
              icon: Icon(
                passwordVisible == true
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 21,
              ),
            ),
    ),
  );

  Widget _primary(String label, VoidCallback? action) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: action,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        backgroundColor: _colors.forest,
        foregroundColor: _colors.onForest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        textStyle: lettering(16, weight: FontWeight.w700),
      ),
      child: Text(label, textAlign: TextAlign.center),
    ),
  );

  Widget _link(String label, VoidCallback? action, {bool example = false}) =>
      TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: example ? _colors.muted : _colors.forest,
          textStyle: lettering(example ? 13 : 15, weight: FontWeight.w600),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );

  Widget _heading(String title, String detail) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: lettering(30, weight: FontWeight.w800, height: 1.2),
        ),
      ),
      const SizedBox(height: 10),
      Text(detail, style: lettering(15, color: _colors.muted)),
      const SizedBox(height: 26),
    ],
  );

  Widget _message(String message) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 3),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: lettering(
          14,
          color: _dark
              ? Theme.of(context).colorScheme.error
              : const Color(0xFF9A3638),
        ),
      ),
    ),
  );

  Widget _login() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AuthReadAlong(
        enabled:
            !_submittingLogin && MediaQuery.viewInsetsOf(context).bottom == 0,
      ),
      const SizedBox(height: 36),
      _field(
        controller: _loginEmail,
        label: '이메일',
        hint: '이메일 주소',
        keyboard: TextInputType.emailAddress,
      ),
      const SizedBox(height: 12),
      _field(
        controller: _loginPassword,
        label: '비밀번호',
        hint: '비밀번호 입력',
        passwordVisible: _showLoginPassword,
        togglePassword: () =>
            setState(() => _showLoginPassword = !_showLoginPassword),
        submit: _submitLogin,
      ),
      if (_error case final message?) _message(message),
      const SizedBox(height: 18),
      _primary(
        _submittingLogin ? '로그인 중…' : '로그인',
        _submittingLogin ? null : _submitLogin,
      ),
      const SizedBox(height: 6),
      Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            _link('회원가입', _submittingLogin ? null : () => _show(_Screen.email)),
            _link(
              '자녀 기기 연결',
              _submittingLogin
                  ? null
                  : widget.onOpenChild ?? () => _show(_Screen.child),
            ),
          ],
        ),
      ),
      if (widget.onLogin == null)
        Center(
          child: _link('예시 계정 입력', () {
            _loginEmail.text = _exampleEmail;
            _loginPassword.text = _examplePassword;
            _clearError();
          }, example: true),
        ),
    ],
  );

  Widget _content() => switch (_screen) {
    _Screen.login => _login(),
    _Screen.email => _panel(
      title: '이메일로 시작해요',
      detail: '부모 계정으로 사용할 이메일을 입력해 주세요.',
      content: _field(
        controller: _email,
        label: '이메일',
        hint: '이메일 주소',
        keyboard: TextInputType.emailAddress,
        submit: _continueSignup,
      ),
      actionLabel: _liveSignup ? '다음' : '인증 코드 받기',
      action: _continueSignup,
      example: _liveSignup
          ? null
          : _link('예시 이메일 입력', () {
              _email.text = _exampleEmail;
              _clearError();
            }, example: true),
    ),
    _Screen.code => _panel(
      title: '이메일을 확인해요',
      detail: '$_signupEmail 주소의 예시 인증번호를 입력해 주세요.',
      content: AuthOtpField(
        controller: _code,
        focusNode: _codeFocus,
        verified: _codeVerified,
        onChanged: (_) => _clearError(),
        onSubmitted: (_) => _verifyCode(),
      ),
      actionLabel: _codeVerified ? '비밀번호 만들기' : '인증 확인',
      action: _verifyCode,
      example: _codeVerified
          ? null
          : _link('예시 코드 $_exampleCode 입력', () {
              _code.text = _exampleCode;
              _clearError();
            }, example: true),
    ),
    _Screen.password => _panel(
      title: '비밀번호를 만들어요',
      detail: '로그인에 사용할 비밀번호를 입력해 주세요.',
      content: Column(
        children: [
          _field(
            controller: _password,
            label: '새 비밀번호',
            hint: '비밀번호 입력',
            passwordVisible: _showNewPassword,
            enabled: !_submittingSignup,
            togglePassword: () =>
                setState(() => _showNewPassword = !_showNewPassword),
            submit: _register,
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _password,
            builder: (_, value, _) =>
                AuthPasswordStrength(password: value.text),
          ),
        ],
      ),
      actionLabel: _liveSignup
          ? (_submittingSignup ? '메일 요청 중…' : '인증 메일 받기')
          : '회원가입 완료',
      action: _submittingSignup ? null : _register,
      example: _liveSignup
          ? null
          : _link('예시 비밀번호 입력', () {
              _password.text = _examplePassword;
              _clearError();
            }, example: true),
    ),
    _Screen.confirmation => _panel(
      title: '이메일을 확인해요',
      detail:
          '$_signupEmail 주소로 받은 메일에서 인증 링크를 열어 주세요. 이미 인증했다면 앱에서 로그인할 수 있어요.',
      content: _resentSignup
          ? Semantics(liveRegion: true, child: const Text('인증 메일 재발송을 요청했어요.'))
          : null,
      actionLabel: '로그인으로 돌아가기',
      action: _submittingSignup ? null : _back,
      example: widget.onResendSignup == null
          ? null
          : _link(
              _submittingSignup ? '메일 요청 중…' : '인증 메일 다시 보내기',
              _submittingSignup ? null : _resendSignup,
            ),
    ),
    _Screen.registered => _panel(
      title: '가입 흐름을 완료했어요',
      detail: '부모 계정 만들기 미리보기를 마쳤어요.',
      actionLabel: '처음으로',
      action: () => _show(_Screen.login),
    ),
    _Screen.loginPreview => _panel(
      title: '로그인 화면을 확인했어요',
      detail: '예시 계정으로 로그인 화면 전환을 확인할 수 있어요.',
      actionLabel: '처음으로',
      action: () => _show(_Screen.login),
    ),
    _Screen.child => _panel(
      title: '자녀 기기 연결',
      detail: '부모 앱에서 받은 가족 코드를 입력해 보세요.',
      content: _field(
        controller: _childCode,
        label: '가족 코드',
        hint: '가족 코드 입력',
        submit: _previewChildCode,
      ),
      actionLabel: '연결 확인',
      action: _previewChildCode,
      example: _childCodePreviewed
          ? Semantics(
              liveRegion: true,
              child: Text(
                '가족 코드 입력 화면의 미리보기예요.',
                style: lettering(14, color: _colors.muted),
              ),
            )
          : null,
    ),
  };

  void _previewChildCode() {
    if (_childCode.text.trim().isEmpty) {
      _fail('가족 코드를 입력해 주세요.');
      return;
    }
    FocusScope.of(context).unfocus();
    _childCode.clear();
    setState(() {
      _childCodePreviewed = true;
      _error = null;
    });
  }

  Widget _panel({
    required String title,
    required String detail,
    Widget? content,
    required String actionLabel,
    required VoidCallback? action,
    Widget? example,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(title, detail),
      ?content,
      if (_error case final message?) _message(message),
      if (content != null) const SizedBox(height: 18),
      _primary(actionLabel, action),
      if (example != null) ...[
        const SizedBox(height: 6),
        Center(child: example),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final signupStep = switch (_screen) {
      _Screen.email => 0,
      _Screen.code => 1,
      _Screen.password => _liveSignup ? 1 : 2,
      _Screen.confirmation => 2,
      _Screen.registered => 3,
      _ => null,
    };
    final showBack = _screen != _Screen.login;

    return PopScope(
      canPop: !showBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: _dark ? _colors.paper : _surface,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 426),
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(26, showBack ? 12 : 54, 26, 24),
                children: [
                  if (showBack)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: BackButton(
                        color: _colors.forest,
                        onPressed: _back,
                      ),
                    ),
                  if (signupStep != null) ...[
                    const SizedBox(height: 14),
                    AuthStepProgress(
                      step: signupStep,
                      labels: _liveSignup
                          ? const ['이메일', '비밀번호', '이메일 인증']
                          : const ['이메일', '인증', '비밀번호', '완료'],
                      complete: _screen == _Screen.registered,
                    ),
                    const SizedBox(height: 32),
                  ] else if (showBack)
                    const SizedBox(height: 24),
                  AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (current, _) =>
                        current ?? const SizedBox.shrink(),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: reduceMotion
                              ? Offset.zero
                              : const Offset(0, .025),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(_screen),
                      child: _content(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
