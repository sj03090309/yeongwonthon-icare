# 영원톤 - '아이케어'

부모 앱은 로컬 API에서 연결된 자녀의 최신 관심사 리포트와 최근 7일 이용 기록을 읽습니다. 관심사를 눌러 근거를 펼치고 아래 카드에서 대화 질문을 읽습니다. 커뮤니티에서는 게시글을 전체 화면으로 읽을 수 있습니다.

[부모 앱 실행 방법](app/README.md) · [부모 화면 결정 기록](https://github.com/coding-pelican/yeongwonthon-icare-docs/blob/ff67abf73542de684e8c1fdd6a442a43222200eb/docs/02_Product_Requirements.md#부모-android-화면-결정-기록) · [초기 세 시안 비교](demo/parent-home/comparison.png)

로컬 개발에서는 ChatGPT에 로그인한 Codex CLI로 부모 홈의 대화 질문을 생성할 수 있습니다. 관심사 순위와 관측 범위, 이용 기록 요약은 아이케어에서 계산합니다. [Codex 실행 방법](server/README.md#로컬-codex-연동)

## 관리자 웹

Flutter Web과 Dart 서버로 운영 현황, 회원 상태, 커뮤니티 신고를 관리합니다. 로컬 데이터로 확인하려면 저장소 루트에서 `./tool/run_admin.sh`를 실행하고 [관리자 콘솔](http://127.0.0.1:8811/)을 여세요. 같은 서버에서 [부모 앱](http://127.0.0.1:8811/app/)도 열 수 있습니다. [운영 실행 및 Android 연동 방법](admin_server/README.md)

팀 통합 절차는 문서 서브모듈을 초기화한 뒤 [통합 안내](docs/docs/05_Integration_Guide.md)에서 확인할 수 있습니다.
