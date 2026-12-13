import SwiftUI

struct MenuBarLabel: View {
    let state: AppState

    var body: some View {
        if state.settings.showProviderNameInMenuBar {
            HStack(spacing: 3) {
                Image(systemName: state.menuBarSymbol)
                Text(state.menuBarTitle)
            }
        } else {
            Image(systemName: state.menuBarSymbol)
        }
    }
}
