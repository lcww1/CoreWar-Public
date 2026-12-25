/// The sandbox session per ui-spec §2/§4, M3 edition: the engine moves
/// bidirectionally along a recorded timeline. `position` = steps executed
/// since load. Moving forward below the tip *replays* known history (the
/// engine deterministically regenerates identical records — asserted in
/// debug); only at the tip do new records append. Moving backward uses
/// `Engine.unstep`; long jumps restore the nearest snapshot and replay.
/// Pokes are first-class timeline entries: crossing a poke step applies or
/// reverts the edit, so history stays scrubbable across branches (the
/// *forward* segment beyond a poke is what gets discarded).

import Foundation
import AppKit
import Observation
import CoreWarKit

@MainActor
@Observable
public final class BattleSession {

    public enum Phase: String, Sendable {
        case setup, loaded, running, paused, ended
    }

    public enum InspectorTab: String, Sendable {
        case cell, warrior, watch, postMortem
    }

    public struct Slot: Identifiable {
        public fileprivate(set) var id: Int
        /// A roster position can be reused while an editor callback is in flight.
        let bufferID = UUID()
        public var source: String
        public var diagnostics: [AssemblyDiagnostic] = []
        public var loadedName: String? = nil
        public var loadAddress: Int? = nil
        public var loadedSource: String? = nil
        /// Manual placement pin (sandbox); nil = automatic.
        public var pinnedAddress: Int? = nil
        /// Last successfully assembled form (drives the assembled view).
        public var assembled: AssembledWarrior? = nil
        public var libraryFileURL: URL?
        fileprivate var savedSource: String?

        /// Independent of isEdited, which compares with the last assembly.
        public var hasUnsavedChanges: Bool {
            if let savedSource { return !source.utf8.elementsEqual(savedSource.utf8) }
            return libraryFileURL != nil || !Library.isBuiltIn(source)
        }

        public var displayName: String { loadedName ?? "Warrior \(id + 1)" }
        public var isEdited: Bool {
            guard let loadedSource else { return false }
            return !source.utf8.elementsEqual(loadedSource.utf8)
        }
        /// Computed from the buffer (not stored) so the '88 badge tracks edits
        /// instantly and survives roster reordering with no reindexed() help.
        public var declaredDialect: Dialect? { Assembler.scanMetadata(source).declaredDialect }
    }

    public struct PostMortem: Equatable, Sendable {
        public let warrior: WarriorID
        public let cycle: Int
        public let cause: DeathCause
        /// Record index of the fatal execution.
        public let fatalStep: Int
        public let fatalPC: Int
        /// Record index of the write that planted the fatal instruction,
        /// and who made it; nil = the warrior died on unwritten/original code.
        public let plantedStep: Int?
        public let plantedBy: WarriorID?
        /// Position of the user poke that planted the fatal instruction, when
        /// the last modifier was an edit rather than a warrior write.
        public let pokedStep: Int?
        /// A rewrite at the instruction that queued the fatal task. Set for enemy
        /// rewrites and pokes always; for the victim's own writes only when
        /// nothing else explains the fatal cell (replicators executing their
        /// own copies is normal, a wild jump into the void is not).
        public let hijackPC: Int?
        /// What the victim actually executed at hijackPC (as fetched).
        public let hijackInstruction: Instruction?
        /// Record index of the write that rewrote hijackPC, and who made it.
        public let hijackStep: Int?
        public let hijackedBy: WarriorID?
        /// Poke position when the rewrite was a user edit instead.
        public let hijackPokedStep: Int?
        /// The dying warrior's last executed addresses, oldest first.
        public let trail: [Int]
    }

    // MARK: - State

    public private(set) var phase: Phase = .setup
    /// The Xcode app stores both workspace and warriors under container Application Support.
    public private(set) var isContainerSession = false
    var importedWarriorID: String?
    /// The standalone development executable retains its existing Documents library.
    public let userLibrary: UserLibrary
    /// The persisted workspace (Application Support JSON).
    public let workspace: WorkspaceStore
    public private(set) var recoveredDrafts: [String] = []
    public var config: BattleConfig = .standard
    public var seed: UInt64 = Scenarios.firstRunSeed
    public var placementMode: PlacementMode = .random
    public var slots: [Slot]
    public private(set) var engine: Engine?
    public let render = RenderModel()
    public let recorder: Recorder
    /// Steps executed since load; equals `recorder.tip` when live.
    public private(set) var position = 0
    public private(set) var lastRecord: StepRecord?
    public private(set) var totalSteps = 0
    public private(set) var recentRate: Double = 0
    public internal(set) var loadError: String? = nil
    public internal(set) var separationWarning: String? = nil

    /// The app-wide selection spine (ui-spec v0.3): one selected warrior
    /// drives the roster highlight, the editor buffer, and the inspector's
    /// warrior focus. Always a valid slot index.
    public var selectedWarrior: Int = 0 {
        didSet {
            if !slots.indices.contains(selectedWarrior) {
                selectedWarrior = max(0, slots.count - 1)
            }
        }
    }

    // Learning-layer state
    public var pinnedCell: Int? = nil
    var addressFocusRequested = false
    enum PlaybackFocus { case core, timeline }
    var playbackFocusRequest: PlaybackFocus?
    public var inspectorTab: InspectorTab = .cell
    public internal(set) var postMortem: PostMortem? = nil
    public var pauseOnElimination = true
    public var pauseAtCycle: Int? = nil
    public private(set) var watchedCells: Set<Int> = []

    // Stasis detection (spec §4's optional early-tie, session-side): Brent's
    // algorithm over full engine states at 64-cycle boundaries. Equal state
    // (modulo the cycle counter) proves the fight is periodic — a guaranteed
    // tie under last-process-standing rules.
    public struct StasisInfo: Equatable, Sendable {
        public let firstCycle: Int
        public let repeatCycle: Int
        public var period: Int { repeatCycle - firstCycle }
    }
    public var detectStasis = true
    public private(set) var stasisInfo: StasisInfo? = nil
    public var stasisAcknowledged = false
    private var stasisReference: Engine? = nil
    private var stasisReferenceCycle = 0
    private var stasisPower = 64
    private var stasisTargetCycle = 64
    private var stasisDone = false

    // Match play (ui-spec §11) — see Match.swift for the coordinator.
    public var matchRounds = 20
    var replay: MatchReplay?
    public var replayingRound: Int? { replay?.round }
    public internal(set) var match: MatchState? = nil
    var matchTask: Task<Void, Never>? = nil

    /// Round-end banner dismissal ("Explore the core"): the final state is
    /// prime inspection material and must not be locked behind the banner.
    public var roundEndAcknowledged = false

    /// Banner visibility is state-machine logic, owned here not in the view
    /// (regression: after Run to the formal tie → Explore the core, the
    /// unacknowledged stasis banner resurrected over the ended round, its
    /// run-to-tie button a guaranteed no-op).
    public var showsRoundEndBanner: Bool {
        phase == .ended && !roundEndAcknowledged
    }

    /// The stasis banner PREDICTS the formal tie; once the round has
    /// actually ended the prediction is moot and must never show.
    public var showsStasisBanner: Bool {
        stasisInfo != nil && !stasisAcknowledged && isAtTip && phase != .ended
    }

    // MARK: - Stalemate hint (advisory)

    /// Deathless-cycle threshold for the advisory stalemate hint.
    public static let stalemateDeathlessCycles = 5_000

