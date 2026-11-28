# 아이케어 부모 앱

Android용 Flutter 부모 홈은 **B · 관심사 먼저** 구성으로 확정했다. ‘대화 한 장’은 대표 관심사와 오늘 건넬 질문을 순서대로 보여준다. 왼쪽 위에는 말풍선 심볼을 둔다. [부모 화면 결정 기록](https://github.com/coding-pelican/yeongwonthon-icare-docs/blob/ff67abf73542de684e8c1fdd6a442a43222200eb/docs/02_Product_Requirements.md#부모-android-화면-결정-기록)

## 화면 동작

- **홈**은 로그인한 보호자의 가족을 조회한다. 선택한 자녀의 최신 리포트에서 관심사와 관측 기간을 읽고, 관심사를 펼치면 설명이 나온다. 서버가 보낸 대화 질문은 관심사 목록 아래 밝은 ‘오늘 건넬 질문’ 카드 한 곳에 표시한다.
- **분석**은 오늘을 포함한 최근 7일의 이용 기록을 요약 카드에 보여준다. 카드를 누르면 ‘날짜별 이용 기록’이 열리고, 조회 범위에서 하루나 기간을 골라 앱별 이용시간과 합계를 읽을 수 있다. 선택한 자녀의 하루 사용 목표는 별도 버튼에서 확인하고 저장한다. 저장한 목표는 부모 화면에 반영된다. 홈과 분석에서 같은 자녀를 선택하며 탭에 돌아오거나 새로고침하면 가족과 기록을 다시 조회한다. [DesignBookmark Date range](https://designbookmark.com/motion#db-date-range)
- **커뮤니티**는 서버의 공개된 실사용 글과 댓글을 읽고 신고할 수 있다. 글을 누르면 독립된 상세 화면이 열리고 뒤로가기로 목록에 돌아온다. [API 연결 방법](../admin_server/README.md)
- **홈 · 분석 · 커뮤니티 · 내 정보**는 하단 리퀴드 글래스 탭으로 이동한다. 부모 앱은 Pretendard Variable을 내장해 오프라인에서도 같은 서체와 시스템 글자 배율을 사용한다. [Pretendard v1.3.9](https://github.com/orioncactus/pretendard/releases/tag/v1.3.9) · [글꼴 라이선스](assets/type/Pretendard-OFL.txt)

로그인 전, 자녀 미연결, 동의 필요, 수신 기록 없음, 분석 대기, 조회 실패를 화면에서 구분한다. 서버가 이전 리포트를 반환하면 원래 갱신 시각을 함께 표시한다. 디자인 시안은 `--dart-define=ICARE_DESIGN_PREVIEW=true`로 별도 실행한다. 예시 분석의 ‘이틀간의 이용 기록’에서도 같은 캘린더가 열린다. 날짜를 옮기거나 기간을 고르는 동작은 시스템의 동작 줄이기 설정을 따른다.

`ICARE_API_BASE_URL`을 지정하면 부모 홈과 분석은 예시 대신 로그인한 부모의 연결 자녀, 서버 리포트와 최근 7일 이용 기록을 표시한다. 이전 리포트, 분석 중, 기록 부족과 동의 철회 상태를 구분한다. 관심사 근거는 해당 리포트의 관측 기간을 조회하며, 사용 목표는 저장할 수 있지만 기기 사용을 제한하지 않는다. Android에서는 테스트 세션을 보안 저장소에 보관하고 앱 재시작 시 서버에서 다시 확인한다. 웹에서는 세션을 메모리에만 둔다.

합성 연동을 테스트할 때는 `--dart-define=ICARE_DATA_SOURCE=synthetic`을 추가한다. 이 경우 화면에 합성 시연 데이터라고 표시하며 실사용 기록과 섞지 않는다. 미지정 시에는 `live`를 조회한다. 부모가 내 정보에서 연결 코드를 발급하고 자녀 기기에서 테스트 계정으로 접속해 동의 후 코드를 입력한다. 자녀는 연결 화면에서 동의를 철회하거나 다시 설정할 수 있다. Android 자동 수집은 아직 구현되어 있지 않다.

## 초기 디자인 비교 자료

A는 대화 질문, B는 관심사, C는 이용 기록을 먼저 보여주는 세 시안이었다. 초기 시안과 하단 탭 시연은 아래에서 다시 볼 수 있다. [세 화면 비교](../demo/parent-home/comparison.png) · [탭 바 동작](../demo/parent-home/tab-bar.gif) · [오프라인 비교 HTML](../demo/parent-home/comparison.html)

## 디자인 시안에 사용한 레퍼런스

| 적용 수준 | 레퍼런스 | 아이케어에 가져올 부분 |
|---|---|---|
| 부모 앱 적용 | [DesignBookmark · Expand card](https://designbookmark.com/motion#db-expand-card), [Flutter Expansible](https://api.flutter.dev/flutter/widgets/Expansible-class.html) | 홈의 관심사 카드는 선택한 자리에서 260ms 동안 펼쳐지고 접힌다. 동작 줄이기에서는 내용이 즉시 나타난다. |
| 분석 탭 적용 | [DesignBookmark · Stat card](https://designbookmark.com/motion#db-stat-card) | 수치에 단위와 날짜를 붙인다. 분석 탭의 막대는 마인크래프트의 어제와 오늘 이용시간을 나란히 보여준다. |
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

Flutter 3.50.1, Dart 3.14, Android 10(API 29) 이상을 사용한다. 저장소 루트에서 로컬 서버를 실행하면 맥의 브라우저와 Android 앱이 같은 Dart 게이트웨이를 거쳐 Go API에 접근한다. [서버 실행과 접속 코드 설정](../admin_server/README.md#부모-앱과-로컬-api)

| 화면 | 보호자 세션으로 읽는 경로 | 표시하는 데이터 |
|---|---|---|
| 홈 | `GET /v1/me` → `GET /v1/children/{id}/reports/latest?source=live` | 연결된 자녀, 관심사·설명, 질문, 관측 기간과 리포트 상태 |
| 분석 | `GET /v1/me` → `GET /v1/children/{id}/usage?from=YYYY-MM-DD&to=YYYY-MM-DD&source=live` | `localDate`, 앱 키 또는 분류, `durationMs` |
| 커뮤니티 | `GET /v1/posts?source=live` → `GET /v1/posts/{id}?source=live` | 게시글 목록, 원문과 공개 댓글 |

맥에서는 [로컬 부모 앱](http://127.0.0.1:8811/app/)을 연다. Android 디버그 앱의 기본 주소는 `http://127.0.0.1:8811`이다. 아래 명령을 `app` 폴더에서 실행한다.

```sh
adb -s <기기-ID> reverse tcp:8811 tcp:8811
flutter run -d <기기-ID>
```

다른 서버는 `--dart-define=ICARE_API_BASE_URL=https://...`로 지정한다. Android 릴리스에는 HTTPS 주소를 명시한다. 웹 기본 주소는 앱을 제공한 출처다. 별도 포트에서 `flutter run -d chrome`을 실행하면 그 포트가 앱의 출처이므로, 로컬 API 확인에는 위의 동일 출처 부모 앱을 사용한다.

‘내 정보’에서 보호자 세션을 열고 ‘자녀 연결 코드 발급’을 누른다. 자녀 기기의 ‘내 정보’에서 ‘자녀 기기 연결’을 열어 자녀 테스트 계정으로 접속하고 코드를 입력한 뒤 사용량 공유에 동의한다. 연결 후 동의를 철회하거나 다시 설정할 수 있다. Android 부모와 자녀 세션은 각각 기기의 보안 저장소에 보관하고 시작 시 서버에서 확인한다. 다른 플랫폼의 세션은 실행 중에만 유지한다. Android 플랫폼 브리지는 사용정보 접근 권한과 설정 이동, OS 이벤트 기반 사용량 조회를 제공한다. OS의 이벤트 보존 범위를 확인할 수 없으므로 조회는 항상 `partial`이며, 관측되지 않은 범위와 완결되지 않은 사용 구간을 표시한다. 사용량 자동 수집과 전송은 아직 지원하지 않는다. [가족·동의·사용량 계약](../server/README.md)
