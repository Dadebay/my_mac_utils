import Foundation

/// Uygulama başına ses seviyesinin saf hesapları. 1 = uygulamanın kendi sesi.
public enum AppVolume {
    public static let maximum = 2.0
    /// Sürgü %100'e bu kadar yaklaşınca tam %100 sayılır: o noktada
    /// uygulamanın sesine hiç dokunulmuyor ve elle tutturmak kolay olmalı.
    private static let snap = 0.03
    /// Sınırlayıcının devreye girdiği tepe değeri; altı olduğu gibi geçer.
    private static let knee: Float = 0.8

    public static func normalized(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return abs(value - 1) <= snap ? 1 : min(max(value, 0), maximum)
    }

    /// Bir sürecin ait olduğu, kullanıcının tanıdığı uygulama: yoldaki en
    /// dıştaki `.app`. Tarayıcıların ses yardımcıları asıl uygulamanın
    /// paketinin içinde yaşıyor. Sistemin kendi parçaları için `nil`.
    public static func hostAppPath(forPath path: String) -> String? {
        let parts = path.split(separator: "/")
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        let app = "/" + parts[...index].joined(separator: "/")
        let isSystemPart = app.hasPrefix("/usr/") || app.hasPrefix("/System/Library/")
            || app.contains("/Cryptexes/OS/")
        return isSystemPart ? nil : app
    }

    public static func percent(_ value: Double) -> Int {
        Int((value * 100).rounded())
    }

    /// Yumuşak sınırlayıcı: çıktı ±1'i aşmaz, sert kırpılma çıtırtısı olmaz.
    public static func limited(_ sample: Float) -> Float {
        let level = abs(sample)
        guard level > knee else { return sample }
        let room = 1 - knee
        return copysign(knee + room * tanh((level - knee) / room), sample)
    }

    /// İç içe (interleaved) örnekleri kazançla çıkışa yazar. Kanal sayıları
    /// farklı olabilir: fazla çıkış kanalları sessiz kalır, tek kanallı çıkış
    /// ortalamayı alır. Kazanç tampon boyunca kaydırılır; ani sıçrama tık
    /// sesi çıkarır. Gerçek zamanlı ses parçacığında çalışır: bellek ayırmaz.
    public static func render(
        input: UnsafePointer<Float>, inputChannels: Int, inputFrames: Int,
        output: UnsafeMutablePointer<Float>, outputChannels: Int, outputFrames: Int,
        from start: Float, to end: Float
    ) {
        guard inputChannels > 0, outputChannels > 0, outputFrames > 0 else { return }
        let limits = max(start, end) > 1
        for frame in 0..<outputFrames {
            let out = output + frame * outputChannels
            guard frame < inputFrames else {
                for channel in 0..<outputChannels { out[channel] = 0 }
                continue
            }
            let source = input + frame * inputChannels
            let gain = start + (end - start) * Float(frame + 1) / Float(outputFrames)
            for channel in 0..<outputChannels {
                var sample: Float = 0
                if outputChannels == 1, inputChannels > 1 {
                    sample = (source[0] + source[1]) / 2
                } else if channel < inputChannels {
                    sample = source[channel]
                } else if inputChannels == 1, channel == 1 {
                    sample = source[0]
                }
                out[channel] = limits ? limited(sample * gain) : sample * gain
            }
        }
    }
}
