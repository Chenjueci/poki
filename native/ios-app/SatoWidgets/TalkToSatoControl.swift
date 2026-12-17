import AppIntents
import SwiftUI
import WidgetKit

/// Talk to Sato as a control: in Control Center, on the Lock Screen and under the Action Button's
/// Controls. It runs TalkToSatoIntent, which opens Sato.
struct TalkToSatoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "SatoTalk") {
            ControlWidgetButton(action: TalkToSatoIntent()) {
                Label(String(localized: "Talk to Sato", table: "Entry"), systemImage: "waveform.circle")
            }
        }
        .displayName(LocalizedStringResource("Talk to Sato", table: "Entry"))
        .description(LocalizedStringResource("Opens Sato and starts talking.", table: "Entry"))
    }
}
