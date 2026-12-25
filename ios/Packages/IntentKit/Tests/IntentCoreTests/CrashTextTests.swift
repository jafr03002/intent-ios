import Testing
@testable import IntentCore

@Suite("Crash report text")
struct CrashTextTests {
    @Test func swiftRuntimeWordingIsKept() {
        #expect(CrashText.safe("Swift/ContiguousArrayBuffer.swift:600: Fatal error: Index out of range") == "Index out of range")
        #expect(CrashText.safe("Fatal error: Unexpectedly found nil while unwrapping an Optional value: file Intent/LogModel.swift, line 40")
            == "Unexpectedly found nil while unwrapping an Optional value")
    }

    @Test func systemCodesAreKept() {
        #expect(CrashText.safe("EXC_BAD_ACCESS (code=1): KERN_INVALID_ADDRESS at 0x10") == "EXC_BAD_ACCESS · KERN_INVALID_ADDRESS")
        #expect(CrashText.safe("Signal 6, SIGABRT") == "SIGABRT")
    }

    @Test func metricKitSummariesAreKept() {
        for text in ["MXHangDiagnostic hangDuration:2.5 sec", "MXHangDiagnostic hangDuration:2,5\u{00A0}sek",
                     "MXCPUException totalCPUTime:80 sec totalSampledTime:120 sec"] {
            #expect(CrashText.safe(text) == text)
        }
    }

    @Test func userTextNeverPasses() {
        #expect(CrashText.safe("Fatal error: no exercise called my knee hurts since the birth") == CrashText.withheld)
        #expect(CrashText.safe("Duplicate values for key: 'postpartum walk'") == "Duplicate values for key")
        #expect(CrashText.safe("MXHangDiagnostic hangDuration:2.5 sec eating disorder") == CrashText.withheld)
        #expect(CrashText.safe("-[__NSCFString foo]: unrecognized selector sent to instance 'torn meniscus'")
            == "unrecognized selector sent to instance")
        #expect(CrashText.safe(nil) == CrashText.withheld)
    }

    @Test func typesMustLookLikeAClassName() {
        #expect(CrashText.safeType("NSInvalidArgumentException") == "NSInvalidArgumentException")
        #expect(CrashText.safeType("MXHangDiagnostic") == "MXHangDiagnostic")
        #expect(CrashText.safeType("my back hurts") == "Error")
        #expect(CrashText.safeType(nil) == "Error")
    }
}
