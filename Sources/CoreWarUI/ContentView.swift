/// Three-column shell per ui-spec §2: sidebar · battle column · editor,
/// with battle-focus mode collapsing the sides (⌘⇧F).

import SwiftUI

public struct ContentView: View {
    @Bindable private var session: BattleSession
    @AppStorage("hintSeen") private var hintSeen = false

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        HSplitView {
            if !session.battleFocusMode {
                SidebarView(session: session)
                    .frame(minWidth: 270, idealWidth: 280, maxWidth: 360)
            }

            VStack(spacing: 0) {
                TransportBar(session: session)
                Divider()
                ZStack(alignment: .bottom) {
                    CoreGridView(session: session)
                    if session.showsRoundEndBanner {
                        RoundEndBanner(session: session)
                            .padding(.bottom, 60)
                    } else if session.showsStasisBanner {
                        StasisBanner(session: session)
                            .padding(.bottom, 60)
                    } else if session.showsStalemateHint {
                        StalemateHintView(session: session)
                            .padding(.bottom, 60)
                    }
                    if showHint {
                        HintOverlay()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !session.isAtTip {
                        ViewingBadge(session: session)
                            .padding(8)
                    }
                }
                OwnershipStrip(session: session)
                TimelineScrubber(session: session)
                Divider()
                DecodeLineView(session: session)
            }
            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)

            if !session.battleFocusMode {
                VSplitView {
                    EditorPane(session: session)
                        .frame(minHeight: 240)
                    InspectorPane(session: session)
                        .frame(minHeight: 180, idealHeight: 260)
                }
                .frame(minWidth: 360, idealWidth: 430, maxWidth: 560)
            }
        }
        // Window min must cover the sum of column minimums (270 + 460 + 360
        // + dividers) — when it doesn't, HSplitView crushes the editor pane
        // below ITS min and the header row overflows/clips.
        .frame(minWidth: 1100, minHeight: 620)
        .background {
            // Invisible ⌘1–⌘8 direct-select shortcuts, window-scoped —
            // the Safari/Chrome tab-number pattern: shortcuts without menu
            // rows. Actions validate against the live roster.
            ForEach(1...8, id: \.self) { number in
                Button("") {
                    if number - 1 < session.slots.count {
                        session.selectedWarrior = number - 1
                        session.locateWarrior(number - 1)
                    }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
                .buttonStyle(.plain)
                .opacity(0)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onAppear {
            // First appearance restores the saved workspace and opens *into*
            // Core War (ui-spec §2/§14); bootstrapWorkspace owns idempotence
            // for second windows on the shared session.
            session.bootstrapWorkspace()
        }
        .onChange(of: session.totalSteps > 0) { _, started in
            if started { hintSeen = true }
        }
    }

    private var showHint: Bool {
        !hintSeen && session.phase == .loaded && session.totalSteps == 0
    }
}
