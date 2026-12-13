import SwiftUI

/// Icon-only menu bar label using the hand-drawn template icon.
struct MenuBarLabel: View {
    let state: AppState

    var body: some View {
        let kind = state.menuBarIconKind
        Image(nsImage: MenuBarIcon.image(kind, badge: state.restartPending && !state.switchState.isBusy))
            .accessibilityLabel(MenuBarIcon.description(kind))
    }
}
