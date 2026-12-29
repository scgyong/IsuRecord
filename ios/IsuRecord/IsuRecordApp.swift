import SwiftUI

@main
struct IsuRecordApp: App {
    var body: some Scene {
        WindowGroup {
            RecordView()
        }
    }
}

#Preview("IsuRecord 시작 화면") {
    RecordView(client: nil)
}
