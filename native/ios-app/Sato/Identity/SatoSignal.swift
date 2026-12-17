import SwiftUI

extension EnvironmentValues {
    @Entry var signalCovered = false
}

/// Per-install preference, shared by the greeting, the status menu and live voice.
enum SignalStyle: String, CaseIterable {
    case aurora, reef, dusk

    static let key = "sato.signal.color"

    var label: LocalizedStringResource {
        switch self {
        case .aurora: "Aurora"
        case .reef: "Reef"
        case .dusk: "Dusk"
        }
    }

    var shades: [Color] {
        switch self {
        case .aurora: [Color(hex: 0x52F3D7), Color(hex: 0x57AAFE), Color(hex: 0xB494FF)]
        case .reef: [Color(hex: 0xD3FEAC), Color(hex: 0x3DDFCC), Color(hex: 0x3597F4)]
        case .dusk: [Color(hex: 0xFFD69C), Color(hex: 0xFD8FA5), Color(hex: 0xA78AFD)]
        }
    }
}

/// Shared static lighting. Motion is confined to the small foreground signal.
struct SatoSky: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(SignalStyle.key) private var style: SignalStyle = .aurora

    var body: some View {
        let dark = scheme == .dark
        let shades = style.shades
        ZStack {
            (dark ? Color(hex: 0x080E1D) : Color(hex: 0xF5F8FF))
            RadialGradient(colors: [shades[0].opacity(dark ? 0.15 : 0.23), .clear],
                           center: UnitPoint(x: 0.1, y: 0.22), startRadius: 1, endRadius: 300)
            RadialGradient(colors: [shades[2].opacity(0.21), .clear],
                           center: UnitPoint(x: 0.97, y: 0.42), startRadius: 1, endRadius: 330)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A family of cubic curves taken from the launch graphic. Its size is set by the parent.
struct SatoWaves: View {
    var colors: [Color] = SignalStyle.aurora.shades

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let ink = GraphicsContext.Shading.linearGradient(Gradient(colors: colors),
                startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
            for n in 0..<17 {
                let f = CGFloat(n) / 16
                var path = Path()
                path.move(to: CGPoint(x: -1, y: h * (0.49 + 0.39 * f)))
                path.addCurve(to: CGPoint(x: w + 1, y: h * (0.21 + 0.35 * f)),
                              control1: CGPoint(x: 0.36 * w, y: h * (1.37 - 0.28 * f)),
                              control2: CGPoint(x: 0.64 * w, y: h * (-0.57 + 1.15 * f)))
                context.opacity = 0.19 + Double(n) * 0.028
                context.stroke(path, with: ink, lineWidth: 1.15)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct SignalStyleView: View {
    @AppStorage(SignalStyle.key) private var style: SignalStyle = .aurora
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                SatoOrbit(side: 174, style: style)
                Text(AppLocalization.text(style.label)).font(.title2.bold())
                HStack(spacing: 24) {
                    ForEach(SignalStyle.allCases, id: \.self) { choice in
                        Button { style = choice } label: {
                            Circle()
                                .fill(LinearGradient(colors: choice.shades, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 52, height: 52)
                                .overlay {
                                    if style == choice {
                                        Image(systemName: "checkmark").font(.headline).foregroundStyle(Color.black)
                                    }
                                }
                        }
                        .accessibilityLabel(Text(AppLocalization.text(choice.label)))
                        .accessibilityAddTraits(choice == style ? .isSelected : [])
                    }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .background { SatoSky() }
            .navigationTitle("Signal color")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// Speech states drive tempo and shape. This is not a microphone level meter.
struct SatoOrbit: View {
    let side: CGFloat
    let style: SignalStyle
    var state: TalkState? = nil
    var mood: SatoMood = .ready
    var taps = 0
    @Environment(\.scenePhase) private var phase
    @Environment(\.signalCovered) private var covered
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var tempo: Double {
        switch state {
        case .speaking: 4.7
        case .hearing: 3.6
        case .thinking, .acting: 2.8
        case .connecting: 2.1
        case .listening: 1.4
        default: 0.8
        }
    }

    var body: some View {
        let live = state != nil
        let resting = reduce || covered || phase != .active || DeviceStrain.shared.resting
        let ink = style.shades
        ZStack {
            Circle().fill(RadialGradient(colors: [ink[1].opacity(0.42), .clear],
                                         center: .center, startRadius: 0, endRadius: side * 0.49))
            TimelineView(.animation(minimumInterval: live ? 1.0 / 24 : 1.0 / 12, paused: resting)) { tick in
                let t = resting ? 0 : tick.date.timeIntervalSinceReferenceDate * tempo
                Canvas { context, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let gradient = Gradient(colors: ink + [ink[0]])
                    let paint = GraphicsContext.Shading.conicGradient(gradient, center: c, angle: .radians(t * 0.48))
                    for i in 0..<(live ? 8 : 3) {
                        let shift = 0.52 * Double(i)
                        var path = Path()
                        for j in 0..<80 {
                            let a = Double(j) * .pi / 40
                            let warp = sin(a * 3 + t + shift) + 0.45 * cos(a * 4 - t * 0.71)
                            let r = side * CGFloat(0.416 + warp * (live ? 0.045 : 0.026) + 0.003 * Double(i))
                            let point = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
                            if j == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                        path.closeSubpath()
                        context.opacity = i == 0 ? 0.96 : 0.42
                        context.stroke(path, with: paint, lineWidth: i == 0 ? 1.6 : 0.8)
                    }
                    if live {
                        context.opacity = 1
                        let bar = side * 0.029
                        for k in -4...4 {
                            let gain = state == .hearing || state == .speaking ? 1.0 : 0.5
                            let wave = (1 + sin(t * 2.1 - Double(k) * 0.92)) / 2
                            let amp = 0.06 + (0.30 - abs(Double(k)) * 0.06) * (0.28 + gain * wave)
                            let h = side * CGFloat(amp)
                            let rect = CGRect(x: c.x + CGFloat(k) * bar * 1.92 - bar / 2,
                                              y: c.y - h / 2, width: bar, height: h)
                            context.fill(Path(roundedRect: rect, cornerRadius: bar / 2), with: .foreground)
                        }
                    }
                }
            }
            if !live {
                Image("SatoIcon").resizable().scaledToFit().clipShape(Circle())
                    .frame(width: side * 0.72, height: side * 0.72)
                    .scaleEffect(mood == .thinking ? 0.9 : 1)
                    .animation(reduce ? nil : .spring(duration: 0.34), value: mood)
                    .sensoryFeedback(.selection, trigger: taps)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct SatoLiveStage: View {
    var state: TalkState
    var compact: Bool
    @AppStorage(SignalStyle.key) private var style: SignalStyle = .aurora
    @Environment(\.verticalSizeClass) private var sizeClass

    var body: some View {
        VStack(spacing: 6) {
            SatoOrbit(side: compact || sizeClass == .compact ? 98 : 210, style: style, state: state)
            Text(verbatim: state.word).font(.headline).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, compact ? 8 : 24)
        .accessibilityIdentifier("sato.live.stage")
    }
}
