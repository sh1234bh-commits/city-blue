# CITY BLUE v0.0.2
기존 SQL 구축 완료를 전제로 하는 온라인 프로토타입.
1. GitHub 저장소 루트에 index.html, app.js, config.js 업로드.
2. Settings > Pages > Deploy from a branch > main / (root) > Save.
3. Supabase Authentication > URL Configuration에서 배포 주소를 Site URL 및 Redirect URLs에 설정.
4. 배포 주소에서 회원가입 및 이메일 인증 후 로그인. 별도 계정으로 초대 코드 참가 테스트.
공개용 키만 포함. 비밀번호나 서비스 역할 키를 업로드하지 말 것. 채팅은 참가자에게 저장 및 공유되므로 개인정보를 입력하지 말 것.
실시간 구독 및 10초 갱신 보조 기능. 참가자 목록은 접속 중인 사람 목록이 아니라 등록된 멤버 목록. 로비 복귀는 탈퇴가 아님. 최근 채팅 200개 표시. 실제 서버 연동 테스트 미실시.

## v0.0.3
기존 SQL 업데이트 적용 후 사용. 캐릭터 생성, 수정, 등록 및 교체 승인, 복귀 지원. 이미지, 특성, NPC, HP/SP 수정은 미구현. 실제 서버 테스트 필요.

v0.0.4: 기존 v0.0.4 SQL 적용 후 파일 전체를 GitHub Pages에 업로드. dice.js 포함. CDN WebGL/물리 엔진 로딩 실패 시 텍스트 결과 표시. 3D 모델은 초기 시제품이며 숫자는 별도 라벨, 충돌은 구형 근사, D10/D100 외형은 임시. 동시 결과는 로그에 모두 기록하고 최신 한 건만 연출. 브라우저 및 실제 Supabase 테스트 필요.
