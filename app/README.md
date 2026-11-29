# 아이케어 부모 앱

Android와 iOS 부모 앱은 `app/lib`의 Flutter 화면과 테마를 공유한다. 홈은 **B · 관심사 먼저** 구성이다. ‘대화 한 장’은 대표 관심사와 오늘 건넬 질문을 순서대로 보여준다. [부모 화면 결정 기록](https://github.com/coding-pelican/yeongwonthon-icare-docs/blob/ff67abf73542de684e8c1fdd6a442a43222200eb/docs/02_Product_Requirements.md#부모-android-화면-결정-기록)

## 화면 동작

- **Android 보호자 회원가입**은 이메일과 비밀번호를 입력해 Supabase 인증 메일을 요청한다. 메일의 링크를 열면 Android 앱에서 로그인된다. 다른 기기에서 이메일을 인증했다면 앱에서 이메일과 비밀번호로 로그인할 수 있다.
- **홈**은 로그인한 보호자의 가족을 조회한다. 선택한 자녀의 최신 리포트에서 관심사와 관측 기간을 읽고, 관심사를 펼치면 설명이 나온다. 서버가 보낸 대화 질문은 관심사 목록 아래 밝은 ‘오늘 건넬 질문’ 카드 한 곳에 표시한다.
- **분석**은 오늘을 포함한 최근 7일의 합계와 일별 흐름을 요약 카드에 보여준다. 날짜별 이용 기록에서는 최근 7일을 먼저 표시하고 ‘달력 보기’에서 월 달력을 연다. 하루나 기간을 선택하면 앱별 이용시간과 합계를 볼 수 있다. ‘사용 목표’에서 시간·분 휠을 돌려 하루 목표를 확인하고 저장한다. [DesignBookmark Date range](https://designbookmark.com/motion#db-date-range) · [Kokonut UI Wheel Picker](https://kokonutui.com/docs/inputs/wheel-picker)
- **확장 분석**은 BLUE 이상에 주간, GOLD에 월간 및 다자녀 분석을 제공한다. 홈 관심사에서 상세 근거를 열고 날짜별 관측, 분야별 이용량, 월간 구간, 상대 점수와 근거에 연결된 대화·활동 제안을 확인한다. 비교 가능한 완전 관측이 부족하면 기간별 변화를 표시하지 않는다.
- **커뮤니티**는 서버에 공개된 글과 댓글을 표시한다. 검색은 불러온 글의 제목, 작성자, 주제를 대상으로 한다. 글과 댓글은 각각의 더보기 메뉴에서 신고할 수 있으며, 일시적인 갱신 실패에는 같은 계정의 최근 내용을 다시 보여준다. [API 연결 방법](../admin_server/README.md)
- **내 정보 → 플랜 비교**에서 BASIC, BLUE, GOLD의 월 표시 가격과 혜택을 바꿔 본다. 가상 구독이 활성화된 환경에서는 확인 화면에서 실제 청구 금액 0원을 확인하고 변경할 수 있다. 계정의 구독 상태는 서버에서 읽는다. [구독 명세](../docs/docs/06_Business_Model_and_Billing.md) · [DesignBookmark Plan switch](https://designbookmark.com/motion#db-plan-switch)
- **홈 · 분석 · 커뮤니티 · 내 정보**는 하단 리퀴드 글래스 탭으로 이동한다. 부모 앱은 Pretendard Variable을 내장해 오프라인에서도 같은 서체와 시스템 글자 배율을 사용한다. [Pretendard v1.3.9](https://github.com/orioncactus/pretendard/releases/tag/v1.3.9) · [글꼴 라이선스](assets/type/Pretendard-OFL.txt)

로그인 전, 자녀 미연결, 동의 필요, 수신 기록 없음, 분석 대기, 조회 실패를 화면에서 구분한다. 서버가 이전 리포트를 반환하면 원래 갱신 시각을 함께 표시한다. 디자인 시안은 `--dart-define=ICARE_DESIGN_PREVIEW=true`로 별도 실행한다. 예시 분석의 ‘이틀간의 이용 기록’에서도 같은 캘린더가 열린다. 날짜를 옮기거나 기간을 고르는 동작은 시스템의 동작 줄이기 설정을 따른다.

## 초기 디자인 비교 자료

A는 대화 질문, B는 관심사, C는 이용 기록을 먼저 보여주는 세 시안이었다. 초기 시안과 하단 탭 시연은 아래에서 다시 볼 수 있다. [세 화면 비교](../demo/parent-home/comparison.png) · [탭 바 동작](../demo/parent-home/tab-bar.gif) · [오프라인 비교 HTML](../demo/parent-home/comparison.html)

## 디자인 시안에 사용한 레퍼런스

| 적용 수준 | 레퍼런스 | 아이케어에 가져올 부분 |
|---|---|---|
| 부모 앱 적용 | [DesignBookmark · Expand card](https://designbookmark.com/motion#db-expand-card), [Flutter Expansible](https://api.flutter.dev/flutter/widgets/Expansible-class.html) | 홈에서는 선택한 관심사 설명이 제자리에서 열린다. 동작 줄이기에서는 내용이 즉시 나타난다. |
| 분석 탭 적용 | [iPhone 자녀 스크린 타임](https://support.apple.com/en-qa/guide/child-safety/iqq3w0eqiq1j/27/web/1.0) | 기간과 합계를 먼저 읽고 일별 사용량을 비교한다. 예시에서는 마인크래프트 이용시간을 이틀간 나란히 보여준다. |
| 부모 앱 적용 | [DesignBookmark · Bottom bar](https://designbookmark.com/motion#db-bottom-bar), [DesignBookmark · Tab pill](https://designbookmark.com/motion#db-tab-pill), [Apple · Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/), [Flutter 패키지](https://pub.dev/packages/liquid_glass_widgets) | 홈·분석·커뮤니티·내 정보를 떠 있는 유리 캡슐에 담았다. 스크롤할 때 카드의 색이 뒤로 비친다. 탭을 누르거나 가로로 끌면 선택 캡슐을 따라 본문이 짧게 전환된다. 다시 돌아온 탭은 기존 스크롤 위치에서 이어진다. |
| 가족 연결 후속 후보 | [Mobbin · Connecting & Linking](https://mobbin.com/explore/mobile/flows/connecting-linking), [DesignBookmark · Step progress](https://designbookmark.com/motion#db-step-progress) | 부모가 코드를 발급하고 자녀가 입력하는 흐름, 수집 항목 안내, 권한 설정 결과를 순서대로 보여준다. 코드 만료와 권한 거부는 해당 단계에 안내한다. |
| 상세 탐색 후속 후보 | [Flutter Material Motion · Container transform](https://pub.dev/packages/animations#container-transform), [Animate UI · Accordion](https://animate-ui.com/docs/primitives/radix-ui/accordion) | 전체 화면으로 여는 커뮤니티 글에는 목록 행이 상세로 확장되는 전환이 어울린다. 긴 날짜별 기록은 핵심 근거를 먼저 보여준 뒤 추가로 펼칠 수 있다. |
| 필터 후속 후보 | [DesignBookmark · Segmented control](https://designbookmark.com/motion#db-segmented-control) | 커뮤니티 목록에서 ‘전체 글 / 관심사 글’을 오갈 때 쓴다. 홈의 네 탭과 역할이 겹치지 않는다. |

## 디자인에서 검토한 화면

| 화면 | 첫 화면에 둘 내용 |
|---|---|
| 부모 홈의 데이터 상태 | 처음에는 “아직 이용 기록이 없어요”, 분석 중이면 진행 문구, 이전 결과가 있으면 “이전 리포트”와 원래 기준 시각을 표시한다. 기록이 짧아 비교할 수 없을 때는 이미 관찰된 시간과 이용일만 표시한다. |
| 부모 분석·내 정보 | 분석에는 관측 기간과 앱별 이용시간을, 내 정보에는 연결 상태·큰 글씨·수집 철회를 둔다. 커뮤니티의 첫 범위는 관심사 관련 글 목록과 상세 조회다. |
| 자녀의 내 상태 | 가족 코드와 권한 설정을 한 번 마친 뒤, 자동 수집 중·중단 여부와 마지막 동기화 시각을 가장 크게 보여준다. 그 아래에 이용시간·관리 목표·수집 중단 안내를 둔다. |

## 실행

Flutter 3.50.1과 Dart 3.14를 사용한다. Android 10(API 29) 이상과 iOS 15 이상을 대상으로 한다. 모바일 앱과 맥의 브라우저는 같은 Dart 게이트웨이를 거쳐 Go API에 접근한다. [서버 실행과 접속 코드 설정](../admin_server/README.md#부모-앱과-로컬-api)

| 화면 | 보호자 세션으로 읽는 경로 | 표시하는 데이터 |
|---|---|---|
| 홈 | `GET /v1/me` → `GET /v1/children/{id}/reports/latest?source=live` | 연결된 자녀, 관심사·설명, 질문, 관측 기간과 리포트 상태 |
| 분석 | `GET /v1/me` → `GET /v1/children/{id}/usage?from=YYYY-MM-DD&to=YYYY-MM-DD&source=live` | `localDate`, 앱 키 또는 분류, `durationMs` |
| 확장 분석 | `GET /v1/children/{id}/reports/extended`, `GET /v1/reports/multi-child` | 주간·월간 관측, 조건을 만족한 기간별 비교, 자녀별 분석 |
| 커뮤니티 | `GET /v1/posts?source=live` → `GET /v1/posts/{id}?source=live` | 게시글 목록, 원문과 공개 댓글 |
| I-CARE PASS | `GET /v1/billing/plans`, `GET /v1/me/subscription` | 서버 상품 카탈로그와 보호자 계정의 현재 구독 |

맥에서는 [로컬 부모 앱](http://127.0.0.1:8811/app/)을 연다. Android 디버그 앱의 기본 주소는 `http://127.0.0.1:8811`이다. 아래 명령을 `app` 폴더에서 실행한다.

```sh
adb -s <기기-ID> reverse tcp:8811 tcp:8811
flutter run -d <기기-ID>
```

**iOS Simulator**는 Xcode와 iOS Simulator 런타임이 필요하다. 맥에서 로컬 서버를 실행하면 iOS 디버그 앱이 기본 주소 `http://127.0.0.1:8811`로 접속한다.

```sh
flutter devices
flutter run -d <iOS-Simulator-ID>
flutter build ios --simulator --debug
```

실제 iPhone에서 실행할 때는 Xcode의 `Runner` 대상에 Apple 서명 팀을 설정하고 기기에서 접근할 수 있는 HTTPS API 주소를 지정한다. 다른 서버는 `--dart-define=ICARE_API_BASE_URL=https://...`로 지정한다. Android 릴리스와 iOS 프로파일·릴리스에는 HTTPS 주소를 명시한다. 웹 기본 주소는 앱을 제공한 출처다. 별도 포트에서 `flutter run -d chrome`을 실행하면 그 포트가 앱의 출처이므로, 로컬 API 확인에는 위의 동일 출처 부모 앱을 사용한다.

Android와 iOS의 프로파일·릴리스 빌드는 `ICARE_API_BASE_URL`이 없거나 올바른 HTTPS 주소가 아니면 실패한다. 실제 배포 서버 주소로 빌드하고 설치해야 하며, 서버의 환경 변수 변경으로 이미 빌드된 앱의 주소가 바뀌지는 않는다.

Android 또는 iOS 부모 앱의 ‘내 정보’에서 보호자 세션을 열고 ‘자녀 연결 코드 발급’을 누른다. 자녀의 Android 기기에서 ‘자녀 기기 연결’을 열어 자녀 테스트 계정으로 접속하고 코드를 입력한 뒤 사용량 공유에 동의한다. 부모 앱은 자녀의 Android 기기가 서버에 보낸 이용 기록과 리포트를 조회한다. Android 부모·자녀 세션과 iOS 부모 세션은 각각 기기의 보안 저장소에 보관하고 시작 시 서버에서 확인한다. 웹 세션은 실행 중에만 유지한다. [가족·동의·사용량 계약](../server/README.md)

자녀 Android 화면에서 ‘설정 열기’를 눌러 사용정보 접근을 허용한 뒤 ‘지금 기록 보내기’를 누른다. 최근 7일 안에서 OS가 제공한 이용 통계를 부분 관측(`partial`)으로 전송한다. 서버에서 확인한 시각을 사용해 기기와 서버의 시계 차이를 보정한 뒤 조회한다. 수동과 자동 수집은 사용 이력이 있는 앱의 Android 이름과 분류를 같은 방식으로 읽는다. 앱 이름과 분류는 가족에게 공유되며, 패키지명은 원문 대신 해시 식별자로 전송한다. 해시는 익명화를 보장하지 않는다. OS가 이름을 제공하지 않으면 식별자 없이 분류별로 합산하고, 분류를 제공하지 않으면 ‘기타’로 표시한다. 앱 가시성·설치 상태·OS 정보에 따라 결과가 제한될 수 있다. 가족 연결과 수집 동의를 확인하면 Android가 즉시 수집을 예약하고 이후 최소 15분 간격으로 다시 시도한다. 실제 실행 시각은 Android의 배터리 정책에 따라 늦어질 수 있다. 수동 전송 버튼도 같은 대기열을 사용한다.

수집 동의를 철회하면 자녀 기기는 전송을 중단하고 대기 중인 사용량을 지운다. 오프라인 철회 요청은 기기에 저장하고 서버에 다시 연결되면 재시도할 수 있다. 부모의 기록 조회는 서버가 철회를 처리하면 차단된다.

서버가 형식 오류나 식별자 충돌로 거부한 항목은 대기열에서 삭제한다. 서버 시각보다 미래인 항목과 원인을 확인할 수 없는 실패는 보존한다.

## 검증

앱 사용 관리는 최근 이용 기록에서 이름이 확인된 앱을 대상으로 부모가 허용·차단 정책을 저장한다. 자녀 기기의 "앱 사용 설정 동기화"로 즉시 가져오거나 백그라운드 동기화를 기다릴 수 있다. 실제 차단은 Device Owner 또는 Profile Owner 권한이 있는 관리 단말에서만 가능하며, 앱마다 적용에 실패할 수 있다. 서버에 저장되었다는 표시가 기기 적용 성공을 뜻하지는 않는다. 시간 제한은 저장만 가능하며 아직 집행하지 않는다. 필수 시스템 앱과 아이케어는 차단 대상에서 제외한다.

전용 테스트 기기는 초기 설정 상태와 계정을 확인한 뒤 Android의 관리 단말로 별도 프로비저닝한다. 예를 들어 개발용 기기에서 `adb shell dpm set-device-owner kr.icare.icare_home/.PolicyAdminReceiver`를 사용할 수 있다. 이미 개인 용도로 사용하는 기기에 이 명령을 실행하지 않는다. 자녀 화면의 동기화 결과와 대상 앱의 실제 실행·해제를 확인해야 한다.

`app` 폴더에서 `flutter analyze`와 `flutter test`를 실행한다. PR CI는 Android APK 빌드와 Android 단위 테스트를 실행한다. iOS 시뮬레이터 CI는 현재 비활성화되어 있다. 아래 통합 테스트는 지원되는 기기에서 수동으로 실행할 수 있으며, 기기 안의 로컬 테스트 서버를 사용해 보호자 로그인·가족 코드 발급·분석·커뮤니티 상세·가상 플랜 변경·세션 복원을 확인한다. 실제 Android 사용량 수집과 서버 전송은 이 테스트의 검증 범위에 포함되지 않는다.

```sh
flutter test -d <기기-ID> integration_test/parent_flow_test.dart \
  --dart-define=ICARE_API_BASE_URL=http://127.0.0.1:18811
```
