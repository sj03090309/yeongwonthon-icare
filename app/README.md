# 아이케어 부모 홈 디자인 비교

같은 합성 기록으로 부모 홈을 세 가지 순서로 구성한 Android용 Flutter 예시다. 먼저 보여주는 정보가 달라질 때 부모가 대화 질문과 근거를 어떻게 찾는지 비교할 수 있다. [제품 기획서](https://github.com/coding-pelican/yeongwonthon-icare-docs/blob/e0a082121ffe4615f4dd8fd29234b34b565b7b0c/docs/02_Product_Requirements.md)

[세 화면 비교](../demo/parent-home/comparison.png) · [탭 바 동작](../demo/parent-home/tab-bar.gif) · [오프라인 비교 HTML](../demo/parent-home/comparison.html)

| 시안 | 첫 화면의 중심 | 비교할 점 |
|---|---|---|
| A · 대화 먼저 | 노란 말풍선에 오늘 건넬 질문을 크게 표시 | 퇴근길에 읽고 아이에게 바로 말하기 쉬운가 |
| B · 관심사 먼저 | 가장 뚜렷한 관심 주제를 크게 표시하고 두 번째 주제를 아래에 배치 | 낯선 게임 이름을 눌러 의미와 질문을 찾기 쉬운가 |
| C · 기록 먼저 | 마인크래프트 이용시간을 두 줄의 막대로 표시 | 어제와 오늘의 기록을 바탕으로 질문을 납득할 수 있는가 |

예시에서는 마인크래프트를 어제 60분, 오늘 90분 이용했다. 오늘 YouTube 30분을 합친 전체 사용시간은 2시간이다. 관심사 근거는 이틀치로 제한되며, 평소와 비교할 기준은 더 모으는 중이다. YouTube는 ‘영상 콘텐츠’까지 표시한다.

## 화면에서 확인할 수 있는 동작

- 상단의 **시안 A/B/C** 메뉴로 홈 구성을 바꾼다. ‘추천 근거 보기’나 관심사 이름을 누르면 설명·관찰 기록·대화 질문·함께할 활동이 담긴 바텀시트가 열린다.
- **사용관리**를 누르면 앱별 시간과 예시 목표를 본다. 같은 Flutter 화면을 Android 또는 Chrome에서 실행할 수 있다. 브라우저 주소에는 `?view=A`, `?view=B`, `?view=C`를 지정할 수 있다.
- 예시는 로컬 합성 데이터를 읽는다. 표정은 관찰된 이용 패턴을 나타낸다. 이 예시에서는 평소와 비교할 기록이 부족해 중립 표정을 쓴다. 상세의 숫자는 관측된 이용시간이다.

## Flutter에 반영할 레퍼런스

| 적용 수준 | 레퍼런스 | 아이케어에 가져올 부분 |
|---|---|---|
| 세 안에 적용 | [FlutterFX · Circles Animation](https://www.flutterfx.com/docs/components/circles-anim) | 원이 커지는 예제에서 확대 동작만 가져왔다. 상황 아이콘은 400ms 동안 한 번 커지고 상황 문구는 즉시 읽힌다. 동작 줄이기에서는 완성된 아이콘을 바로 표시한다. |
| 세 안에 적용 | [DesignBookmark · Expand card](https://designbookmark.com/motion#db-expand-card), [Animate UI · Sheet](https://animate-ui.com/docs/primitives/radix-ui/sheet), [Flutter 바텀시트](https://api.flutter.dev/flutter/material/showModalBottomSheet.html) | 관심사를 누르면 같은 제목의 바텀시트가 열린다. 질문의 근거는 시트를 여는 첫 탭에서 보인다. |
| C에 적용 | [DesignBookmark · Stat card](https://designbookmark.com/motion#db-stat-card) | 수치에 단위와 날짜를 붙인다. C의 막대는 마인크래프트 이용시간만 비교하며 전체 기기 사용시간은 별도 행에 둔다. |
| 세 안에 적용 | [DesignBookmark · Bottom bar](https://designbookmark.com/motion#db-bottom-bar), [Apple · Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/), [Flutter 패키지](https://pub.dev/packages/liquid_glass_widgets) | 홈·분석·커뮤니티·내 정보를 떠 있는 유리 캡슐에 담았다. 스크롤할 때 카드의 색이 뒤로 비친다. 탭을 누르거나 가로로 끌어 선택을 옮길 수 있다. |
| 가족 연결 후속 후보 | [Mobbin · Connecting & Linking](https://mobbin.com/explore/mobile/flows/connecting-linking), [DesignBookmark · Step progress](https://designbookmark.com/motion#db-step-progress) | 부모가 코드를 발급하고 자녀가 입력하는 흐름, 수집 항목 안내, 권한 설정 결과를 순서대로 보여준다. 코드 만료와 권한 거부는 해당 단계에 안내한다. |
| 상세 탐색 후속 후보 | [Flutter Material Motion · Container transform](https://pub.dev/packages/animations#container-transform), [Animate UI · Accordion](https://animate-ui.com/docs/primitives/radix-ui/accordion) | 전체 화면으로 여는 커뮤니티 글에는 목록 행이 상세로 확장되는 전환이 어울린다. 긴 날짜별 기록은 핵심 근거를 먼저 보여준 뒤 추가로 펼칠 수 있다. |
| 필터 후속 후보 | [DesignBookmark · Segmented control](https://designbookmark.com/motion#db-segmented-control) | 커뮤니티 목록에서 ‘전체 글 / 관심사 글’을 오갈 때 쓴다. 홈의 네 탭과 역할이 겹치지 않는다. |

웹 예제에서는 읽는 순서와 눌렀을 때의 반응을 참고했다. Flutter 예시는 Dart 위젯으로 작성했다. 한글 본문은 [Noto Sans KR](https://github.com/google/fonts/tree/main/ofl/notosanskr)을 내장하며 글꼴 라이선스는 [OFL.txt](assets/type/OFL.txt)에 있다.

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