    /// Per-battle dismissal; reset by installBattle like the other banners.
    public var stalemateHintDismissed = false

    /// Cycles since the last process death at the tip (whole battle if none).
    public var deathlessCycles: Int {
        guard let engine else { return 0 }
        return engine.cycle - (recorder.lastProcessDeathCycle ?? 0)
    }

    /// The advisory stalemate hint: every surviving army is saturated at the
    /// process cap and nothing has died for a long time — almost certainly
    /// the cycle-limit tie, but only *almost*: a scanner can still land a
    /// lucky bomb. A heuristic, clearly labelled, never ends the round —
    /// unlike the stasis PROOF, which it defers to. Exists for the fights
    /// stasis can't catch: saturated SPL-pit armies that keep churning the
    /// core (state never exactly repeats) yet can no longer kill.
    public var showsStalemateHint: Bool {
        guard !stalemateHintDismissed,
              let engine, engine.outcome == nil,
              phase == .running || phase == .paused,
              isAtTip,
              stasisInfo == nil,
              // A capped recorder no longer sees deaths — the deathless
              // signal would be blind, so the hint must stand down.
              !recorder.atCapacity,
              engine.aliveCount >= 2 else { return false }
        // Iterate the ENGINE's roster, not slots — a match-round replay can
        // field more warriors than the current slot list holds.
        for id in engine.alive.indices where engine.alive[id] {
            guard engine.queues[id].count >= engine.config.maxProcesses else { return false }
        }
        return deathlessCycles >= Self.stalemateDeathlessCycles
    }

    /// The stasis banner's call to action: accept the proof and fast-forward
    /// to the formal cycle-limit tie. Acknowledges the banner — the user has
    /// acted on the prediction, so it must not linger or come back.
    public func runToFormalTie() {
        stasisAcknowledged = true  // explicit even though runToEnd also retires it
        runToEnd()
    }

    /// The stalemate hint's call to action (mirrors runToFormalTie): accept
    /// the prediction and fast-forward. Session-owned so the flag-before-run
    /// ordering is pinned by tests, not left to view code.
    public func acceptStalemateHint() {
        stalemateHintDismissed = true
        runToEnd()
    }

    public var battleFocusMode = false
    /// Editor Source/Assembled toggle (⌘⌥A) — session-level so menus reach it.
    public var showAssembledView = false
    /// Ring view (⌘⌥R). All core sizes: legible arcs render as beads
    /// (Nano); sub-legible ones as radial stripes of an annulus (Tiny,
    /// Standard) — the ring is an aggregate coverage view there, with the
    /// grid remaining the precision-picking layout.
    public var ringViewPreferred = false
    public var speedIndex = 3
    public static let speedDetents: [Double?] = [1, 4, 15, 60, 240, 1_000, 4_000, 15_000, 60_000, nil]
    public static func speedLabel(_ index: Int) -> String {
        guard let speed = speedDetents[index] else { return "Max" }
        return speed < 1_000 ? String(Int(speed)) : "\(Int(speed / 1_000))k"
    }

    private var runTask: Task<Void, Never>? = nil
    private var stepDebt: Double = 0
    @ObservationIgnored private var sampleStart = ContinuousClock.now
    @ObservationIgnored private var sampleSteps = 0
    private var initialOwners: [Int16] = []

    public convenience init(containerDirectory root: URL) {
        self.init(
            userLibrary: UserLibrary(folder: root.appendingPathComponent("Warriors", isDirectory: true)),
            workspace: WorkspaceStore(fileURL: root.appendingPathComponent("workspace.json")))
        isContainerSession = true
    }

    public init(userLibrary: UserLibrary = UserLibrary(),
                workspace: WorkspaceStore = WorkspaceStore(), recorder: Recorder = Recorder()) {
        self.recorder = recorder
        self.userLibrary = userLibrary
        self.workspace = workspace
        slots = [
            Slot(id: 0, source: Scenarios.dwarfSource),
            Slot(id: 1, source: Scenarios.impSource),
        ]
    }

    public var warriorNames: [String] { slots.map(\.displayName) }
    public var tip: Int { recorder.tip }
    public var isAtTip: Bool { position == recorder.tip }
    public var isRunning: Bool { phase == .running }
    public var canStep: Bool {
        engine != nil && (phase == .loaded || phase == .paused)
    }
    public var canStepBack: Bool {
        engine != nil && position > 0 && phase != .running && phase != .setup
    }

    /// The cycle at the *viewed* position (not the tip).
    public var viewedCycle: Int { engine?.cycle ?? 0 }

    // MARK: - Load / reset

    public func loadBattle() {
        replay = nil
        editorReveal = nil
        cancelRun()
        loadError = nil
        separationWarning = nil
        // Per-battle state clears on EVERY path, not just success: a stale
        // postMortem surviving a failed reload after a roster shrink crashed
        // the inspector (warriorNames[pm.warrior] out of range).
        postMortem = nil
        resetStasisDetection()
        var assembled: [AssembledWarrior] = []
        var failures: [String] = []
        for index in slots.indices {
            let result = Assembler.assemble(
                slots[index].source, config: config, warriorCount: slots.count)
            slots[index].diagnostics = result.diagnostics
            if let warrior = result.warrior {
                slots[index].loadedName = warrior.metadata.name
                slots[index].assembled = warrior
                assembled.append(warrior)
            } else {
                // Name the slot from metadata even on failure — an error
                // about "Warrior 2" when the buffer says ";name Mice" reads
                // as a different bug entirely.
                slots[index].loadedName = Assembler.scanMetadata(slots[index].source).name
                let name = slots[index].displayName
                let message = result.errors.first?.message ?? "assembly failed"
                failures.append("\(name): \(message)")
            }
        }
        guard failures.isEmpty else {
            failLoad(failures.joined(separator: "\n"))
            return
        }
        do {
            let pins = slots.map(\.pinnedAddress)
            let loaded = try Loader.place(
                assembled, config: config, seed: seed, mode: placementMode,
                pins: pins.contains(where: { $0 != nil }) ? pins : nil)
            for index in slots.indices {
                slots[index].loadedSource = slots[index].source
            }
            installBattle(loaded: loaded, pspaces: nil, startingSlot: 0)
        } catch {
            failLoad("Placement failed: the core is too small for the separation constraint (or pins conflict).")
        }
    }

    /// Shared battle installation: used by loadBattle (fresh from buffers)
    /// and by match-round replays (frozen code, explicit placements,
    /// carried P-space, rotated first mover).
    func installBattle(loaded: [LoadedWarrior], pspaces: [[Int]]?, startingSlot: Int) {
        for (index, warrior) in loaded.enumerated() where slots.indices.contains(index) {
            slots[index].loadAddress = warrior.loadAddress
        }
        let fresh = Engine(
            config: config, warriors: loaded,
            pspaces: pspaces, startingSlot: startingSlot)
        engine = fresh
        recorder.reset(initial: fresh)
        position = 0
        lastRecord = nil
        totalSteps = 0
        recentRate = 0
        stepDebt = 0
        // Per-battle UI state must not outlive the core it referenced
        // (a pinned cell from an 8000-cell core is out of range in Tiny).
        if let pinned = pinnedCell, pinned >= config.coreSize { pinnedCell = nil }
        watchedCells = Set(watchedCells.filter { $0 < config.coreSize })
        mutedWatchCells = mutedWatchCells.intersection(watchedCells)
        initialOwners = Self.codeOwners(loaded, coreSize: config.coreSize)
        render.reset(config: config, warriors: loaded, at: now())
        roundEndAcknowledged = false
        stalemateHintDismissed = false
        // Stasis state must not outlive the battle it proved something
        // about: match-round replays install through here WITHOUT passing
        // loadBattle, and a stale stasisInfo would both resurrect the old
        // proof banner and permanently suppress the stalemate hint.
        resetStasisDetection()
        phase = .loaded
        checkSeparation(loaded)
        // Buffers autosave on every Load/Reset (ui-spec §2) — this is the
        // funnel every successful load passes through. Unchanged workspaces
        // no-op via the store's equality skip.
        saveWorkspace()
    }

