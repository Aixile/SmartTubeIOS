import SmartTubeIOSCore
import Testing

@testable import SmartTubeIOS

@Suite("Player controls auto-hide timeout")
@MainActor
struct ControlsHideTimeoutTests {
    @Test("Controls use the configured idle timeout", arguments: [2, 4, 7, 10])
    func configuredDelay(seconds: Int) {
        var settings = AppSettings()
        settings.controlsHideTimeout = seconds
        let vm = PlaybackViewModel(settings: settings)
        #expect(vm.controlsHideDelay == Double(seconds))
    }

    @Test(
        "Fullscreen uses the platform's timeout policy",
        arguments: [
            (2, 3.0), (4, 6.0), (10, 15.0),
        ])
    func fullscreenDelay(values: (Int, Double)) {
        var settings = AppSettings()
        settings.controlsHideTimeout = values.0
        let vm = PlaybackViewModel(settings: settings)
        vm.isLandscape = true
        #if os(tvOS)
        #expect(vm.controlsHideDelay == Double(values.0))
        #else
        #expect(vm.controlsHideDelay == values.1)
        #endif
    }
}
