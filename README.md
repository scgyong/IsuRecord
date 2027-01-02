# IsuRecord

이수마장의 4인 마작 대국을 기록하는 iOS·Android 앱이다. 등록은 네이티브 화면에서 하고, 전체 기록은 홈 버튼으로 여는 Mavely WebView에서 조회한다. 이 기기로 최근에 등록한 대국은 연필 버튼에서 수정·삭제할 수 있다.

- 네 카드에서 작사, 점수, 별, 후원, 역만을 입력한다. 점수는 키패드, 세 자리 휠, 음성 또는 카메라로 입력할 수 있다.
- 네 점수와 공탁금의 합이 100,000점이어야 하며 네 점수가 모두 25,000점이면 등록할 수 없다. 기본 모드는 가상등록이다. 실제등록은 설정에서 선택한다.
- 실제 등록 응답으로 받은 대국 ID와 작성 토큰은 기기에 저장하고 Mavely WebView에 전달한다. 네이티브 수정·삭제에도 같은 대국 ID와 작성 토큰을 사용한다.

iOS는 [Xcode 프로젝트](ios/IsuRecord.xcodeproj), Android는 [Gradle 프로젝트](android)를 사용한다. 두 플랫폼 모두 카메라 OCR과 음성 인식을 기기에서 처리한다.

## 문서

- [0.4.1 변경 사항과 테스트 결과](docs/releases/0.4.1.md)
- [0.4.0 변경 사항과 테스트 결과](docs/releases/0.4.0.md)
- [점수 스캔 구현과 OCR 보정 계획](docs/plans/README.md)
- [화면 구성과 입력 흐름](docs/plans/screens.md)
- [Mavely 연동과 API](docs/plans/mavely.md)
- [음성 인식과 후보 정렬](docs/plans/speech-recognition.md)