    /// Failed loads must not leave the previous battle's ghost on screen —
    /// nor an empty black grid: clearing shows the placeholder.
    func failLoad(_ message: String) {
        engine = nil
        phase = .setup
        loadError = message
        lastRecord = nil
        render.clear()
        recorder.clear()
        position = 0
        totalSteps = 0
        recentRate = 0
        initialOwners = []
        for index in slots.indices {
            slots[index].loadAddress = nil
            slots[index].loadedSource = nil
            slots[index].assembled = nil
        }
        saveWorkspace()
    }

    /// Whether a source assembles under the current battle config —
    /// menus use this to disable warriors that can't fit (e.g. Mice on Nano).
    public func assembles(_ source: String) -> Bool {
        Assembler.assemble(source, config: config, warriorCount: slots.count).warrior != nil
    }

    public func reset() { loadBattle() }

    /// Rewind the current timeline, preserving pokes and any match-specific setup.
    public func rewatch() {
        guard engine != nil else { return }
        seek(to: 0)
        roundEndAcknowledged = false
        postMortem = nil
    }

    // MARK: - Workspace persistence (ui-spec §2)

    /// One-shot: a restore has been attempted this process. Doubles as the
    /// save gate — sessions that never bootstrap (every unit test) can
    /// never write the user's real workspace file.
    public private(set) var workspaceRestoreAttempted = false
    @ObservationIgnored private var terminateObserver: NSObjectProtocol? = nil

    /// The launch entry point (ContentView.onAppear): restore the saved
    /// workspace once, then load. Later calls — second windows on the
    /// shared session (⌥⌘N), or re-appearance after a failed load — fall
    /// back to today's exact `.setup ⇒ loadBattle` semantics, so a restored
    /// buffer that fails to assemble can never loop.
    public func bootstrapWorkspace() {
        guard !workspaceRestoreAttempted else {
            if phase == .setup { loadBattle() }
            return
        }
        workspaceRestoreAttempted = true
        registerTerminationAutosave()
        if let snapshot = workspace.load() {
            apply(snapshot)
        } else {
            loadBattle()
        }
    }

    /// Restore a snapshot. Ordering matters: slots before selection (the
    /// clamping didSet needs the roster), watches before load (installBattle
    /// culls anything the restored core size can't hold), one loadBattle at
    /// the end. Slots are built directly — loadSource would nil the pins
    /// and clear the library provenance being restored.
    func apply(_ snapshot: WorkspaceSnapshot) {
        cancelRun()
        discardMatch()
        pinnedCell = nil
        pauseAtCycle = nil
        editorReveal = nil
        sourceCursorLine = nil
        recoveredDrafts = snapshot.recoveredDrafts ?? []
        slots = snapshot.slots.enumerated().map { index, saved in
            var slot = Slot(id: index, source: saved.source)
            slot.pinnedAddress = saved.pinnedAddress
            if let path = saved.libraryFilePath {
                let url = URL(fileURLWithPath: path)
                if userLibrary.contains(url) {
                    slot.libraryFileURL = url
                    slot.savedSource = saved.savedSource
                    if saved.matchedFileOnSave,
                       let text = try? RedcodeSelection.source(at: url) {
                        slot.source = text
                        slot.savedSource = text
                    }
                }
            }
            return slot
        }
        selectedWarrior = snapshot.selectedWarrior
        watchedCells = Set(snapshot.watchedCells)
        mutedWatchCells = Set(snapshot.mutedWatchCells)
        var restored = BattleConfig(
            coreSize: snapshot.config.coreSize,
            maxCycles: snapshot.config.maxCycles,
            maxProcesses: snapshot.config.maxProcesses,
            maxLength: snapshot.config.maxLength,
            minSeparation: snapshot.config.minSeparation)
        restored.pspaceEnabled = snapshot.config.pspaceEnabled
        restored.pspaceSizeOverride = snapshot.config.pspaceSizeOverride
        config = restored
        seed = snapshot.seed
        placementMode = PlacementMode(rawValue: snapshot.placementMode) ?? .random
        speedIndex = snapshot.speedIndex
        pauseOnElimination = snapshot.pauseOnElimination
        detectStasis = snapshot.detectStasis
        matchRounds = snapshot.matchRounds
        battleFocusMode = snapshot.battleFocusMode
        showAssembledView = snapshot.showAssembledView
        ringViewPreferred = snapshot.ringView ?? false
        loadBattle()
    }

    /// Capture the current setup + preferences.
    public func workspaceSnapshot() -> WorkspaceSnapshot {
        WorkspaceSnapshot(
            slots: slots.map { slot in
                var matched = false
                if let url = slot.libraryFileURL,
                   let onDisk = try? RedcodeSelection.source(at: url) {
                    matched = onDisk.utf8.elementsEqual(slot.source.utf8)
                }
                return WorkspaceSnapshot.SlotSnapshot(
                    source: slot.source,
                    pinnedAddress: slot.pinnedAddress,
                    libraryFilePath: slot.libraryFileURL?.path,
                    matchedFileOnSave: matched,
                    savedSource: slot.savedSource)
            },
            config: WorkspaceSnapshot.ConfigSnapshot(
                coreSize: config.coreSize,
                maxCycles: config.maxCycles,
                maxProcesses: config.maxProcesses,
                maxLength: config.maxLength,
                minSeparation: config.minSeparation,
                pspaceEnabled: config.pspaceEnabled,
                pspaceSizeOverride: config.pspaceSizeOverride),
            seed: seed,
            placementMode: placementMode.rawValue,
            selectedWarrior: selectedWarrior,
            speedIndex: speedIndex,
            pauseOnElimination: pauseOnElimination,
            detectStasis: detectStasis,
            matchRounds: matchRounds,
            watchedCells: watchedCells.sorted(),
            mutedWatchCells: mutedWatchCells.sorted(),
            battleFocusMode: battleFocusMode,
            showAssembledView: showAssembledView,
            ringView: ringViewPreferred,
            recoveredDrafts: recoveredDrafts.isEmpty ? nil : recoveredDrafts)
    }

    func saveWorkspace() {
        guard workspaceRestoreAttempted else { return }
        workspace.save(workspaceSnapshot())
    }

