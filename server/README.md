# 백엔드 (개발 중)

Go `net/http`와 SQLite를 사용합니다. `server` 디렉터리에서 실행합니다.

```powershell
go test ./...
go run ./cmd/server
```

기본 주소는 `127.0.0.1:8000`이며 `GET /health`로 상태를 확인합니다.
다른 기기에서 접근하려면 `ICARE_LISTEN_ADDR`을 명시적으로 설정하고 안전한
테스트 네트워크 및 HTTPS 종단을 사용합니다.
데이터베이스 경로는 `ICARE_DB_PATH`로 설정할 수 있습니다.
데모 세션은 기본적으로 꺼져 있으며 폐쇄된 테스트 환경에서만
`ICARE_DEMO_ENABLED=true`와 `ICARE_DEMO_ACCESS_CODE`를 함께 설정합니다.
Gemini를 사용하려면 서버 환경에 `GEMINI_API_KEY`와 `GEMINI_MODEL`을
함께 설정합니다. 키가 없으면 규칙 기반 리포트를 사용합니다.
설정 이름은 저장소 루트의 `.env.example`을 참고하세요. 이 파일은 자동으로
읽지 않으므로 실행 환경에서 변수를 직접 설정해야 합니다.

사용량 업로드 시 리포트 갱신 작업을 등록하며, 서버 재시작 시 대기 중인 작업을
다시 처리합니다. 인증은 해커톤의 제한된 테스트 환경용이고 실제 Gemini 호출과
클라이언트 통합 검증은 아직 완료되지 않았습니다. 공개 서비스나 실사용 데이터에
사용하지 마세요.
