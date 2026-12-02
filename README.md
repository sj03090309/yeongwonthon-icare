# I-CARE (아이케어)

> **아이의 관심을 이해하고, 가족의 대화로 연결하다.**
>
> 영원톤 2026 · 1팀 · AI로 연결하는 세상, 모두를 위한 가능성

I-CARE는 자녀의 스마트폰 이용 기록을 바탕으로 부모가 아이의 관심사를 이해하고 실제 대화와 활동을 시작할 수 있도록 돕는 가족 소통 서비스다. 스마트폰 사용 관리는 서비스에 진입하는 이유이고, 자녀 이해와 가족 관계 형성은 지속적으로 이용하는 이유다.

[핵심 기능](#핵심-기능) · [시스템 아키텍처](#시스템-아키텍처) · [데이터와 AI](#데이터와-ai) · [사업 모델](#사업-모델) · [실행 방법](#실행-방법) · [검증 및 구현 범위](#검증-및-구현-범위)

## 문제와 해결

![기존 이용시간 중심 관리와 I-CARE의 대화 중심 경험 비교](demo/readme/01-problem.png)

맞벌이 부모는 자녀가 스마트폰을 얼마나 사용하는지 확인하더라도 무엇에 관심을 두고 어떤 이야기를 나누면 좋을지 파악하기 어렵다. 사용시간 관리만으로는 부모와 자녀의 세대 간 문화 격차를 해소할 수 없다.

첫 타깃은 초등학생 자녀를 둔 부모다. 자녀에게 별도의 일기, 관심사 입력, 콘텐츠 공유를 요구하지 않는다. 최초 가족 연결과 권한·동의 설정 이후 평소처럼 휴대전화를 사용하면 앱 이용 통계가 자동으로 수집된다. 부모는 퇴근길에 관심사와 관측 근거를 확인하고, 집에 돌아가 아이와 나눌 질문을 얻는다.

![가족 연결, 일상 사용, 관심사 확인, 가족 대화의 사용자 여정](demo/readme/02-family-journey.png)

## 핵심 기능

| 영역 | 사용자 경험 |
| --- | --- |
| 가족 연결 | 보호자가 발급한 10분 일회용 QR 또는 코드로 자녀 Android 기기 연결 |
| 홈 | 관측된 대표 관심사, 근거, 오늘 건넬 질문 |
| 분석 | 최근 7일 이용 통계, 날짜별·앱별 사용 기록, 사용 목표 |
| 앱 사용 관리 | 최근 관측 앱별 허용·차단·시간 제한 정책 설정, 관리 Android 기기에서 허용·차단 집행 지원 |
| 커뮤니티 | 학부모 게시글·댓글 작성, 조회, 검색 및 신고 |
| I-CARE PASS | 가상 구독, 계정별 등급, 상세 관심사, 주간·월간 및 다자녀 분석 |
| 관리자 웹 | 회원 상태, 신고 처리, 운영 현황, 구독 집계 |

부모 앱은 홈·분석·커뮤니티·내 정보 네 개의 탭을 사용한다. Android와 iOS 부모 앱은 동일한 Flutter 화면과 테마를 공유한다. 자녀의 자동 데이터 수집은 Android에서 지원한다.

### 화면 설계

![부모 홈 초기 디자인 후보 비교](demo/parent-home/comparison.png)

초기 홈 디자인 A·B·C 비교에서 B(관심사 먼저)를 선택했다. 현재 화면은 이 구성을 기반으로 실제 API, 대화 카드, 상세 관측, 계정 연결 및 PASS를 통합했다. 위 이미지는 초기 디자인 비교다. [탭 전환 동작](demo/parent-home/tab-bar.gif) · [앱 상세 안내](app/README.md)

### 앱 사용 관리

![부모 정책 설정에서 자녀 Android 집행까지의 흐름](demo/readme/06-app-policy.png)

부모 앱의 **분석 → 앱 사용 관리**에서 최근 관측된 앱의 허용·차단·시간 제한 정책을 설정한다. 서버는 가족 관계와 수집 동의를 확인하고 정책을 저장한다. 자녀 단말은 백그라운드 작업 또는 '앱 사용 설정 동기화'를 통해 정책을 읽는다.

Device Owner 또는 Profile Owner 권한을 가진 관리 Android 단말에서는 DevicePolicyManager를 이용한 앱 중단·해제 코드가 구현되어 있다. 일반 APK 설치와 사용정보 접근 권한만으로는 앱을 차단할 수 없다. 시간 제한 정책은 저장할 수 있으나 시간 초과에 따른 집행은 지원하지 않는다. 필수 시스템 앱과 I-CARE는 차단 대상에서 제외하며, 동의 철회 시 I-CARE가 설정한 차단 해제를 요청한다.

[정책 API](server/internal/api/app_policies.go) · [Android 집행 구현](app/android/app/src/main/java/kr/icare/icare_home/AppPolicyPlugin.java) · [사용 관리 검증 범위](https://github.com/sj03090309/yeongwonthon-icare/pull/78)

## 시스템 아키텍처

### 클라우드 테스트 배포

![Android 단말, Go 서비스 서버, SQLite 영속 볼륨, Supabase 인증의 배포 구성](demo/readme/03-cloud-architecture.png)

현재 외부 테스트 배포는 Fly.io에서 Go API를 제공한다. Android 부모·자녀 단말은 HTTPS로 이 API에 직접 연결한다. Android 부모 앱은 Supabase Auth로 로그인하고 Go 서버의 서비스 세션으로 교환한다.

| 배포 단위 | 구성 |
| --- | --- |
| Android 단말 | 부모·자녀 역할을 지원하는 Flutter APK 및 Android 네이티브 기능 |
| iOS 단말 | 공통 Flutter 부모 앱. 시뮬레이터 검증 경로와 기기 서명 필요 |
| Fly.io | Go API, 도쿄 리전(nrt), 단일 공유 CPU·256MB 인스턴스 |
| 서비스 DB | Fly.io 영속 볼륨 `/data/icare.sqlite3` |
| 외부 인증 | Supabase Auth. 서비스 DB를 대체하지 않음 |

[테스트 API 상태 확인](https://gentle-aurora-518.fly.dev/health) · [배포 설정](server/fly.toml) · [Dockerfile](server/Dockerfile) · [서버 배포 안내](server/README.md)

### 로컬 통합 및 관리자 웹

```mermaid
flowchart LR
    P["부모 Web / 모바일"] --> D
    A["관리자 Web"] --> D
    C["자녀 Android"] --> D
    subgraph Host["로컬 서버 호스트"]
        D["Dart Shelf :8811<br/>웹 호스팅 · 관리자 API · Gateway"]
        G["Go API :18081"]
        DB[("공용 SQLite")]
        CLI["Codex CLI · 선택"]
        D -->|서비스 API| G
        D -->|관리자 API| DB
        G --> DB
        G -.-> CLI
    end
    CLI -.-> O["OpenAI"]
```

`tool/run_admin.sh`는 부모 Web·관리자 Web을 빌드하고 Dart 및 Go 프로세스를 함께 시작한다. Dart는 웹 정적 파일과 관리자 API를 제공하고 일반 서비스 API는 내부 Go로 전달한다. 두 프로세스는 같은 SQLite 파일을 사용한다. 로컬·합성 시연 DB는 운영 DB와 분리된다.

이 구성은 Fly.io의 Go 단독 테스트 배포와 별개다. 관리자 Web과 로컬 Codex가 클라우드에도 배포되었다는 의미는 아니다.

### 기술 스택

| 계층 | 기술 및 역할 |
| --- | --- |
| 앱 | Flutter / Dart, Android·iOS 부모 화면, Android 자녀 화면, Flutter Web |
| Android Native | Java·Kotlin, UsageStatsManager, WorkManager, MethodChannel, DevicePolicyManager |
| 서비스 | Go `net/http`, REST API, 서버 측 인증·인가·집계·분석 |
| 관리자 | Dart Shelf, Flutter Web, HTTP 프록시 |
| 데이터베이스 | SQLite, WAL, 트랜잭션, 멱등 요청 및 고유 키 |
| 인증 | Supabase Auth(Android 부모), 서비스 Bearer 세션, 일회용 가족 초대 |
| AI | 로컬 Codex CLI의 구조화된 주제별 질문 생성 및 캐시, 규칙 기반 분석·대체 경로 |
| 배포·검증 | Docker, Fly.io, GitHub Actions, Go·Flutter·Android·Dart 테스트 |

## 데이터와 AI

![자동 수집, 통계 분석, 부모 행동 제안의 데이터 파이프라인](demo/readme/04-data-pipeline.png)

### 자동 수집과 데이터 정합성

Android의 UsageStatsManager로 관측된 앱 이용시간, 앱 이름 및 OS 분류, 실행 세션·시간대 정보를 조회한다. 앱 패키지 식별자는 해시로 전송하고 이름을 확인할 수 없는 항목은 분류별로 합산한다. 사용정보 접근 권한과 수집 동의가 필요하며 대화 내용·검색어·입력한 글은 수집하지 않는다. 해시만으로 익명화가 보장되는 것은 아니다.

WorkManager는 연결 및 동의 후 즉시 수집을 예약하고 최소 15분 간격으로 재시도한다. 실제 실행 시각은 OS 배터리 정책의 영향을 받는다. 오프라인 대기열, 중복 전송 처리, 서버 시각 보정, 영구 거부된 배치의 정리 및 동의 철회 처리를 구현했다.

서버는 앱별 일별 스냅샷을 영속화하고 관측 기간 및 품질을 유지한다. 기록이 없는 날짜와 관측된 0분을 구분한다. 가족 관계와 활성 동의를 확인한 보호자만 자녀 기록을 조회할 수 있다. 동의 철회 시 전송을 중단하고 서버가 철회를 처리하면 부모 조회를 차단한다.

### 통계 분석과 생성형 AI

![공개 주제 목록, 로컬 AI 질문 생성 및 캐시, 부모에게 질문 제안](demo/readme/05-ai-pipeline.png)

관심사 순위, 상대 점수, 이용량과 기간별 변화는 Go 서버가 계산한다. 관심 점수는 이용시간, 관측일 비율, 세션 수를 조합하는 상대 지표이며 실제 심리적 관심 확률이 아니다. 앱 이름과 OS 분류는 관심사를 이해할 단서로 사용한다.

로컬 Codex 모드는 공개 주제 목록으로 한국어 질문을 생성하고 결과를 캐싱한다. 자녀의 앱 이름·식별자 및 개별 이용 기록을 모델에 전달하지 않는다. 서버가 실제 관측에 맞는 질문을 선택한다. 모델 연결 실패 시 규칙 기반 질문을 제공하며, 기본 클라우드 분석과 확장 활동 추천은 규칙 기반이다.

확장 리포트는 종료일 포함 7일(주간)과 30일(월간)을 집계한다. 이전 기간과의 비교는 완전 관측 및 동일 시간대 등 조건을 충족할 때만 제공한다. 다자녀 분석은 동의한 자녀들의 관측 및 공통 분류를 활용해 가족 활동을 추천한다. 앱 내부 콘텐츠, 실제 기분, 친구 관계를 앱 이용량만으로 확정하지 않는다.

[기본 분석](server/internal/api/reports.go) · [확장 분석](server/internal/api/extended_reports.go) · [Codex 분석기](server/internal/api/model_codex.go)

## 사업 모델

![I-CARE PASS BASIC, BLUE, GOLD 상품 비교](demo/readme/07-pass.png)

사용 기록 확인과 관리 기능으로 진입하고, 자녀 이해와 가족 대화·학부모 커뮤니티로 재방문을 유도한다. 더 상세한 분석은 구독 가치로 제공한다.

| 혜택 | BASIC | BLUE | GOLD |
| --- | :---: | :---: | :---: |
| 가족 연결·기본 관리·이용 기록 | ✓ | ✓ | ✓ |
| 기본 관심사·대화·커뮤니티 | ✓ | ✓ | ✓ |
| 구독 등급 배지 | — | ✓ | ✓ |
| 상세 관심사 분석·심화 추천 | — | ✓ | ✓ |
| 주간 리포트 | — | ✓ | ✓ |
| 상세 월간 리포트 | — | — | ✓ |
| 다자녀 통합 분석 | — | — | ✓ |
| 월 표시 가격 | 무료 | 9,900원 | 19,900원 |

PASS는 기존 계정과 SQLite에 연동된 실제 구독 상태를 관리한다. 서버에서 상품별 접근 권한을 확인하며, 가상 가입·해지의 실제 청구액은 0원이다. 가격은 팀의 상품 가설이다. 실제 결제·정기 과금 및 교육기관 광고·제휴는 후속 사업 범위다. 광고 구매 여부로 AI 추천 순위를 높이는 모델은 채택하지 않는다.

[구독 처리](server/internal/api/billing.go) · [구독 화면](app/lib/features/billing/billing_page.dart)

## 실행 방법

공개 애플리케이션 저장소만으로 소스와 실행 안내를 확인할 수 있다. 기획 문서 저장소는 프로젝트의 기획 과정을 공유하기 위해 공개했으며, 아래 실행에는 필요하지 않다.

```bash
git clone https://github.com/sj03090309/yeongwonthon-icare.git
cd yeongwonthon-icare
```

### 로컬 통합 환경 (macOS/Linux)

Flutter, Dart, Go 및 JSON 함수를 지원하는 SQLite가 필요하다.

```bash
./tool/run_admin.sh --local
```

- 부모 Web: <http://127.0.0.1:8811/app/>
- 관리자 Web: <http://127.0.0.1:8811/>
- 로컬 부모 접속 코드: `build/parent-access-code.txt`

합성 데이터 시연은 `./tool/run_admin.sh --demo`로 실행한다. 로컬 및 합성 모드는 루프백 전용이다. AI 질문을 생성하려면 로컬 환경에서 Codex CLI의 ChatGPT 로그인을 완료한 뒤 실행한다.

```bash
ICARE_AI_PROVIDER=codex ./tool/run_admin.sh --local
```

### Android 앱

```bash
cd app
flutter pub get
flutter build apk --release --dart-define=ICARE_API_BASE_URL=https://gentle-aurora-518.fly.dev
```

Flutter 3.50.1 / Dart 3.14, Android 10(API 29) 이상, iOS 15 이상을 대상으로 한다. Android 릴리스와 iOS 프로파일·릴리스에는 유효한 HTTPS API 주소가 필요하다. iOS는 Xcode 및 실제 기기 실행 시 서명 설정이 필요하다.

[앱 빌드·가족 연결 안내](app/README.md) · [서버 설정 및 API 명세](server/README.md) · [관리자 웹 설정](admin_server/README.md)

### 검증 명령

```bash
(cd server && go test ./...)
(cd app && flutter pub get && flutter analyze && flutter test)
(cd app/android && ./gradlew :app:testDebugUnitTest)
(cd admin_server && dart pub get && dart analyze && dart test)
```

## 검증 및 구현 범위

2026년 11월 29일 해커톤 결과물(`e997298` 기준).

| 기능 | 구현·검증 범위 |
| --- | --- |
| Android 실제 이용 기록 | 에뮬레이터 수집·전송 및 부모 조회 검증 기록 |
| 백그라운드 자동 수집 | WorkManager, 오프라인 대기열, 동의 철회 및 재시도 구현 |
| iOS 부모 앱 | 공통 Flutter UI 및 이전 iPhone 시뮬레이터 통합 테스트 기록. 최신 iOS CI는 비활성화 |
| AI | 로컬 Codex 실제 질문 생성 기록, 기본 서버 규칙 기반 분석 |
| PASS | 6개 혜택의 코드 및 API 구현, 가상 결제. 기간 비교는 충분한 관측 필요 |
| 앱별 제한 | 부모 UI·정책 API·자녀 동기화·관리 기기 허용 및 차단 코드. 시간 집행 미지원 |
| 외부 서버 | Fly.io 테스트 배포의 헬스 체크 확인 기록. 최종 커밋 배포 및 전체 단말 통합 검증은 별도 |
| 테스트 | PR #73: Flutter 95개, Dart 관리자 12개, Go 전체 테스트 통과 보고. PR #78: 관련 Flutter 12개 및 Android 디버그 APK 빌드·설치, 관리 권한 설정 확인 |

[PR #73](https://github.com/sj03090309/yeongwonthon-icare/pull/73) · [PR #77](https://github.com/sj03090309/yeongwonthon-icare/pull/77) · [PR #78](https://github.com/sj03090309/yeongwonthon-icare/pull/78) · [CI 실행 기록](https://github.com/sj03090309/yeongwonthon-icare/actions)

PR #78의 부모 정책 설정부터 대상 앱의 실제 차단·해제까지 전체 기기 검증은 미완료다. 최신 CI는 GitHub 계정 결제·지출 한도 문제로 실행되지 않은 기록이 있다. 개별 테스트 통과와 최신 전체 CI 통과를 구분한다.

후속 범위는 일반 소비자 기기의 관리 권한 및 시간 제한 집행, 충분한 장기 관측 데이터 검증, 앱 분류 정확도 개선, 운영 환경의 AI·인증·배포 안정화 및 실제 결제다.

## 저장소 구성

```text
app/             Flutter 앱, Android/iOS 네이티브 코드, 앱 테스트
server/          Go 서비스, SQLite 스키마, API 테스트, Fly.io 배포
admin_server/    Dart 관리자 API 및 프록시, 관리자 테스트
tool/            통합 실행 스크립트
demo/            UI 시안 및 README 시각 자료
.github/         CI 설정
docs/            내부 기획 문서 서브모듈
```

**I-CARE는 스마트폰을 관리하는 것을 넘어, 아이를 이해하고 가족의 대화로 연결하는 시작이다.**