    /// Quit backstop for preference flips that never trigger a reload.
    /// Registered on the session, not a view — view observers die when the
    /// last window closes while the app lives on.
    private func registerTerminationAutosave() {
        guard terminateObserver == nil else { return }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // willTerminate posts on the main thread and queue .main keeps
            // delivery there; the save must run synchronously — an async
            // hop would be lost at process exit.
            MainActor.assumeIsolated { self?.saveWorkspace() }
        }
    }

    /// Preset identity is the five battle parameters — P-space is an
    /// orthogonal toggle and must not knock the picker off its preset.
    public static func sameBattleParameters(_ a: BattleConfig, _ b: BattleConfig) -> Bool {
        a.coreSize == b.coreSize
            && a.maxCycles == b.maxCycles
            && a.maxProcesses == b.maxProcesses
            && a.maxLength == b.maxLength
            && a.minSeparation == b.minSeparation
    }

    /// Apply a preset's battle parameters, preserving the P-space choice.
    public func applyPreset(_ preset: BattleConfig) {
        var next = preset
        next.pspaceEnabled = config.pspaceEnabled
        next.pspaceSizeOverride = config.pspaceSizeOverride
        config = next
        loadBattle()
    }

    public func rollNewSeed() {
        seed = UInt64.random(in: UInt64.min...UInt64.max)
        loadBattle()
    }

    // MARK: - Roster & library (ui-spec §8/§9)

    public var canAddWarrior: Bool { slots.count < 8 }
    public var canRemoveWarrior: Bool { slots.count > 1 }

    public func addWarrior(source: String? = nil, from fileURL: URL? = nil) {
        guard canAddWarrior else { return }
        var slot = Slot(id: slots.count, source: source ?? Scenarios.impSource)
        slot.libraryFileURL = fileURL
        slot.savedSource = fileURL == nil ? nil : slot.source
        slots.append(slot)
        selectedWarrior = slots.count - 1
        discardMatch()
        loadBattle()
    }

    /// ⌘N: a fresh warrior slot holding the teaching skeleton — the explicit
    /// "author from scratch" affordance ("Add warrior" adds classics).
    public func addBlankWarrior() {
        guard canAddWarrior else { return }
        addWarrior(source: Library.newWarriorTemplate(author: nil))
    }

    // Save, Save As Copy and the toolbar button share one confirmation.
    // Bind it to the buffer so that switching tabs never marks a different
    // warrior as saved. An edit immediately hides the checkmark.
    private var confirmedBuffer: UUID?
    @ObservationIgnored private var clearConfirmation: Task<Void, Never>?

    func savedFilename(for index: Int) -> String? {
        guard slots.indices.contains(index),
              slots[index].bufferID == confirmedBuffer,
              !slots[index].hasUnsavedChanges else { return nil }
        return slots[index].libraryFileURL?.lastPathComponent
    }

    /// ⌘S: save a slot's buffer to the user library — updating its file when
    /// it has one, else creating a fresh one. The returned URL is written
    /// back to the slot (re-anchors after a vanished-file fallback).
    @discardableResult
    public func saveToLibrary(slot index: Int, asCopy: Bool = false) throws -> UserLibrary.Entry {
        guard slots.indices.contains(index) else {
            throw ParseFailure(message: "no such warrior slot")
        }
        clearConfirmation?.cancel()
        confirmedBuffer = nil
        do {
            let slot = slots[index]
            let entry = try userLibrary.save(
                source: slot.source, to: asCopy ? nil : slot.libraryFileURL,
                expectedSource: slot.savedSource ?? slot.source)
            slots[index].libraryFileURL = entry.url
            slots[index].savedSource = slot.source
            confirmedBuffer = slot.bufferID
            clearConfirmation = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.confirmedBuffer = nil }
            }
            saveWorkspace()
            return entry
        } catch {
            userLibrary.lastError = error.localizedDescription
            throw error
        }
    }

    // Recoverable even after a successful reset, a failed reload or a relaunch.
    // Reopen without a file binding so saving a draft cannot overwrite the original.
    private func preserveDraft(_ slot: Slot) {
        if let url = slot.libraryFileURL,
           let disk = try? RedcodeSelection.read(url), disk == Data(slot.source.utf8) { return }
        guard slot.libraryFileURL != nil || slot.hasUnsavedChanges else { return }
        recoveredDrafts.removeAll { $0.utf8.elementsEqual(slot.source.utf8) }
        recoveredDrafts.insert(slot.source, at: 0)
    }

    public func recoverDraft(at index: Int) {
        guard canAddWarrior, recoveredDrafts.indices.contains(index) else { return }
        let draft = recoveredDrafts.remove(at: index)
        addWarrior(source: draft)
    }

    public func removeWarrior(at index: Int) {
        guard canRemoveWarrior, slots.indices.contains(index) else { return }
        preserveDraft(slots[index])
        slots.remove(at: index)
        slots = Self.reindexed(slots)
        // Selection follows the warrior, not the number: removing a slot
        // below the selection shifts every id down by one.
        if index < selectedWarrior {
            selectedWarrior -= 1
        } else {
            selectedWarrior = min(selectedWarrior, slots.count - 1)
        }
        discardMatch()
        loadBattle()
    }

    /// Drag-and-drop reorder: move a warrior to just before another (or past
    /// the end). Wraps the offset-based move with drop-target semantics.
    public func moveWarrior(from sourceIndex: Int, before targetIndex: Int) {
        guard slots.indices.contains(sourceIndex),
              targetIndex >= 0, targetIndex <= slots.count,
              sourceIndex != targetIndex else { return }
        moveWarriors(fromOffsets: IndexSet(integer: sourceIndex), toOffset: targetIndex)
    }

    /// Drag-to-reorder: list position IS identity (turn order, colour,
    /// ⌘-number all follow). Selection tracks the moved warrior; match
    /// results are invalidated because their indices describe the old order.
    public func moveWarriors(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard (0...slots.count).contains(destination),
              !source.isEmpty, source.allSatisfy(slots.indices.contains) else { return }
        var order = Array(slots.indices)
        order.move(fromOffsets: source, toOffset: destination)
        // Dropping immediately before the following warrior, or dropping
        // the last warrior at the end, should leave the recording intact.
        guard !order.elementsEqual(slots.indices) else { return }
        let newSelected = order.firstIndex(of: selectedWarrior) ?? 0
        slots.move(fromOffsets: source, toOffset: destination)
        slots = Self.reindexed(slots)
        selectedWarrior = newSelected
        discardMatch()
        loadBattle()
    }

    /// The system Help menu routes here: open the Library window's Field
    /// Guide (consumed by LibraryWindowView).
    public var guideRequested = false

    /// Safari-style warrior cycling (⌘⇧] / ⌘⇧[), wrap-around.
    public func selectNextWarrior() {
        selectedWarrior = (selectedWarrior + 1) % slots.count
        locateWarrior(selectedWarrior)
    }

    public func selectPreviousWarrior() {
        selectedWarrior = (selectedWarrior - 1 + slots.count) % slots.count
        locateWarrior(selectedWarrior)
    }

    /// Flash expanding rings at every process position of a warrior — the
    /// "where is it?" answer when its color is invisible on the grid.
    public func locateWarrior(_ id: Int) {
        guard let engine, engine.alive.indices.contains(id), engine.alive[id] else { return }
        render.pulse(
            addresses: (0..<min(200, engine.queues[id].count)).map { engine.queues[id][$0] },
            warrior: id, at: now())
    }

    public func loadSource(_ source: String, intoSlot index: Int, from fileURL: URL? = nil) {
        guard slots.indices.contains(index) else { return }
        preserveDraft(slots[index])
        slots[index] = Slot(id: index, source: source, libraryFileURL: fileURL,
                            savedSource: fileURL == nil ? nil : source)
        discardMatch()
        selectedWarrior = index
        loadBattle()
    }

    public func applyScenario(_ scenario: Scenario) {
        let sources = scenario.warriorIDs.compactMap { Library.entry($0)?.source }
        guard !sources.isEmpty, sources.count <= 8, sources.count == scenario.warriorIDs.count else { return }
        loadPairing(sources, rules: .standard, mode: .random, seed: scenario.seed)
    }

    /// An ad hoc duel keeps the current rules. A curated scenario specifies
    /// the rules and seed under which its events were tested.
    func loadPair(_ first: LibraryEntry, _ second: LibraryEntry) {
        loadPairing([first.source, second.source], rules: config, mode: placementMode, seed: seed)
    }

    private func loadPairing(
        _ sources: [String], rules: BattleConfig, mode: PlacementMode, seed: UInt64
    ) {
        let pair = sources.compactMap {
            Assembler.assemble($0, config: rules, warriorCount: sources.count).warrior
        }
        guard pair.count == sources.count,
              (try? Loader.place(pair, config: rules, seed: seed, mode: mode)) != nil else {
            loadError = "This pairing does not fit the current settings. Try Standard."
            return
        }
        for slot in slots { preserveDraft(slot) }
        config = rules
        placementMode = mode
        slots = sources.enumerated().map { Slot(id: $0.offset, source: $0.element) }
        self.seed = seed
        selectedWarrior = 0
        discardMatch()
        loadBattle()
    }

    private static func reindexed(_ slots: [Slot]) -> [Slot] {
        slots.enumerated().map { index, old in
            var slot = old
            slot.id = index
            return slot
        }
    }

    /// Assemble buffers for diagnostics only (editor assemble-on-idle).
    public func validateBuffers() {
        for index in slots.indices {
            let result = Assembler.assemble(
                slots[index].source, config: config, warriorCount: slots.count)
            // Only publish on change: equal-array replacement still churns
            // Observation and needlessly re-identifies diagnostic rows.
            if slots[index].diagnostics != result.diagnostics {
                slots[index].diagnostics = result.diagnostics
            }
        }
    }

    /// Keep the loaded form (including match-specific ROUNDS) while the
    /// buffer matches it. A failed load clears all slots' loaded forms,
    /// but a valid buffer can still be previewed independently.
    func assembledPreview(for index: Int) -> AssembledWarrior? {
        guard slots.indices.contains(index) else { return nil }
        let slot = slots[index]
        if !slot.isEdited, let assembled = slot.assembled { return assembled }
        return Assembler.assemble(slot.source, config: config, warriorCount: slots.count).warrior
    }

    private var validateTask: Task<Void, Never>? = nil

    /// Debounced live validation while typing (~300 ms idle). Doubles as
    /// the continuous buffer-autosave point: edits persist without waiting
    /// for the next Load/Reset or a clean quit.
    public func scheduleValidate() {
        validateTask?.cancel()
        validateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.validateBuffers()
            self?.saveWorkspace()
        }
    }

    private static func codeOwners(_ warriors: [LoadedWarrior], coreSize: Int) -> [Int16] {
        var owners = Array(repeating: Int16(-1), count: coreSize)
        for warrior in warriors {
            for offset in warrior.code.indices {
                owners[(warrior.loadAddress + offset) % coreSize] = Int16(warrior.id)
            }
        }
        return owners
    }

    private func checkSeparation(_ loaded: [LoadedWarrior]) {
        for i in loaded.indices {
            for j in loaded.indices where i < j {
                let distance = Loader.circularDistance(
                    loaded[i].loadAddress, loaded[j].loadAddress,
                    coreSize: config.coreSize)
                if distance < config.minSeparation {
                    separationWarning = "Warriors are closer than the minimum separation (deliberate overlap experiments are allowed)."
                    return
                }
            }
        }
    }

    // MARK: - Transport

    public func toggleRun() {
        switch phase {
        case .running: pause()
        case .loaded, .paused: play()
        case .ended, .setup: break
        }
    }

    public func play() {
        guard engine != nil, phase == .loaded || phase == .paused else { return }
        phase = .running
        startRunLoop(toEnd: false)
    }

    public func pause() {
        cancelRun()
        if phase == .running {
            phase = engine?.outcome != nil && isAtTip ? .ended : .paused
        }
    }

    public func stepOnce() {
        guard canStep else { return }
        // Triggers on manual steps too: stepping into a death should still
        // open the post-mortem.
        let batch = executeSteps(maxSteps: 1, checkTriggers: true)
        ingestForward(batch)
        settlePhaseAfterMove(wasRunning: false)
    }

    public func stepCycle() {
        guard canStep, let remaining = engine?.aliveCount else { return }
        // If the cycle has already started, run only the remaining turns.
        // Watchpoints and eliminations must still stop us mid-cycle.
        let batch = executeSteps(maxSteps: remaining, checkTriggers: true, stopAtBoundary: true)
        ingestForward(batch)
        settlePhaseAfterMove(wasRunning: false)
    }

    public func stepBack() {
        guard canStepBack else { return }
        stepBackOne()
        refreshAfterTimeTravel()
    }

    /// Scrub/jump to an absolute position in [0, tip].
    public func seek(to target: Int) {
        guard engine != nil, phase != .setup else { return }
        pause()
        let target = max(0, min(target, recorder.tip))
        guard target != position else { return }
        if target < position {
            if position - target <= Recorder.snapshotStride {
                while position > target { stepBackOne() }
            } else {
                restoreSnapshotAndReplay(to: target)
            }
        } else {
            let start = position
            if target - position <= Recorder.snapshotStride {
                while position < target { _ = stepForwardOne() }
            } else {
                restoreSnapshotAndReplay(to: target)
            }
            // A seek can cross a death without executing its record (e.g.
            // via a snapshot). Keep the report available when jumping back
            // from there to the cell that caused it.
            if let death = recorder.eliminations.last(where: { $0.step <= target }),
               death.step > start {
                buildPostMortem(warrior: death.warrior, fatalStep: death.step - 1)
            }
        }
        refreshAfterTimeTravel()
    }

    public func runToEnd() {
        guard engine != nil, phase == .loaded || phase == .paused || phase == .running else { return }
        // Running to the end accepts any pending prediction, whatever the
        // entry point (banner button or menu ⌘⏎): an advisory about how the
        // battle will end must not linger over the dash — nor resurrect if
        // a watchpoint or pause-at-cycle interrupts it.
        stalemateHintDismissed = true
        stasisAcknowledged = true
        cancelRun()
        phase = .running
        startRunLoop(toEnd: true)
    }

    /// Wait for this particular recording, even if a restart installs a new session.
    func finishRecording() async -> RoundOutcome? {
        runToEnd()
        await runTask?.value
        return engine?.outcome
    }

    // MARK: - Learning layer

    /// Watched cells that do NOT pause the run (monitors, not tripwires).
    public private(set) var mutedWatchCells: Set<Int> = []

    public func toggleWatch(_ address: Int) {
        if watchedCells.contains(address) {
            watchedCells.remove(address)
            mutedWatchCells.remove(address)
        } else {
            guard address >= 0, address < config.coreSize else { return }
            watchedCells.insert(address)  // new watchpoints pause by default
        }
    }

    /// Per-watchpoint pause toggle: armed (pauses on write) ⇄ monitoring only.
    public func toggleWatchPause(_ address: Int) {
        guard watchedCells.contains(address) else { return }
        if mutedWatchCells.contains(address) {
            mutedWatchCells.remove(address)
        } else {
            mutedWatchCells.insert(address)
        }
    }

    public func isWatchPausing(_ address: Int) -> Bool {
        watchedCells.contains(address) && !mutedWatchCells.contains(address)
    }

    /// Watchpoints that will actually pause the run.
    public var armedWatchCells: Set<Int> {
        watchedCells.subtracting(mutedWatchCells)
    }

    public func clearWatchpoints() {
        watchedCells.removeAll()
        mutedWatchCells.removeAll()
    }

    /// From the Watch list: pin a cell and flash a ring at it on the grid.
    public func revealCell(_ address: Int) {
        guard let engine, engine.core.indices.contains(address) else { return }
        pinnedCell = address
        let owner = provenance(of: address)?.warrior ?? selectedWarrior
        render.pulse(addresses: [address], warrior: owner, at: now())
    }

    /// Poke-the-core: overwrite one cell at the current position. Discards
    /// the forward segment (branch), keeps everything up to here scrubbable.
    public func poke(address: Int, instruction: Instruction) {
        guard let rules = engine?.config, phase == .loaded || phase == .paused else { return }
        let address = rules.norm(address)
        let before = engine!.core[address]
        engine!.poke(address: address, instruction: instruction)
        // Use the engine's normalised fields. Applying an equivalent instruction
        // must leave the future, provenance and post-mortem intact.
        let after = engine!.core[address]
        guard after != before else { return }
        recorder.truncate(to: position)
        recorder.recordPoke(
            step: position, address: address, before: before,
            after: after, engineAfter: engine!)
        // Exploring the previous outcome doesn't dismiss a new branch's result.
        roundEndAcknowledged = false
        // Branching erases only deaths in the discarded future.
        if let death = recorder.eliminations.last {
            buildPostMortem(warrior: death.warrior, fatalStep: death.step - 1)
        } else {
            postMortem = nil
        }
        refreshAfterTimeTravel()
    }

    /// The latest modification of a cell: a warrior's core write or a user
    /// poke. `step` is a record index for writes (visible from position
    /// step + 1) and a position for pokes (visible from position step).
    public enum CellProvenance: Equatable, Sendable {
        case write(warrior: WarriorID, cycle: Int, step: Int)
        case poke(cycle: Int, step: Int)

        /// nil for pokes — the user isn't a warrior.
        public var warrior: WarriorID? {
            if case .write(let warrior, _, _) = self { return warrior }
            return nil
        }
    }

    /// Provenance for the inspector: who last modified this cell — warrior
    /// write or user poke — as of the viewed position. nil = untouched
    /// (background or original code).
    public func provenance(of address: Int) -> CellProvenance? {
        guard let engine, engine.core.indices.contains(address) else { return nil }
        return lastModification(of: address, asOf: position)
    }

    /// Latest modifier of `address` as of `limit`: core writes at record
    /// indices < limit, pokes at steps ≤ limit. A poke at step s happens
    /// after records[0..<s], so it supersedes a write at index i iff s > i.
    private func lastModification(of address: Int, asOf limit: Int) -> CellProvenance? {
        let write = recorder.lastWrite(at: address, before: limit)
        if let poke = recorder.lastPoke(at: address, atOrBefore: limit),
           poke.step > (write ?? -1) {
            return .poke(cycle: poke.cycle, step: poke.step)
        }
        guard let write else { return nil }
        let record = recorder.records[write]
        return .write(warrior: record.warrior, cycle: record.cycle, step: write)
    }

    public func jumpToKill() {
        guard let postMortem else { return }
        seek(to: postMortem.fatalStep + 1)
    }

    public func jumpToPlant() {
        guard let postMortem else { return }
        if let planted = postMortem.plantedStep {
            seek(to: planted + 1)
        } else if let poked = postMortem.pokedStep {
            seek(to: poked)  // pokes at a step are already applied there
        }
    }

    /// To the moment the redirecting cell was rewritten (the hijack's plant).
    public func jumpToHijack() {
        guard let postMortem else { return }
        if let step = postMortem.hijackStep {
            seek(to: step + 1)
        } else if let poked = postMortem.hijackPokedStep {
            seek(to: poked)  // pokes at a step are already applied there
        }
    }

    public struct ParseFailure: Error, Sendable {
        public let message: String
    }

    /// Which warrior's original load span contains this address, and where
    /// in its code — the wrap-safe cell→(warrior, offset) map.
    public func codeOrigin(of address: Int) -> (warrior: WarriorID, offset: Int)? {
        guard initialOwners.indices.contains(address) else { return nil }
        let id = Int(initialOwners[address])
        guard slots.indices.contains(id), let load = slots[id].loadAddress else { return nil }
        return (id, config.norm(address - load))
    }

    /// Which warrior's original load span contains this address, if any —
    /// distinguishes "died on its own code" from "jumped into empty core".
    public func originalCodeOwner(of address: Int) -> WarriorID? {
        codeOrigin(of: address)?.warrior
    }

    /// The source line that produced the instruction loaded at `address` —
    /// describes the LOADED origin, true regardless of later buffer edits.
    /// nil outside all spans or when the line table is unavailable.
    public func sourceSite(of address: Int) -> (warrior: WarriorID, line: Int)? {
        guard let (warrior, offset) = codeOrigin(of: address),
              let assembled = slots[warrior].assembled,
              offset < assembled.sourceLines.count else { return nil }
        return (warrior, assembled.sourceLines[offset])
    }

    /// Gate for the Show button and the cursor glow: the buffer must still
    /// be the text that produced the loaded core image. `engine != nil` is
    /// load-bearing — a failed placement refreshes `assembled` but ends in
    /// failLoad, which nils the engine.
    public func sourceMappingIsCurrent(_ warrior: WarriorID) -> Bool {
        slots.indices.contains(warrior)
            && slots[warrior].loadAddress != nil
            && !slots[warrior].isEdited
            && engine != nil
    }

    // MARK: - Source ↔ cell affordances

    /// A cell→editor reveal (consumed by EditorPane). Monotonic id: a bare
    /// (warrior, line) would collapse repeat reveals of the same cell.
    public struct EditorRevealRequest: Equatable, Sendable {
        public let id: Int
        public let warrior: Int
        /// 1-based source line.
        public let line: Int
    }
    public var editorReveal: EditorRevealRequest? = nil
    private var revealCounter = 0

    /// From the Cell inspector's Show button (mirrors revealCell): select
    /// the warrior, drop out of the assembled view (the source editor
    /// doesn't exist there), and ask the editor to scroll-and-flash.
    public func revealSource(of address: Int) {
        guard let site = sourceSite(of: address),
              sourceMappingIsCurrent(site.warrior) else { return }
        selectedWarrior = site.warrior
        showAssembledView = false
        // The editor suppresses selection callbacks for programmatic moves.
        // Update the caret-to-core mapping in the same transaction.
        sourceCursorLine = site.line
        revealCounter += 1
        editorReveal = EditorRevealRequest(
            id: revealCounter, warrior: site.warrior, line: site.line)
    }

    /// 1-based caret line in the source editor (reported by RedcodeEditor).
    public var sourceCursorLine: Int? = nil

    /// A FOR block can emit several cells for one source line. Prefer the
    /// cell being inspected, then the first copy that survived placement.
    public var cursorGlowAddress: Int? {
        guard !showAssembledView, !battleFocusMode,
              let line = sourceCursorLine,
              slots.indices.contains(selectedWarrior),
              sourceMappingIsCurrent(selectedWarrior),
              let assembled = slots[selectedWarrior].assembled,
              let load = slots[selectedWarrior].loadAddress
        else { return nil }
        if let pinnedCell, let site = sourceSite(of: pinnedCell),
           site.warrior == selectedWarrior, site.line == line {
            return pinnedCell
        }
        for (offset, sourceLine) in assembled.sourceLines.enumerated() where sourceLine == line {
            let address = config.norm(load + offset)
            if originalCodeOwner(of: address) == selectedWarrior { return address }
        }
        return nil
    }

    /// Parse a single Redcode instruction line (the poke editor).
    public func parseInstruction(_ text: String) -> Result<Instruction, ParseFailure> {
        let result = Assembler.assemble(
            text, config: config, warriorCount: slots.count, rounds: replay?.rounds ?? 1)
        guard let warrior = result.warrior, warrior.code.count == 1 else {
            let message = result.errors.first?.message ?? "must be exactly one instruction"
            return .failure(ParseFailure(message: message))
        }
        return .success(warrior.code[0])
    }

    private func buildPostMortem(warrior: WarriorID, fatalStep: Int) {
        guard postMortem?.fatalStep != fatalStep else { return }
        guard fatalStep >= 0, fatalStep < recorder.records.count else { return }
        let fatal = recorder.records[fatalStep]
        var fatalPC = fatal.pc
        var cause: DeathCause = .executedDAT
        for event in fatal.events {
            if case .processDied(warrior, let pc, let deathCause) = event {
                fatalPC = pc
                cause = deathCause
            }
        }
        var plantedStep: Int? = nil
        var plantedBy: WarriorID? = nil
        var pokedStep: Int? = nil
        switch lastModification(of: fatalPC, asOf: fatalStep) {
        case .write(let writer, _, let step):
            plantedStep = step
            plantedBy = writer
        case .poke(_, let step):
            pokedStep = step
        case nil:
            break
        }
        // Elimination empties a FIFO, so the final task is exactly the
        // last successful enqueue. Siblings may have died in between.
        // The first task of a warrior has no enqueue event.
        var hijackPC: Int? = nil
        var hijackInstruction: Instruction? = nil
        var hijackStep: Int? = nil
        var hijackedBy: WarriorID? = nil
        var hijackPokedStep: Int? = nil
        func redirectStep() -> Int? {
            for index in (0..<fatalStep).reversed() {
                let record = recorder.records[index]
                guard record.warrior == warrior else { continue }
                // SPL queues the parent and then, if there's room, its child.
                // A modified instruction that fell through is not a redirect.
                for event in record.events.reversed() {
                    if case .taskQueued(_, let pc, let reason) = event {
                        return pc == fatalPC && reason != .continuation ? index : nil
                    }
                }
            }
            return nil
        }
        if let previous = redirectStep() {
            let record = recorder.records[previous]
            switch lastModification(of: record.pc, asOf: previous) {
            case .write(let writer, _, let step):
                let selfWrite = writer == warrior
                let fatalUnexplained = plantedStep == nil && pokedStep == nil
                    && originalCodeOwner(of: fatalPC) == nil
                if !selfWrite || fatalUnexplained {
                    hijackPC = record.pc
                    hijackInstruction = record.instruction
                    hijackStep = step
                    hijackedBy = writer
                }
            case .poke(_, let step):
                hijackPC = record.pc
                hijackInstruction = record.instruction
                hijackPokedStep = step
            case nil:
                break
            }
        }
        var trail: [Int] = []
        var index = fatalStep
        while index >= 0 && trail.count < 20 {
            if recorder.records[index].warrior == warrior {
                trail.append(recorder.records[index].pc)
            }
            index -= 1
        }
        postMortem = PostMortem(
            warrior: warrior, cycle: fatal.cycle, cause: cause,
            fatalStep: fatalStep, fatalPC: fatalPC,
            plantedStep: plantedStep, plantedBy: plantedBy, pokedStep: pokedStep,
            hijackPC: hijackPC, hijackInstruction: hijackInstruction,
            hijackStep: hijackStep, hijackedBy: hijackedBy,
            hijackPokedStep: hijackPokedStep,
            trail: trail.reversed())
    }

    // MARK: - Movement internals

    private func now() -> Double { Date().timeIntervalSinceReferenceDate }

    /// Advance exactly one step, replaying below the tip, appending at it,
    /// and applying any pokes recorded at the new position.
    private func stepForwardOne() -> StepRecord? {
        if isAtTip && recorder.atCapacity {
            pause()
            loadError = "Recording limit reached. Rewind to explore this battle or reset to start again."
            return nil
        }
        guard let record = engine?.step() else { return nil }
        if position < recorder.tip {
            assert(record == recorder.records[position], "replay diverged from history")
        } else {
            recorder.append(record, engineAfter: engine!)
        }
        position += 1
        for poke in recorder.pokes(at: position) {
            engine!.poke(address: poke.address, instruction: poke.after)
        }
        return record
    }

    private func stepBackOne() {
        guard position > 0 else { return }
        for poke in recorder.pokes(at: position).reversed() {
            engine!.poke(address: poke.address, instruction: poke.before)
        }
        engine!.unstep(recorder.records[position - 1])
        position -= 1
    }

    private func restoreSnapshotAndReplay(to target: Int) {
        let snapshot = recorder.latestSnapshot(atOrBefore: target)
        engine = snapshot.engine
        position = snapshot.step
        while position < target {
            guard stepForwardOne() != nil else { break }
        }
    }

    /// Batched forward execution with per-step pause-condition checks
    /// (ui-spec §4.4). Cheap int compares on the fast path.
    private func executeSteps(
        maxSteps: Int, deadline: ContinuousClock.Instant? = nil, checkTriggers: Bool,
        stopAtBoundary: Bool = false
    ) -> [StepRecord] {
        // A target of zero, or one already reached before playback starts,
        // is a one-shot pause without consuming another instruction.
        if checkTriggers, let target = pauseAtCycle, viewedCycle >= target {
            pauseAtCycle = nil
            pause()
            return []
        }
        var batch: [StepRecord] = []
        let armed = armedWatchCells
        let watchActive = checkTriggers && !armed.isEmpty
        var steps = 0
        var clockCheck = 0
        while steps < maxSteps {
            let aliveBefore = engine!.aliveCount
            guard let record = stepForwardOne() else { break }
            batch.append(record)
            steps += 1
            if checkTriggers {
                // StepRecord.cycle names the instruction just executed. The
                // engine cycle names the next turn, including a rotated start.
                let reached = pauseAtCycle.map { viewedCycle >= $0 } ?? false
                if reached { pauseAtCycle = nil }
                if engine!.aliveCount < aliveBefore {
                    // "Pause on elimination" controls playback and focus.
                    // The inspector still needs the explanation when off.
                    buildPostMortem(warrior: record.warrior, fatalStep: position - 1)
                    if pauseOnElimination {
                        inspectorTab = .postMortem
                        cancelRun()
                        phase = .paused
                        break
                    }
                }
                if watchActive {
                    var hit: Int? = nil
                    for event in record.events {
                        if case .coreWrite(let address, _, _, _) = event,
                           armed.contains(address) { hit = address }
                    }
                    if let hit {
                        cancelRun()
                        phase = .paused
                        pinnedCell = hit
                        inspectorTab = .cell
                        break
                    }
                }
                if reached {
                    pause()
                    break
                }
            }
            // Stasis check at exact 64-cycle boundaries, only while appending
            // fresh history at the tip (replays and rewinds are excluded).
            if detectStasis, !stasisDone, !stasisAcknowledged, engine!.aliveCount > 1, position == recorder.tip,
               engine!.cycle >= stasisTargetCycle, engine!.outcome == nil {
                if performStasisCheck() { break }
            }
            if stopAtBoundary, viewedCycle != record.cycle { break }
            if let deadline {
                clockCheck += 1
                if clockCheck % 2_048 == 0, ContinuousClock.now >= deadline { break }
            }
        }
        return batch
    }

    // MARK: - Stasis detection

    private func resetStasisDetection() {
        stasisReference = nil
        stasisReferenceCycle = 0
        stasisPower = 64
        stasisTargetCycle = 64
        stasisDone = false
        stasisInfo = nil
        stasisAcknowledged = false
    }

    /// States compared modulo the cycle counter: equal (core, queues, alive,
    /// P-space, whose turn) means the future evolution is identical, since
    /// nothing in the semantics reads the cycle number. Returns true when
    /// stasis fired (caller stops the batch).
    private func performStasisCheck() -> Bool {
        guard let engine else { return false }
        let cycle = engine.cycle
        stasisTargetCycle = cycle + 64
        guard let reference = stasisReference else {
            stasisReference = engine
            stasisReferenceCycle = cycle
            return false
        }
        if statesMatch(reference, engine) {
            stasisInfo = StasisInfo(firstCycle: stasisReferenceCycle, repeatCycle: cycle)
            stasisDone = true
            cancelRun()
            if phase == .running { phase = .paused }
            return true
        }
        if cycle - stasisReferenceCycle >= stasisPower {
            stasisReference = engine
            stasisReferenceCycle = cycle
            stasisPower *= 2
        }
        return false
    }

    private func statesMatch(_ a: Engine, _ b: Engine) -> Bool {
        a.nextWarrior == b.nextWarrior
            && a.alive == b.alive
            && a.queues == b.queues
            && a.pspaces == b.pspaces
            && a.core == b.core
    }

    /// Per-warrior "who is really running whom" summary for tie/stasis
    /// banners: surviving process count, how much original code is intact,
    /// and whose writes the warrior is currently executing.
    public struct ConversionReport: Equatable, Sendable {
        public let warrior: WarriorID
        public let processes: Int
        public let intactCells: Int
        public let totalCells: Int
        public enum NextCode: Equatable, Sendable {
            case eliminated, userEdit, untouched, original(WarriorID), write(WarriorID)
        }
        public let nextCode: NextCode
        public var executingCodeWrittenBy: WarriorID? {
            if case .write(let id) = nextCode { return id }
            return nil
        }
    }

    public func conversionReports() -> [ConversionReport] {
        guard let engine else { return [] }
        return slots.compactMap { slot in
            guard let assembled = slot.assembled, let load = slot.loadAddress else { return nil }
            let intact = assembled.code.indices.filter { offset in
                engine.core[config.norm(load + offset)] == assembled.code[offset]
            }.count
            let nextCode: ConversionReport.NextCode
            if let front = engine.queues[slot.id].front {
                switch provenance(of: front) {
                case .write(let author, _, _): nextCode = .write(author)
                case .poke: nextCode = .userEdit
                case nil:
                    if let id = originalCodeOwner(of: front) { nextCode = .original(id) }
                    else { nextCode = .untouched }
                }
            } else {
                nextCode = .eliminated
            }
            return ConversionReport(
                warrior: slot.id,
                processes: engine.queues[slot.id].count,
                intactCells: intact,
                totalCells: assembled.code.count,
                nextCode: nextCode)
        }
    }

    private func startRunLoop(toEnd: Bool) {
        sampleStart = .now
        sampleSteps = 0
        recentRate = 0
        runTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.phase == .running else { break }
                if toEnd {
                    let batch = self.executeSteps(
                        maxSteps: 50_000,
                        deadline: ContinuousClock.now.advanced(by: .milliseconds(10)),
                        checkTriggers: true)
                    self.ingestForward(batch)
                    self.settlePhaseAfterMove(wasRunning: true)
                    if self.phase != .running { break }
                    await Task.yield()
                } else {
                    self.tickFrame()
                    if self.phase != .running { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        }
    }

    func cancelRun() {
        runTask?.cancel()
        runTask = nil
    }

    // A single playback tick, also used for frame-accurate preview captures.
    func tickFrame() {
        guard engine != nil else { return }
        var batch: [StepRecord] = []
        if let speed = Self.speedDetents[speedIndex] {
            stepDebt += speed / 60.0
            let budget = min(Int(stepDebt), 250_000)
            stepDebt -= Double(budget)
            if budget > 0 {
                batch = executeSteps(maxSteps: budget, checkTriggers: true)
            }
        } else {
            batch = executeSteps(
                maxSteps: 250_000,
                deadline: ContinuousClock.now.advanced(by: .milliseconds(8)),
                checkTriggers: true)
        }
        ingestForward(batch)
        settlePhaseAfterMove(wasRunning: true)
    }

    private func ingestForward(_ batch: [StepRecord]) {
        guard !batch.isEmpty else { return }
        totalSteps += batch.count
        if isRunning {
            sampleSteps += batch.count
            let instant = ContinuousClock.now
            let elapsed = sampleStart.duration(to: instant)
            if elapsed >= .milliseconds(200) {
                recentRate = Double(sampleSteps) / (elapsed / .seconds(1))
                sampleStart = instant
                sampleSteps = 0
            }
        }
        render.apply(batch, at: now())
        // A replay can cross an edit between instructions. Only override
        // the batch colour if no later warrior write superseded the edit.
        for edit in recorder.pokes where edit.step > position - batch.count && edit.step <= position {
            if edit.step > (recorder.lastWrite(at: edit.address, before: position) ?? -1) {
                render.markUserEdit(at: edit.address)
            }
        }
        lastRecord = batch.last
    }

    private func settlePhaseAfterMove(wasRunning: Bool) {
        if engine?.outcome != nil, isAtTip {
            cancelRun()
            phase = .ended
        } else if phase == .running, wasRunning {
            // still running
        } else if phase != .setup, phase != .running {
            phase = .paused
        }
    }

    /// After any backward move, seek, or poke: rebuild the render state for
    /// the viewed moment and settle phase/decode state.
    private func refreshAfterTimeTravel() {
        guard let engine else { return }
        var owners = initialOwners
        let provenanceOwners = recorder.owners(at: position, coreSize: config.coreSize)
        for index in owners.indices where provenanceOwners[index] != -1 {
            owners[index] = provenanceOwners[index]
        }
        let last = position > 0 ? recorder.records[position - 1] : nil
        render.rebuildForScrub(
            owners: owners,
            execPC: last?.pc, execWarrior: last?.warrior,
            at: now())
        // Time travel invalidates forward-progress tracking; detection
        // re-arms from wherever the user resumes. The stalemate hint's
        // dismissal re-arms too: a poke branch discards the very future the
        // dismissal was about (mirrors stasisAcknowledged).
        resetStasisDetection()
        stalemateHintDismissed = false
        lastRecord = last
        phase = engine.outcome != nil && isAtTip ? .ended : .paused
        if phase == .paused && position == 0 && recorder.tip == 0 {
            phase = .loaded
        }
    }
}
