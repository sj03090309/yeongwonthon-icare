# 아이케어 부모 앱

Android용 Flutter 부모 홈은 **B · 관심사 먼저** 구성으로 확정했다. 앱을 열면 아이의 대표 관심사와 오늘 건넬 질문을 순서대로 읽을 수 있다. 왼쪽 위에는 말풍선 심볼을 둔다. [부모 화면 결정 기록](https://github.com/coding-pelican/yeongwonthon-icare-docs/blob/db140334f3d5ab1fac2b4a48633f10ee06a0748e/docs/02_Product_Requirements.md#부모-android-화면-결정-기록)

## 화면 동작

- **홈**에서 관심사 이름이나 ‘추천 근거 보기’를 누르면 의미, 관찰 기록, 대화 질문, 함께할 활동이 담긴 바텀시트가 열린다.
- **분석**에서 날짜와 앱별 이용시간을 확인한다. 홈과 분석에서 ‘사용관리 · 오늘 2시간’ 요약 행을 제거했다.
- **커뮤니티**에서 글을 누르면 독립된 전체 화면에 제목과 본문이 표시된다. 상단 뒤로가기나 Android 뒤로가기로 읽던 목록에 돌아온다. 로컬 예시 글과 API 게시글에 같은 상세 화면을 사용한다. [API 연결 방법](../admin_server/README.md)
- **홈 · 분석 · 커뮤니티 · 내 정보**는 하단 리퀴드 글래스 탭으로 이동한다. 부모 앱은 Pretendard Variable을 내장해 오프라인에서도 같은 서체와 시스템 글자 배율을 사용한다. [Pretendard v1.3.9](https://github.com/orioncactus/pretendard/releases/tag/v1.3.9) · [글꼴 라이선스](assets/type/Pretendard-OFL.txt)

기본 실행에는 합성 데이터를 사용한다. 예시에서 마인크래프트 이용시간은 어제 60분, 오늘 90분이고, 오늘의 영상 앱 이용시간은 30분이다.

스크롤이 끝에서 살짝 탄성을 내며 멈춘다. 시스템의 동작 줄이기를 켜면 앱의 탭 페이드, 글 본문 이동, 시트 애니메이션과 탄성 스크롤을 끈다.

`ICARE_API_BASE_URL`을 지정하면 부모 홈과 분석은 예시 대신 로그인한 부모의 연결 자녀, 서버 리포트와 최근 7일 이용 기록을 표시한다. 이전 리포트, 분석 중, 기록 부족과 동의 철회 상태를 구분한다. 관심사 근거는 해당 리포트의 관측 기간을 조회하며, 사용 목표는 저장할 수 있지만 기기 사용을 제한하지 않는다. Android에서는 테스트 세션을 보안 저장소에 보관하고 앱 재시작 시 서버에서 다시 확인한다. 웹에서는 세션을 메모리에만 둔다.

합성 연동을 테스트할 때는 `--dart-define=ICARE_DATA_SOURCE=synthetic`을 추가한다. 이 경우 화면에 합성 시연 데이터라고 표시하며 실사용 기록과 섞지 않는다. 미지정 시에는 `live`를 조회한다. 부모가 내 정보에서 연결 코드를 발급하고 자녀 기기에서 테스트 계정으로 접속해 동의 후 코드를 입력한다. 자녀는 연결 화면에서 동의를 철회하거나 다시 설정할 수 있다. Android 자동 수집은 아직 구현되어 있지 않다.

## 초기 디자인 비교 자료

A는 대화 질문, B는 관심사, C는 이용 기록을 먼저 보여주는 세 시안이었다. 초기 시안과 하단 탭 시연은 아래에서 다시 볼 수 있다. [세 화면 비교](../demo/parent-home/comparison.png) · [탭 바 동작](../demo/parent-home/tab-bar.gif) · [오프라인 비교 HTML](../demo/parent-home/comparison.html)

## 화면 설계에 참고한 레퍼런스

| 적용 수준 | 레퍼런스 | 아이케어에 가져올 부분 |
|---|---|---|
| 부모 앱 적용 | [DesignBookmark · Expand card](https://designbookmark.com/motion#db-expand-card), [Animate UI · Sheet](https://animate-ui.com/docs/primitives/radix-ui/sheet), [Flutter 바텀시트](https://api.flutter.dev/flutter/material/showModalBottomSheet.html) | 관심사를 누르면 같은 제목의 바텀시트가 열린다. 시트는 280ms에 올라오고 210ms에 닫힌다. 전체 화면 게시글은 Android 경로 전환에 맞춰 글이 자연스럽게 자리 잡는다. |
| 분석 탭 적용 | [DesignBookmark · Stat card](https://designbookmark.com/motion#db-stat-card) | 수치에 단위와 날짜를 붙인다. 분석 탭의 막대는 마인크래프트의 어제와 오늘 이용시간을 나란히 보여준다. |
| 부모 앱 적용 | [DesignBookmark · Bottom bar](https://designbookmark.com/motion#db-bottom-bar), [DesignBookmark · Tab pill](https://designbookmark.com/motion#db-tab-pill), [Apple · Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/), [Flutter 패키지](https://pub.dev/packages/liquid_glass_widgets) | 홈·분석·커뮤니티·내 정보를 떠 있는 유리 캡슐에 담았다. 스크롤할 때 카드의 색이 뒤로 비친다. 탭을 누르거나 가로로 끌면 선택 캡슐을 따라 본문이 짧게 전환된다. 다시 돌아온 탭은 기존 스크롤 위치에서 이어진다. |
| 가족 연결 후속 후보 | [Mobbin · Connecting & Linking](https://mobbin.com/explore/mobile/flows/connecting-linking), [DesignBookmark · Step progress](https://designbookmark.com/motion#db-step-progress) | 부모가 코드를 발급하고 자녀가 입력하는 흐름, 수집 항목 안내, 권한 설정 결과를 순서대로 보여준다. 코드 만료와 권한 거부는 해당 단계에 안내한다. |
| 상세 탐색 후속 후보 | [Flutter Material Motion · Container transform](https://pub.dev/packages/animations#container-transform), [Animate UI · Accordion](https://animate-ui.com/docs/primitives/radix-ui/accordion) | 전체 화면으로 여는 커뮤니티 글에는 목록 행이 상세로 확장되는 전환이 어울린다. 긴 날짜별 기록은 핵심 근거를 먼저 보여준 뒤 추가로 펼칠 수 있다. |
| 필터 후속 후보 | [DesignBookmark · Segmented control](https://designbookmark.com/motion#db-segmented-control) | 커뮤니티 목록에서 ‘전체 글 / 관심사 글’을 오갈 때 쓴다. 홈의 네 탭과 역할이 겹치지 않는다. |

## 이어서 설계할 화면

| 화면 | 첫 화면에 둘 내용 |
|---|---|
| 부모 홈의 데이터 상태 | 처음에는 “아직 이용 기록이 없어요”, 분석 중이면 진행 문구, 이전 결과가 있으면 “이전 리포트”와 원래 기준 시각을 표시한다. 기록이 짧아 비교할 수 없을 때는 이미 관찰된 시간과 이용일만 표시한다. |
| 부모 분석·내 정보 | 분석에는 관측 기간과 앱별 이용시간을, 내 정보에는 연결 상태·큰 글씨·수집 철회를 둔다. 커뮤니티의 첫 범위는 관심사 관련 글 목록과 상세 조회다. |
| 자녀의 내 상태 | 가족 코드와 권한 설정을 한 번 마친 뒤, 자동 수집 중·중단 여부와 마지막 동기화 시각을 가장 크게 보여준다. 그 아래에 이용시간·관리 목표·수집 중단 안내를 둔다. |

## 실행

Flutter 3.50.1과 Dart 3.14.0에서 확인했다. Android 최소 버전은 Android 10(API 29)이다. 프로젝트가 사용하는 패키지 버전은 [pubspec.lock](pubspec.lock)에 있다. 이 폴더에서 실행한다.

```sh
flutter pub get
flutter run -d chrome
```

Android는 `flutter doctor -v`로 도구 설정을 확인하고 `flutter devices`에 표시된 기기 ID로 `flutter run -d <기기 ID>`를 실행한다. 정적 분석은 `flutter analyze`, 화면 검증은 `flutter test`, APK 빌드는 `flutter build apk --release`로 실행한다.
