# IsuRecord

이수마장의 4인 마작 대국을 기록하는 iOS·Android 앱이다. 등록은 네이티브 화면에서 하고, 기록 조회·수정·삭제는 홈 버튼으로 여는 Mavely WebView에서 한다.

- 네 카드에서 작사, 점수, 별, 후원, 역만을 입력한다. 점수는 키패드, 세 자리 휠, 음성 또는 카메라로 입력할 수 있다.
- 네 점수와 공탁금의 합이 100,000점이어야 하며 네 점수가 모두 25,000점이면 등록할 수 없다. 기본 모드는 가상등록이다. 실제등록은 설정에서 선택한다.
- 실제 등록 응답으로 받은 대국 ID와 작성 토큰은 기기에 저장하고 Mavely WebView에 전달한다. 앱 자체의 수정·삭제 화면은 계획에 있다.

iOS는 [Xcode 프로젝트](ios/IsuRecord.xcodeproj), Android는 [Gradle 프로젝트](android)를 사용한다. 두 플랫폼 모두 카메라 OCR과 음성 인식을 기기에서 처리한다.

## 문서

- [점수 스캔 구현과 OCR 보정 계획](docs/plans/README.md)
- [화면 구성과 입력 흐름](docs/plans/screens.md)
- [Mavely 연동과 API](docs/plans/mavely.md)
- [음성 인식과 후보 정렬](docs/plans/speech-recognition.md)
