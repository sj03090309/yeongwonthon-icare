# 아이케어 관리자 웹

운영자는 기간과 출처별 전송·리포트 결과를 조회하고, 지원용 계정 ID로 부모·자녀를 찾아 정지하거나 복구할 수 있습니다. 신고 화면은 글·댓글 원문, 접수 사유, 처리자와 조치 이력을 함께 보여 줍니다. 시각은 한국 시간 기준입니다. 열린 화면은 다시 돌아올 때와 이용 중 30초마다 현황이나 목록을 새로 읽습니다.

## 맥에서 로컬 데이터로 실행

Flutter와 Dart, Go, JSON 함수를 지원하는 SQLite 3가 설치된 환경에서 저장소 루트의 스크립트를 실행합니다. Flutter 3.50.1, Dart 3.14, Go 1.27에서 검증했습니다.

```sh
./tool/run_admin.sh
```

[로컬 콘솔 열기](http://127.0.0.1:8811/). 운영자 설정이 없는 기본 실행 또는 `--local`은 `build/admin-local.sqlite3`에서 시작합니다. 관리자 로그인 없이 회원·가족과 실사용 활동을 확인할 수 있습니다. 부모 앱의 ‘내 정보’에 입력할 접속 코드는 `build/parent-access-code.txt`에 생성됩니다. 기존에 지정한 `ICARE_DEMO_ACCESS_CODE`가 있으면 그 값을 사용합니다.

합성 회원·신고·활동으로 화면을 시연할 때는 `./tool/run_admin.sh --demo`를 사용합니다. 시연의 변경 사항은 기존 `build/admin-demo.sqlite3`에 보존됩니다. 로컬·시연 모드는 루프백에서만 열리며 운영 DB와 파일을 구분합니다. Flutter나 Go가 PATH에 없으면 `FLUTTER_BIN`, `DART_BIN`, `GO_BIN`을 지정할 수 있습니다.

ChatGPT에 로그인한 Codex CLI로 부모 홈의 대화 질문을 생성하려면
`ICARE_AI_PROVIDER=codex ./tool/run_admin.sh --local`을 실행합니다.
[계정 연결과 실행 설정](../server/README.md#로컬-codex-연동)

## 운영 DB로 실행

기존 Android 서버가 같은 파일을 사용할 수 있도록 `ICARE_DB_PATH`를 지정합니다. 기본 파일은 저장소의 `server/icare.sqlite3`입니다. 셸이나 서비스의 시크릿 설정을 통해 운영자 ID와 암호를 공급하고 다음 명령을 실행합니다.

```sh
read -r ICARE_ADMIN_USER
read -rs ICARE_ADMIN_PASSWORD
export ICARE_ADMIN_USER ICARE_ADMIN_PASSWORD
./tool/run_admin.sh --live
```

실행 시 위 두 변수에는 실제 값이 있어야 합니다. 운영 로그인에는 서버가 발급하는 8시간짜리 HttpOnly 쿠키를 사용합니다. 이번 변경을 적용하거나 운영자 자격 증명을 교체하면 기존 운영자 세션은 다시 로그인해야 합니다. 인증 앱을 사용하려면 서버에 같은 Base32 키를 `ICARE_ADMIN_TOTP_SECRET`으로 등록합니다. 인증에 성공한 코드는 한 번만 사용할 수 있습니다. 외부에서 운영할 때는 2단계 인증 키와 TLS를 종료하는 프록시의 공개 출처(예: `https://admin.example.com`)를 `ICARE_PUBLIC_ORIGIN`으로 지정합니다. 이때 서버는 Secure 쿠키를 발급합니다.

스크립트는 Flutter의 `lib/main_admin.dart`를 빌드하고 Dart(Shelf)와 프로젝트의 기존 Go API를 함께 시작합니다. 웹과 Android가 접속하는 주소는 Dart의 주소 하나입니다. 기본은 8811번 포트이고 `ICARE_ADMIN_PORT`로 바꿀 수 있습니다. `/v1/admin/*`는 Dart에서 처리하고, 나머지 `/v1/*`와 `/health`는 내부 Go API로 전달합니다. Go는 루프백에서만 수신합니다. 두 서비스가 같은 SQLite 파일과 [스키마](../server/internal/api/schema.sql)를 사용합니다. `--live`에서는 부모 앱의 시연 접속 코드가 환경에 남아 있어도 비활성화됩니다. 두 서버 중 하나가 종료되면 스크립트가 나머지 서버도 종료합니다.

## 화면 구성과 참고 자료

- **운영 현황**은 가장 오래 대기한 신고의 원문을 바로 열고, 오류와 서비스 활동에는 선택한 기간·출처를 함께 표시합니다. 날짜별 막대에 포인터를 올리거나 키보드 방향키를 누르면 실제 건수를 읽을 수 있습니다. 신고 대기열의 접수·검토 흐름은 Discourse를 참고했습니다. [Discourse 신고 검토 가이드](https://meta.discourse.org/t/discourse-moderation-guide-part-3-managing-content/406266)
- **회원 관리와 신고 처리**는 상태 탭, 검색·유형 필터, 결과 목록을 한 표 안에 둡니다. 넓은 창에서는 선택한 항목의 원문과 이력이 옆에 열리고, 좁은 창에서는 목록으로 돌아가 검색 조건을 이어갈 수 있습니다. [IBM Carbon 데이터 표](https://carbondesignsystem.com/components/data-table/usage/) · [Android 목록·상세 레이아웃](https://developer.android.com/design/ui/mobile/guides/layout-and-content/common-layouts)
- 상단 메뉴와 상태 필터에서는 흰색 선택 표시가 누른 항목으로 이동합니다. 운영 현황의 ‘오류 상세 보기’는 카드 안에서 오류 유형과 최근 요청을 펼칩니다. [Segmented control](https://designbookmark.com/motion#db-segmented-control) · [Expand card](https://designbookmark.com/motion#db-expand-card)
- 회원과 신고 조치 버튼은 서버 응답을 기다리는 동안 ‘저장 중’을 표시하고, 저장되면 체크 표시와 ‘저장 완료’로 바뀝니다. 모션 줄이기를 켜면 선택과 펼침, 저장 피드백이 즉시 전환됩니다. [Loading to success](https://designbookmark.com/motion#db-loading-success) · [Apple 모션 가이드](https://developer.apple.com/design/human-interface-guidelines/motion)

## 부모 앱과 로컬 API

맥에서는 한 서버가 관리자 웹 `/`, 부모 앱 `/app/`, API `/v1/`를 제공한다. 로컬 관리자 세션과 보호자 세션은 독립적이다. 저장소 루트에서 `./tool/run_admin.sh --local`을 실행한 뒤 다음 순서로 확인한다.

1. [부모 앱](http://127.0.0.1:8811/app/)의 ‘내 정보’에서 로그인하고 자녀 연결 코드를 발급한다. 자녀 세션으로 코드를 등록하고 사용량 공유에 동의한다. Android 디버그 기기에서는 `adb -s <기기-ID> reverse tcp:8811 tcp:8811` 후 앱을 실행한다. 로그인 없는 로컬 서버는 루프백 호스트만 받으므로 에뮬레이터에서도 이 경로를 사용한다.
2. 자녀 Android 화면에서 ‘사용정보 접근 설정’을 허용한 뒤 ‘이용 기록 보내기’를 누른다. 부모 홈에서 리포트, 분석에서 날짜별 앱 사용 기록을 확인한다. 기본 부모 앱은 세 탭 모두 `source=live`를 요청한다. 연결된 자녀가 없거나 해당 출처에 기록이나 글이 없으면 빈 상태를 표시한다. [탭별 API 목록](../app/README.md#실행)
3. 커뮤니티에서 게시글·댓글을 신고하고 관리자 웹에서 원문과 사유를 확인해 처리한다. 앱을 새로고침해 숨김 또는 게시 유지 결과를 확인한다. ‘회원 관리’에서는 부모 앱의 지원 ID로 일시정지·복구할 수 있다.

‘회원 현황’은 보호자와 자녀를 각각 한 줄에 표시하며 인원수와 전체 회원 대비 비율을 보여 준다. ‘서비스 활동’에서 기간과 출처를 선택하면 수신·완료·오류의 일별 추이를 볼 수 있다. ‘일별 내역 보기’에서 건수를 확인한다. 최근 수신·완료 시각과 현재 분석 대기는 선택한 출처 기준이며, 빈 기간에도 마지막 성공 시각을 확인할 수 있다.

운영 현황에서 회원·가족·신고 수는 현재 전체 상태를, 성공·실패·입력 부족은 선택한 기간과 출처의 기록을 나타냅니다. 서버가 관측한 전송 시도가 실패율의 분모이며, 성공 응답을 받은 재전송도 한 시도로 포함됩니다. 입력을 판독하기 전에 실패한 요청은 ‘출처 미확인’에서 확인합니다. 오류 상세에서 유형을 선택하면 해당 유형의 최근 요청을 최대 30건까지 확인할 수 있습니다.

수집 동의 철회는 앱의 데이터 공유 동의가 사용 가능 상태에서 철회된 경우에만 서버가 집계합니다. 선택 기간의 전체 출처를 합산하고 Android 시스템 권한 상태는 별도로 추정하지 않습니다. 기존 DB에는 업데이트 이후의 철회와 추가 운영 오류부터 기록됩니다.

## 검증

```sh
(cd app && flutter pub get && flutter analyze && flutter test)
(cd admin_server && dart pub get && dart analyze && dart test)
(cd server && go test ./...)
```
