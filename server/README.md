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
Gemini를 사용하려면 서버 환경에 `GEMINI_API_KEY`와 `GEMINI_MODEL`을
함께 설정합니다. 키가 없으면 규칙 기반 리포트를 사용합니다.
모델에는 익명 근거와 허용된 주제만 전달합니다. 현재 구체적인 앱 주제 목록은
Minecraft만 포함하며, 확인되지 않은 앱은 일반 분류로 처리합니다.
비교 가능한 기준 기간이 있을 때는 전체·야간 이용시간의 비교 대상 값과
이전 7일 평균도 익명 집계로 전달합니다. 기준이 부족하면 이 비교값을 보내지 않습니다.
같은 일반 분류에 속하는 앱은 하나의 관심사로 집계합니다. 관심사 순위와
점수는 서버가 계산하며, 모델은 근거가 확인된 항목의 설명을 보강합니다.
사용량 항목의 `id`는 자녀와 데이터 출처별로 서로 다른 날짜·앱 항목을
구분해야 합니다. 같은 날짜·앱의 스냅샷을 갱신할 때는 기존 `id`를
다시 사용할 수 있으며, 다른 항목과 충돌하면 서버가 `409`를 반환합니다.
설정 이름은 저장소 루트의 `.env.example`을 참고하세요. 이 파일은 자동으로
읽지 않으므로 실행 환경에서 변수를 직접 설정해야 합니다.

예를 들어 PowerShell의 폐쇄된 로컬 테스트 환경에서는 다음과 같이 실행합니다.

```powershell
$env:ICARE_DEMO_ENABLED = 'true'
$env:ICARE_DEMO_ACCESS_CODE = '<로컬 테스트 전용 코드>'
go run ./cmd/server
```

## P0 API

`GET /health`와 테스트용 세션 발급을 제외한 요청은
`Authorization: Bearer <token>` 헤더가 필요합니다. 자녀 사용량과 리포트는
같은 가족의 부모와 활성 `usage` 동의가 있는 경우에만 조회할 수 있습니다.

| 메서드와 경로 | 용도 |
|---|---|
| `POST /v1/sessions/demo` | 제한된 테스트 환경에서 `role`, `demo_access_code`로 세션 발급 |
| `POST /v1/families` | 부모의 가족 생성 |
| `POST /v1/families/{familyID}/invites` | 10분간 유효한 일회용 초대 발급 |
| `POST /v1/families/join` | 자녀가 `code`, `consentVersion`, `scopes`로 가입 |
| `GET /v1/me` | 현재 역할, 가족, 부모에게 연결된 자녀 ID, 동의 및 기능 요약 조회 |
| `PUT /v1/me/consent` | 자녀의 `version`, `scopes`, `enabled` 변경 |
| `POST /v1/activity/batches` | 자녀 사용량 스냅샷 업로드 및 리포트 갱신 예약 |
| `GET /v1/children/{childID}/usage` | `from`, `to`, `source`로 날짜별 사용량 조회 |
| `PUT /v1/children/{childID}/usage-goals` | 사용 목표 저장; 응답의 `enforced`는 항상 `false` |
| `GET /v1/children/{childID}/usage-goals` | 같은 가족의 부모가 활성 동의 아래 저장된 목표 조회 |
| `POST /v1/children/{childID}/reports` | `source`와 `period`의 `from`, `to`로 최대 7일 리포트 요청 |
| `GET /v1/children/{childID}/reports/latest` | `source`별 최신 리포트 및 갱신 상태 조회 |
| `GET /v1/posts`, `GET /v1/posts/{postID}` | 합성 게시글 목록 및 상세 조회 |
| `DELETE /v1/me/activity-data` | 자녀 수집 동의 철회 및 저장된 사용량·리포트 삭제 |

사용량 배치는 `batchId`, `deviceId`, `source`, `consentVersion`, `period`,
`usage`를 포함합니다. `period`는 시간대가 포함된 RFC 3339 `from`·`to`와
IANA `timeZone`을 사용합니다. 사용량 행의 `localDate`는 해당 시간대의
`YYYY-MM-DD` 날짜이며, 수집 기간은 시작 시각을 포함하고 종료 시각을
포함하지 않습니다. `durationMs`와 선택적인 `nightDurationMs`는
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
모델 오류나 호출 제한 시 규칙 기반 결과 또는 이전 리포트를 반환할 수 있으며, 이전 결과는
`stale`로 표시합니다. 충분한 기준 기간이나 관측 항목이 없으면 상황을
`insufficient_baseline`으로 표시합니다. 같은 시각까지의 비교에는 사용량 행마다
선택적인 `comparison` 객체를 보냅니다. 이 객체는 현지 시각 `until` (`HH:MM`)과
그날 자정부터 해당 시각까지의 `durationMs`, `nightDurationMs`, `timeBands`를
담습니다. 해당 구간은 배치의 수집 기간에 포함되어야 합니다. 비교 대상일과 이전
7일의 모든 행이 같은 시각과 시간대로 완전 관측되어야 비교합니다. 해당 값이
없으면 하루 전체를 관측한 일별 값으로 비교하고, 둘 다 불충분하면 판단을 보류합니다.
하루 전체를 비교할 때도 대상 기간의 시간대가 일치해야 합니다.
규칙 기반 리포트는 관측된 관심사가 있으면 해당 근거에 연결된 일반적인 대화
제안을 제공합니다. 모델의 제안에 유효한 근거가 없으면 이 제안을 유지합니다.

사용량 업로드 시 리포트 갱신 작업을 등록하며, 서버 재시작 시 대기 중인 작업을
다시 처리합니다. 늦게 도착한 과거 기록이 기존 리포트 기간에 영향을 주면
최신 기간을 유지한 채 다시 계산합니다. 인증은 해커톤의 제한된 테스트 환경용이고 실제 Gemini 호출과
클라이언트 통합 검증은 아직 완료되지 않았습니다. 공개 서비스나 실사용 데이터에
사용하지 마세요.
