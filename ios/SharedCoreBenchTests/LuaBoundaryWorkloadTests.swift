import Testing
@testable import SharedCoreBench

struct LuaBoundaryWorkloadTests {
    private let workload = LuaBoundaryWorkload(size: 20)

    @Test func noOpCallsAreMadeSizeTimes() {
        #expect(workload.noOpCalls() == 20)
    }

    @Test func aStringOfSizeBytesComesBackUnchanged() {
        #expect(workload.stringRoundTrip() == "xxxxxxxxxxxxxxxxxxxx")
    }

    @Test func theCoreReceivesEveryByteSent() {
        #expect(workload.bytesIn() == 20)
    }

    @Test func sizeRecordsComeBack() {
        #expect(workload.records() == 20)
    }

    @Test func theCoreCallsBackSizeTimes() {
        #expect(workload.callbacks() == 20)
    }
}
