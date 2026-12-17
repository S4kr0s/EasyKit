import SwiftUI

private struct Gallery: View {
    @State private var s = (vol: 115.0, pan: 0.0, db: -3.0, on: false, range: 0)
    var body: some View {
        HStack(alignment: .top, spacing: T.space4) {
            Panel("EasyVolume", status: StatusChip("Live — sampling", state: .live), open: {}, settings: {}, quit: {}) {
                Tile("Processor", action: {}) { RingGauge(percent: 17, color: T.series1) } detail: { Text("11.5 W") }
                Tile("Memory") { RingGauge(percent: 100, color: T.series3) } detail: { Text("48.2 GB") }
                MixerVolumeSlider("Output", volume: $s.vol, levelDB: -4)
            }
            VStack(spacing: T.space4) {
                DashboardCard("Power", systemImage: "bolt", action: {}) {
                    Text("28.0 W").font(T.metricHero)
                    Sparkline([3, 4, 3, 6, 5, 9, 7, 8], color: T.series1, height: 44, filled: true)
                } trailing: { Picker("Range", selection: $s.range) { Text("1h").tag(0); Text("24h").tag(1) }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                DashboardCard("Audio", systemImage: "waveform") {
                    HStack(alignment: .bottom) {
                        Fader("Gain", decibels: $s.db); Meter(decibels: -3, style: .segments)
                        VStack {
                            Knob("Pan", value: $s.pan, in: -100...100, defaultValue: 0, bipolar: true) { MetricFormat.value($0, .percent) }
                            ToggleButton("48V", isOn: $s.on, hazardConfirmation: "Turn on phantom power?")
                        }
                        RingGauge(percent: 72, color: T.series2, size: .large)
                    }
                    Sparkline([0, 2, 1, 4, 3, 8, 2], color: T.series1, pairedWith: [1, 1, 2, 1, 3, 2, 2])
                }
            }.frame(width: 300)
        }.padding(T.space4).background(T.surfaceWindow)
    }
}

#Preview("Light") { Gallery().preferredColorScheme(.light) }
#Preview("Dark") { Gallery().preferredColorScheme(.dark) }
