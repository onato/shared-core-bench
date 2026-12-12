import Testing
@testable import SharedCoreBench

struct RustBoundaryWorkloadTests {
    private let workload = RustBoundaryWorkload(size: 3)

    @Test func noOpCallsAreMadeSizeTimes() {
        #expect(workload.noOpCalls() == 3)
    }

    @Test func aStringOfSizeBytesComesBackUnchanged() {
        #expect(workload.stringRoundTrip() == "xxx")
    }

    @Test func theCoreReceivesEveryByteSent() {
        #expect(workload.bytesIn() == 3)
    }

    @Test func sizeRecordsComeBack() {
        #expect(workload.records() == 3)
    }

    @Test func theCoreCallsBackSizeTimes() {
        #expect(workload.callbacks() == 3)
    }
}
