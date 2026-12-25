import Testing
@testable import GlassDoKit

struct AppVolumeTests {
    @Test("Seviye 0–200 arasında kalır, %100 yakını tam %100 olur")
    func normalization() {
        #expect(AppVolume.normalized(-1) == 0)
        #expect(AppVolume.normalized(5) == 2)
        #expect(AppVolume.normalized(.nan) == 1)
        #expect(AppVolume.normalized(0.98) == 1)
        #expect(AppVolume.normalized(1.02) == 1)
        #expect(AppVolume.normalized(1.6) == 1.6)
        #expect(AppVolume.percent(1.6) == 160)
    }

    @Test("Sınırlayıcı düşük sesi değiştirmez, yüksek sesi ±1 içinde ve sıralı tutar")
    func limiter() {
        #expect(AppVolume.limited(0.5) == 0.5)
        #expect(AppVolume.limited(-0.8) == -0.8)
        #expect(AppVolume.limited(2) <= 1)
        #expect(AppVolume.limited(-2) >= -1)
        #expect(AppVolume.limited(0.9) < AppVolume.limited(1.1))
        #expect(AppVolume.limited(-0.9) == -AppVolume.limited(0.9))
    }

    @Test("Yardımcı süreç asıl uygulamasına bağlanır, sistem parçaları elenir")
    func hostApp() {
        let host = AppVolume.hostAppPath(forPath:)
        #expect(host("/Applications/Google Chrome.app/Contents/Frameworks/F.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == "/Applications/Google Chrome.app")
        #expect(host("/System/Applications/Music.app/Contents/MacOS/Music") == "/System/Applications/Music.app")
        #expect(host("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app") == "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app")
        #expect(host("/System/Library/CoreServices/PowerChime.app/Contents/MacOS/PowerChime") == nil)
        #expect(host("/usr/bin/afplay") == nil)
    }

    private func render(
        _ input: [Float], channels: Int, to outputChannels: Int, frames: Int,
        from start: Float, _ end: Float
    ) -> [Float] {
        var output = [Float](repeating: 9, count: outputChannels * frames)
        AppVolume.render(
            input: input, inputChannels: channels, inputFrames: input.count / channels,
            output: &output, outputChannels: outputChannels, outputFrames: frames,
            from: start, to: end
        )
        return output
    }

    @Test("Kazanç uygulanır; eksik kareler ve fazla kanallar sessiz kalır")
    func rendering() {
        #expect(render([0.4, -0.2], channels: 2, to: 2, frames: 2, from: 0.5, 0.5) == [0.2, -0.1, 0, 0])
        #expect(render([0.4, -0.2], channels: 2, to: 4, frames: 1, from: 1, 1) == [0.4, -0.2, 0, 0])
        #expect(render([0.5, 0.25], channels: 2, to: 1, frames: 1, from: 1, 1) == [0.375])
        #expect(render([0.5], channels: 1, to: 2, frames: 1, from: 1, 1) == [0.5, 0.5])
        #expect(render([1, 1], channels: 2, to: 2, frames: 1, from: 2, 2).allSatisfy { $0 > 0.8 && $0 <= 1 })
    }

    @Test("Kazanç tampon boyunca sıçramadan hedefe varır")
    func ramp() {
        #expect(render([0.5, 0.5], channels: 1, to: 1, frames: 2, from: 1, 0) == [0.25, 0])
    }
}
