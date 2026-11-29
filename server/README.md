# 백엔드 (개발 중)

Go `net/http`와 SQLite를 사용합니다. `server` 디렉터리에서 실행합니다.

```powershell
go test ./...
go run ./cmd/server
```

기본 주소는 `127.0.0.1:8000`이며 `GET /health`로 상태를 확인합니다.
다른 기기에서 접근하려면 `ICARE_LISTEN_ADDR`을 명시적으로 설정하고 안전한
테스트 네트워크 및 HTTPS 종단을 사용합니다.
브라우저에서 다른 출처로 접근하는 로컬 테스트에는 `ICARE_WEB_ORIGIN`에
`http://localhost:3000`처럼 정확한 출처 하나를 설정합니다. 기본값은 비어
있으며 브라우저의 교차 출처 접근을 허용하지 않습니다. 인증은 별도로 필요합니다.
데이터베이스 경로는 `ICARE_DB_PATH`로 설정할 수 있습니다.
데모 세션은 기본적으로 꺼져 있으며 폐쇄된 테스트 환경에서만
`ICARE_DEMO_ENABLED=true`와 `ICARE_DEMO_ACCESS_CODE`를 함께 설정합니다.
Android 부모 계정의 Supabase 로그인에는 Android 앱과 동일한 프로젝트의
`ICARE_SUPABASE_URL`과 `ICARE_SUPABASE_PUBLISHABLE_KEY`를 지정합니다.
임시 PASS 결제를 사용할 환경에서는 `ICARE_SIMULATED_BILLING=true`를 설정합니다.
부모 계정의 이용권과 혜택은 서버에 저장되며 청구 금액은 0원입니다.
기본 리포트는 규칙 기반입니다. 로컬 개발 중에는
[`ICARE_AI_PROVIDER=codex`](#로컬-codex-연동)로 보호자에게 보여 줄 질문을 Codex로 생성할 수 있습니다.
Android에서 수집한 앱 이름과 OS 분류를 가족의 사용 기록과 리포트에 표시합니다.
별도의 고정 앱 목록은 없으며, `categorySource`는 `android_os` 또는
`unavailable`입니다. OS가 분류하지 못한 앱은 기타로 표시하고, 이름을 확인하지
못하면 분류별로 합산합니다. 앱의 분류는 OS가 제공하는 넓은 분류이며 앱 안에서
본 영상이나 게임 내 콘텐츠, 실제 관심사까지 알려주지 않습니다. 앱 이름 및
식별자는 모델 입력에 전달하지 않습니다. 관심사 순위와 점수는 서버가 계산합니다.
사용량 항목의 `id`는 자녀와 데이터 출처별로 서로 다른 날짜·앱 항목을
구분해야 합니다. 같은 날짜·앱의 스냅샷을 갱신할 때는 기존 `id`를
다시 사용할 수 있으며, 다른 항목과 충돌하면 서버가 `409`를 반환합니다.
설정 이름은 저장소 루트의 `.env.example`을 참고하세요. 이 파일은 자동으로
읽지 않으므로 실행 환경에서 변수를 직접 설정해야 합니다.

## Fly.io 테스트 서버

테스트 API는 `https://gentle-aurora-518.fly.dev`에서 제공하며 상태는
`GET /health`로 확인합니다. Fly.io 앱 이름은 `gentle-aurora-518`, 리전은
도쿄(`nrt`)입니다. 단일 256MB 인스턴스가 실행되고 `icare_data` 볼륨의
`/data/icare.sqlite3`에 데이터가 저장됩니다. 볼륨은 별도로 백업해야 하며,
단일 인스턴스 구성은 배포 중 중단될 수 있습니다.

서버를 배포하려면 `server` 디렉터리에서 Fly.io CLI로 로그인한 뒤 다음을
실행합니다. `fly.toml`의 앱과 볼륨은 이미 생성된 Fly.io 리소스를 가리킵니다.

```powershell
flyctl deploy --remote-only --ha=false
flyctl status --app gentle-aurora-518
```

부모 Android 로그인은 앱에 설정된 Supabase 프로젝트
`https://huwyumreafiiovbhzjhs.supabase.co`를 사용합니다. 서버의
`ICARE_SUPABASE_URL`과 `ICARE_SUPABASE_PUBLISHABLE_KEY`를 동일 프로젝트의
URL과 publishable key로 설정해야 합니다. publishable key는 앱의
`app/lib/main.dart`에서 확인할 수 있으며, 관리용 키나 계정 비밀번호, Fly.io
토큰은 저장소에 기록하지 않습니다. 설정은 다음처럼 환경 변수에 값을 준비해
Fly.io에 전달합니다.

```powershell
flyctl secrets set "ICARE_SUPABASE_URL=$env:ICARE_SUPABASE_URL" "ICARE_SUPABASE_PUBLISHABLE_KEY=$env:ICARE_SUPABASE_PUBLISHABLE_KEY" --app gentle-aurora-518
```

Android 릴리스 앱은 서버 주소를 빌드 시 지정합니다. 이미 설치된 앱의 주소는
자동으로 바뀌지 않습니다.

```powershell
flutter build apk --release --dart-define=ICARE_API_BASE_URL=https://gentle-aurora-518.fly.dev
```

위 Flutter 명령은 `app` 디렉터리에서 실행합니다. 서버는 상시 실행으로 설정되어
있으며, Fly.io 사용량과 무료 한도 초과 시 과금 조건은 계정에서 확인합니다.
이 배포는 제한된 테스트 환경용입니다.

Android 보호자 회원가입을 제공하려면 저장소의 `supabase/migrations`를
Supabase 프로젝트에 적용합니다. Supabase에서 이메일 가입과 이메일 확인을
활성화하고, 허용된 리디렉션 주소에 `kr.icare.icare-home://auth-confirmed`를
추가합니다. 기본 SMTP는 프로젝트 팀 계정으로만 인증 메일을 보냅니다.
다른 보호자의 이메일 주소로 발송하려면 [사용자 지정 SMTP](https://supabase.com/docs/guides/auth/auth-smtp)를 연결합니다.

### 앱 분류 후속 로드맵

현재 Android OS 분류를 기준으로 제공하며, 다음 항목은 아직 구현하거나
검증하지 않았습니다.

- 실제 Android 기기와 다양한 앱을 대상으로 분류 가능 범위와 정확도를
  측정하고, OS 분류가 없는 사례를 확인합니다.
- [F-Droid 공개 카탈로그](https://f-droid.org/en/docs/All_our_APIs/) 등
  외부 데이터로 분류를 보완하는 방안을 검토합니다. 각 출처의 대상 범위와
  사용 조건, 갱신 주기, 저장 및 캐시 정책을 함께 확인합니다.
- 외부 자료를 적용할 때 출처와 불확실성을 표시하고 분류가 불가능한 앱을
  알 수 없음으로 유지합니다. 자녀별 설치 앱이나 사용 기록을 외부 서비스에
  조회용으로 전송하지 않는 방식을 우선 검토합니다.

예를 들어 PowerShell의 폐쇄된 로컬 테스트 환경에서는 다음과 같이 실행합니다.

```powershell
$env:ICARE_DEMO_ENABLED = 'true'
$env:ICARE_DEMO_ACCESS_CODE = '<로컬 테스트 전용 코드>'
go run ./cmd/server
```

## 로컬 Codex 연동

서버를 실행하는 macOS 계정에서 Codex CLI를 설치하고 ChatGPT로 로그인합니다.
기존 로그인이 있다면 `codex login status`로 확인합니다. 로그인할 때는
`codex login`의 ChatGPT 로그인 흐름을 사용합니다. 토큰은 Codex가 관리합니다.
[Codex 인증 안내](https://learn.chatgpt.com/docs/auth)

저장소 루트에서 관리자 웹, 부모 앱과 Go API를 함께 실행합니다.

```sh
ICARE_AI_PROVIDER=codex ./tool/run_admin.sh --local
```

Go API만 띄울 때는 `server`에서 `ICARE_AI_PROVIDER=codex go run ./cmd/server`를 실행합니다.
Codex가 PATH에 없다면 `ICARE_CODEX_BIN`에 실행 파일 경로를 지정합니다.
이 모드는 루프백에서 제공하며, 관리자 실행 스크립트에서는 `--local`과 `--demo`에서 사용할 수 있습니다.

Codex 모드의 기본 모델은 `gpt-6.2-sol`입니다. `ICARE_CODEX_MODEL`로 모델을
바꿀 수 있습니다. 짧은 질문을 생성하는 `gpt-6.2-sol`, `gpt-6-luna`와
`gpt-6.2-astra`에는 `low` 추론 수준을 적용합니다. 그 외 모델은 Codex
CLI의 기본 추론 설정을 따릅니다.

Codex는 서비스가 정의한 고정 주제 목록으로 한국어 질문을 만듭니다.
서버는 생성한 질문 목록을 실행 중에 재사용하며, 관심사에 맞는 질문을 골라
새 리포트나 갱신된 리포트의 ‘오늘 건넬 질문’에 표시합니다. 질문 생성에
실패하면 같은 기간의 기존 리포트를 이전 결과로 표시하거나 규칙 기반 질문을
제공합니다. 다음 질문 생성은 최소 30초 후 요청할 수 있습니다.
가족과 기기 식별자, 사용 기록은 아이케어 앱과 서버에서 처리합니다. 관심사
순위, 관측 범위, 이용 기록 요약도 아이케어에서 계산합니다.

### 기능별 모델 선택

| 아이케어에서 하는 일 | 실행 방식 | 선택 근거 |
|---|---|---|
| 앱 이용시간 집계와 날짜별 요약 | Android와 Go의 집계, Flutter의 날짜별 표시 | 같은 입력은 같은 합계를 만들어야 합니다. 수집 범위가 부분적이면 관측된 양만 표시합니다. |
| 관심사 순위, 생활 패턴 비교, 근거 연결 | Go의 규칙과 저장된 관측 값 | 점수와 비교 조건을 설명할 수 있고, 관측이 부족하면 판단을 보류합니다. |
| 부모가 건넬 한국어 질문 만들기 | GPT-6.2 Sol `low` | 일곱 가지 공개 주제에 짧은 질문을 만들어 서버가 재사용합니다. 서버가 실제 기록을 바탕으로 표시할 질문과 근거를 고릅니다. |
| 가족 관계, 수집 동의와 리포트 접근 판단 | Go의 세션·동의 검증 | 저장된 권한과 상태에 따라 일관되게 판단합니다. |

#### 질문 생성 모델 비교

2026-11-29에 같은 ChatGPT 로그인, 표준 속도, `low`, 일곱 주제와 JSON 스키마를 사용해 모델당 두 번씩 생성했습니다. 시간에는 Codex 로그인 상태 확인과 새 CLI 프로세스 실행이 포함됩니다. 모든 모델이 두 번 모두 출력 형식 검사를 통과했습니다. 질문은 한국어 표현, 열린 답변, 주제 적합성, 관측하지 않은 행동이나 감정을 전제하는지로 검토했습니다.

| 모델 | 최초 생성 시간 | CLI 입력 / 출력 토큰 | 관찰과 적용 |
|---|---:|---:|---|
| GPT-6.2 Sol | 6.46–7.20초 | 13,030 / 127–153 | 두 실행에서 공개 주제를 응답에 반영한 열린 질문을 생성했습니다. 현재 Codex와 같은 모델로 기본 설정에 사용합니다. |
| GPT-6 Luna | 5.78–5.97초 | 10,916 / 121 | 이 비교에서 가장 빨랐습니다. 예·아니요로 답할 수 있는 질문과 주제가 흐려진 교육 질문이 한 번씩 나왔습니다. 초기 생성 빈도가 높고 대상 질문을 점검할 수 있을 때 비용 우선 후보입니다. |
| GPT-6.2 Astra | 7.47–8.40초 | 12,979 / 134–161 | 구체적인 가정형 질문을 만들었고 일부 문장이 길었습니다. 짧은 대화 카드에서는 기본 모델을 바꿀 만큼 일관된 품질 차이를 확인하지 못했습니다. |

두 번씩 실행한 탐색 비교입니다. Codex의 표준 크레딧 단가로 이번 평균 토큰을 환산하면 질문 목록 한 번에 Sol 약 0.69, Luna 약 0.03, Astra 약 2.74크레딧입니다. 크레딧 적용 여부와 실제 사용량은 계정의 플랜에 따릅니다. 서버가 목록을 재사용하면 이후 리포트의 모델 호출은 0회입니다. 실제 Go 요청에선 Sol로 첫 리포트를 약 7.5초에 생성했고, 같은 프로세스에서 다른 가족의 리포트는 약 2ms에 만들었습니다. 생성 실패를 주입한 두 가족 검증에서는 30초 안의 CLI 실행이 2회에서 1회로 줄었습니다. [Codex 크레딧 단가](https://learn.chatgpt.com/docs/pricing) · [OpenAI 모델 선택 안내](https://learn.chatgpt.com/docs/model-selection)

## P0 API

`GET /health`와 테스트용 세션 발급을 제외한 요청은
`Authorization: Bearer <token>` 헤더가 필요합니다. 자녀 사용량과 리포트는
같은 가족의 부모와 활성 `usage` 동의가 있는 경우에만 조회할 수 있습니다.

| 메서드와 경로 | 용도 |
|---|---|
| `POST /v1/sessions/demo` | 제한된 테스트 환경에서 `role`, `demo_access_code`로 세션 발급 |
| `POST /v1/sessions/child` | Android 자녀 기기가 부모 초대 코드와 동의를 제출해 연결합니다. 연결된 기기는 저장된 `device_credential`로 세션을 갱신합니다. |
| `POST /v1/families` | 부모의 가족 생성 |
| `POST /v1/families/{familyID}/invites` | 10분간 유효한 일회용 초대 발급 |
| `POST /v1/families/join` | 자녀가 `code`, `consentVersion`, `scopes`로 가입 |
| `GET /v1/me` | 현재 역할, 가족, 부모에게 연결된 자녀 ID, 동의 및 기능 요약 조회. `serverTimeUtcMs`는 응답 시점의 서버 UTC Unix 타임스탬프(밀리초) |
| `PUT /v1/me/consent` | 자녀의 `version`, `scopes`, `enabled` 변경 |
| `POST /v1/activity/batches` | 자녀 사용량 스냅샷 업로드 및 리포트 갱신 예약 |
| `GET /v1/children/{childID}/usage` | `from`, `to`, `source`로 날짜별 사용량 조회 |
| `PUT /v1/children/{childID}/usage-goals` | 사용 목표 저장; 응답의 `enforced`는 항상 `false` |
| `GET /v1/children/{childID}/usage-goals` | 같은 가족의 부모가 활성 동의 아래 저장된 목표 조회 |
| `PUT /v1/children/{childID}/app-policies` | 부모가 관측된 앱의 `allow`, `block`, `limit` 정책 저장 |
| `GET /v1/children/{childID}/app-policies` | 부모의 자녀별 앱 정책 조회 |
| `GET /v1/me/app-policies` | 활성 동의가 있는 자녀가 자신의 앱 정책 조회 |
| `POST /v1/children/{childID}/reports` | `source`와 `period`의 `from`, `to`로 최대 7일 리포트 요청 |
| `GET /v1/children/{childID}/reports/latest` | `source`별 최신 리포트 및 갱신 상태 조회 |
| `GET /v1/posts`, `GET /v1/posts/{postID}` | 게시글 목록 및 상세 조회. `source=live` 또는 `synthetic`을 지정하면 목록·본문·댓글을 해당 출처로 제한한다. 생략하면 기존 전체 출처를 조회한다. |
| `DELETE /v1/me/activity-data` | 자녀 수집 동의 철회 및 저장된 사용량·리포트 삭제 |

`PUT /v1/me/consent`의 철회 요청(`enabled: false`)에는 선택적으로
`Idempotency-Key` 헤더를 지정할 수 있습니다. 키는 최대 128자의 영문, 숫자,
`-`, `_`, `.`, `:`로 구성하며 재시도할 때 같은 키와 본문을 사용합니다.
같은 자녀의 처리된 요청을 재전송하면 동의 상태를 다시 변경하지 않고 원래 철회
결과인 `activeScopes: []`와 `duplicate: true`를 반환합니다. 이 값은 현재 동의
상태가 아닙니다. 같은 키로 다른 본문을 보내면 `409`를 반환합니다. 처음 도착한
철회는 처리 시점의 동의를 변경하므로, 키만으로 아직 처리되지 않은 오래된 요청의
순서를 판단할 수는 없습니다. 헤더 없는 기존 요청은 이전과 같이 동작합니다.

사용량 배치는 `batchId`, `deviceId`, `source`, `consentVersion`, `period`,
`usage`를 포함합니다. `period`는 시간대가 포함된 RFC 3339 `from`·`to`와
IANA `timeZone`을 사용합니다. 사용량 행의 `localDate`는 해당 시간대의
`YYYY-MM-DD` 날짜이며, 수집 기간은 시작 시각을 포함하고 종료 시각을
포함하지 않습니다. Android 앱은 `serverTimeUtcMs`를 사용해 서버와 기기의
시계 차이를 보정합니다. 서버는 미래에 끝나는 수집 기간을 거부합니다.
`durationMs`와 선택적인 `nightDurationMs`는
밀리초입니다. `sessionCount`는 관측할 수 없으면 `null`로 보냅니다.
`timeBands`를 보낼 때는 `morning`, `afternoon`, `evening`, `night` 키만
사용하며, 값의 합은 `durationMs`와 같아야 합니다. 값이 0인 시간대는 생략할 수 있습니다.
각 행의 사용시간은 해당 날짜와 수집 기간이 겹치는 시간을 초과할 수 없습니다.
배치의 최대 기간은 7일, 최대 행 수는 500, 요청 크기는 128 KiB입니다.
같은 자녀의 동일 `batchId`와 내용은 중복으로 처리하고, 같은 ID에 다른
내용을 보내면 `409`를 반환합니다. `live`와 `synthetic`은 별도로 보관합니다.
동일 날짜·앱의 스냅샷은 배치의 수집 종료 시각이 더 오래된 데이터로
덮어쓰지 않습니다. 종료 시각이 같으면 나중에 도착한 스냅샷을 사용합니다.

리포트의 `status`와 `modelStatus`, `stale`, `refreshStatus`를 함께 확인합니다.
갱신 중인 이전 리포트는 `stale`로 표시합니다. 충분한 기준 기간이나 관측 항목이 없으면 상황을
`insufficient_baseline`으로 표시합니다. 같은 시각까지의 비교에는 사용량 행마다
선택적인 `comparison` 객체를 보냅니다. 이 객체는 현지 시각 `until` (`HH:MM`)과
그날 자정부터 해당 시각까지의 `durationMs`, `nightDurationMs`, `timeBands`를
담습니다. 해당 구간은 배치의 수집 기간에 포함되어야 합니다. 비교 대상일과 이전
7일의 모든 행이 같은 시각과 시간대여야 비교합니다. 부분 관측 또는 추정 기록을
비교한 경우 결과의 `situation.observation`은 `partial`이며 메시지에 관측 누락
가능성을 표시합니다. Android의 이벤트 보관 범위가 확인되지 않으므로 이 결과는
실제 행동 변화를 확정하지 않습니다. 해당 값이 없으면 완전 관측된 하루 전체
일별 값으로 비교하고, 둘 다 불충분하면 판단을 보류합니다.
하루 전체를 비교할 때도 대상 기간의 시간대가 일치해야 합니다.
같은 시각 비교가 불가능해도 서버에 이전 8일의 하루 단위 관측이 있으면
어제와 그 이전 7일을 비교합니다. 이때 `comparisonDate`는 비교한 날짜이며,
부분 관측 결과는 실제 변화와 다를 수 있습니다. 어느 날짜의 기록이 없거나
조회 범위가 하루 전체에 미치지 않으면 비교하지 않습니다.
규칙 기반 리포트는 관측된 관심사가 있으면 해당 근거에 연결된 일반적인 대화
제안을 제공합니다.

사용량 업로드 시 리포트 갱신 작업을 등록하며, 서버 재시작 시 대기 중인 작업을
다시 처리합니다. 늦게 도착한 과거 기록이 기존 리포트 기간에 영향을 주면
최신 기간을 유지한 채 다시 계산합니다. 인증과 앱 연동은 해커톤의 제한된
테스트 환경을 대상으로 합니다. 검증에는 합성 데이터나 동의한 성인의 테스트
단말을 사용합니다.

### 주간·월간 확장 리포트

부모는 `GET /v1/children/{childID}/reports/extended?source=live&period=weekly&end=2026-11-29`로 확장 분석을 조회합니다. `source`는 `live` 또는 `synthetic`, `period`는 `weekly` 또는 `monthly`, `end`는 자녀의 현지 날짜 `YYYY-MM-DD`입니다. 주간은 종료일 포함 7일, 월간은 종료일 포함 30일입니다. BLUE 이상은 주간, GOLD는 월간을 이용할 수 있으며 연결된 자녀의 활성 사용량 수집 동의가 필요합니다.

`coverage`는 관측된 날짜 수와 전체 기간, `complete`·`partial`·`unavailable` 품질을 표시합니다. `observedDurationMs`와 `topics`는 관측된 데이터만 집계합니다. 가족 리포트에는 수집된 앱 이름을 사용하며, 이름이 없으면 분류로 묶습니다. `days`, `categories`와 월간 `weeklyBuckets`에는 날짜별·분류별 관측과 구간별 합계가 들어갑니다. 주제별 일별 기록, 세션 수, 근거와 상대 점수도 반환합니다. `comparison`은 두 기간의 모든 날짜가 완전히 관측되고 시간대가 같을 때만 제공하며, 그렇지 않으면 `null`입니다. 현재 날짜는 비교에서 제외합니다. 기록이 없는 날을 0으로 간주하지 않습니다. 이 응답은 기존 최신 리포트 캐시를 변경하지 않습니다.

GOLD 부모는 `GET /v1/reports/multi-child?source=live&period=weekly&end=2026-11-29`로 같은 가족에서 수집에 동의한 자녀별 관측과 둘 이상의 자녀에게 나타난 공통 분류 및 가족 활동을 확인할 수 있습니다. 동의를 철회한 자녀는 결과에 포함하지 않습니다. 확장 리포트의 `recommendations`는 관측 근거를 첨부한 규칙 기반 대화·활동·탐색 제안이며, 앱 안 콘텐츠나 자녀의 심리를 추론하지 않습니다.
