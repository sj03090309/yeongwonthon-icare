# 아이케어 관리자 웹

운영자는 기간과 출처별 전송·리포트 결과를 조회하고, 지원용 계정 ID로 부모·자녀를 찾아 정지하거나 복구할 수 있습니다. 신고 화면은 글·댓글 원문, 접수 사유, 처리자와 조치 이력을 함께 보여 줍니다. 시각은 한국 시간 기준입니다. 열린 화면은 다시 돌아올 때와 이용 중 30초마다 현황이나 목록을 새로 읽습니다.

## 로컬 시연

Flutter와 Dart, Go, JSON 함수를 지원하는 SQLite 3가 설치된 환경에서 저장소 루트의 스크립트를 실행합니다. Flutter 3.50.1, Dart 3.14, Go 1.27에서 검증했습니다.

```sh
./tool/run_admin.sh
```

[로컬 콘솔 열기](http://127.0.0.1:8811/). 별도의 운영자 설정이 없으면 기본 실행으로 시연 콘솔이 열립니다. 주소나 상세 링크를 열면 합성 데이터 전용 세션이 자동으로 준비됩니다. 시연은 루프백에서만 열리며 `build/admin-demo.sqlite3`에 합성 회원·신고·운영 기록을 생성합니다. 재실행하면 처리 결과가 보존됩니다. Flutter 또는 Go가 PATH에 없으면 `FLUTTER_BIN`, `DART_BIN`, `GO_BIN`으로 실행 파일을 지정할 수 있습니다.

## 운영 DB로 실행

기존 Android 서버가 같은 파일을 사용할 수 있도록 `ICARE_DB_PATH`를 지정합니다. 기본 파일은 저장소의 `server/icare.sqlite3`입니다. 셸이나 서비스의 시크릿 설정을 통해 운영자 ID와 암호를 공급하고 다음 명령을 실행합니다.

```sh
read -r ICARE_ADMIN_USER
read -rs ICARE_ADMIN_PASSWORD
export ICARE_ADMIN_USER ICARE_ADMIN_PASSWORD
./tool/run_admin.sh --live
```

실행 시 위 두 변수에는 실제 값이 있어야 합니다. 운영 로그인에는 서버가 발급하는 8시간짜리 HttpOnly 쿠키를 사용합니다. 인증 앱을 사용하려면 서버에 같은 Base32 키를 `ICARE_ADMIN_TOTP_SECRET`으로 등록합니다. 외부에서 운영할 때는 2단계 인증 키와 TLS를 종료하는 프록시의 공개 출처(예: `https://admin.example.com`)를 `ICARE_PUBLIC_ORIGIN`으로 지정합니다. 이때 서버는 Secure 쿠키를 발급합니다.

스크립트는 Flutter의 `lib/main_admin.dart`를 빌드하고 Dart(Shelf)와 프로젝트의 기존 Go API를 함께 시작합니다. 웹과 Android가 접속하는 주소는 Dart의 주소 하나입니다. 기본은 8811번 포트이고 `ICARE_ADMIN_PORT`로 바꿀 수 있습니다. `/v1/admin/*`는 Dart에서 처리하고, 나머지 `/v1/*`와 `/health`는 내부 Go API로 전달합니다. Go는 루프백에서만 수신합니다. 두 서비스가 같은 SQLite 파일과 [스키마](../server/internal/api/schema.sql)를 사용합니다.

## 화면 구성과 참고 자료

- **운영 현황**은 가장 오래 대기한 신고의 원문을 바로 열고, 오류와 서비스 활동에는 선택한 기간·출처를 함께 표시합니다. 날짜별 막대에 포인터를 올리거나 키보드 방향키를 누르면 실제 건수를 읽을 수 있습니다. 신고 대기열의 접수·검토 흐름은 Discourse를 참고했습니다. [Discourse 신고 검토 가이드](https://meta.discourse.org/t/discourse-moderation-guide-part-3-managing-content/406266)
- **회원 관리와 신고 처리**는 상태 탭, 검색·유형 필터, 결과 목록을 한 표 안에 둡니다. 넓은 창에서는 선택한 항목의 원문과 이력이 옆에 열리고, 좁은 창에서는 목록으로 돌아가 검색 조건을 이어갈 수 있습니다. [IBM Carbon 데이터 표](https://carbondesignsystem.com/components/data-table/usage/) · [Android 목록·상세 레이아웃](https://developer.android.com/design/ui/mobile/guides/layout-and-content/common-layouts)
- 상단 메뉴와 상태 필터에서는 흰색 선택 표시가 누른 항목으로 이동합니다. 운영 현황의 ‘오류 상세 보기’는 카드 안에서 오류 유형과 최근 요청을 펼칩니다. [Segmented control](https://designbookmark.com/motion#db-segmented-control) · [Expand card](https://designbookmark.com/motion#db-expand-card)
- 회원과 신고 조치 버튼은 서버 응답을 기다리는 동안 ‘저장 중’을 표시하고, 저장되면 체크 표시와 ‘저장 완료’로 바뀝니다. 모션 줄이기를 켜면 선택과 펼침, 저장 피드백이 즉시 전환됩니다. [Loading to success](https://designbookmark.com/motion#db-loading-success) · [Apple 모션 가이드](https://developer.apple.com/design/human-interface-guidelines/motion)

## 회원과 신고를 Android에서 확인

기존 부모 홈은 기본으로 시안 데이터를 보여 줍니다. 닫힌 테스트에서 앱 연동을 확인하려면 서버 실행 전에 `ICARE_DEMO_ENABLED=true`와 테스트용 `ICARE_DEMO_ACCESS_CODE`를 설정합니다. 코드는 앱 실행 후 입력합니다. 로컬 테스트 DB에는 위 시연 모드를 사용할 수 있습니다.

```sh
cd app
flutter run -d <Android-기기-ID> --dart-define=ICARE_API_BASE_URL=http://10.0.2.2:8811
```

이 주소는 Android 에뮬레이터에서 호스트의 로컬 서버를 가리킵니다. USB 기기에서는 `adb reverse tcp:8811 tcp:8811` 후 `http://127.0.0.1:8811`을 사용할 수 있습니다. Android 릴리스 빌드에는 HTTPS 주소를 지정하세요.

1. 부모 앱의 ‘내 정보’에서 테스트 코드로 로그인하고 지원용 계정 ID를 복사합니다. ‘커뮤니티’에서 게시글을 열고 ‘글 신고’를 선택합니다. 댓글이 있는 글에서는 해당 댓글도 신고할 수 있습니다.
2. 웹의 ‘신고 처리’에서 원문과 신고 사유를 확인하고 숨김 또는 게시 유지를 선택한 뒤 사유를 입력합니다. 앱의 커뮤니티를 새로고침하면 조치 결과가 나타납니다.
3. 웹의 ‘회원 관리’에서 복사한 ID를 검색해 일시정지합니다. 이전 Android 세션은 즉시 만료됩니다. 복구한 뒤 같은 실행 중인 앱에서 다시 로그인하면 같은 ID에 새 세션이 발급됩니다. 닫힌 테스트용 단말 자격은 앱 메모리에 두므로 앱 프로세스를 종료하면 새 시연 계정으로 시작합니다.

운영 현황에서 회원·가족·신고 수는 현재 전체 상태를, 성공·실패·입력 부족은 선택한 기간과 출처의 기록을 나타냅니다. 서버가 관측한 전송 시도가 실패율의 분모입니다. 입력을 판독하기 전에 실패한 요청은 ‘출처 미확인’에서 확인합니다. 이미 운영 중인 DB의 오류 통계는 이 버전을 적용한 뒤부터 쌓입니다.

## 검증

```sh
(cd app && flutter pub get && flutter analyze && flutter test)
(cd admin_server && dart pub get && dart analyze && dart test)
(cd server && go test ./...)
```
