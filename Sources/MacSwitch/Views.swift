import AppKit
import ServiceManagement
import SleepHelperCore
import SwiftUI

enum DashboardLayout {
    static let width: CGFloat = 326
    static let minHeight: CGFloat = 278
    static let maxHeight: CGFloat = 438
    static let cornerRadius: CGFloat = 18
    static let coordinateSpaceName = "MacSwitchDashboardCoordinateSpace"
    static let reorderHysteresis: CGFloat = 4

    static func size(visibleCount: Int, visibleModeCount: Int = 0, showsError: Bool) -> NSSize {
        NSSize(width: width, height: height(visibleCount: visibleCount, visibleModeCount: visibleModeCount, showsError: showsError))
    }

    static func height(visibleCount: Int, visibleModeCount: Int = 0, showsError: Bool) -> CGFloat {
        let clampedVisibleCount = max(visibleCount, 1)
        let headerHeight: CGFloat = 48
        let footerHeight: CGFloat = 44
        let rowHeight: CGFloat = 49
        let modesHeight: CGFloat = visibleModeCount > 0 ? 43 : 0
        let errorHeight: CGFloat = showsError ? 50 : 0
        let contentHeight = headerHeight + footerHeight + modesHeight + CGFloat(clampedVisibleCount) * rowHeight + errorHeight + 12
        return min(maxHeight, max(minHeight, ceil(contentHeight)))
    }
}

struct DashboardView: View {
    @ObservedObject var store: SwitchStore
    @State private var dashboardVisualKinds: [SwitchKind] = []
    @State private var dashboardDragState: DashboardDragState?
    @State private var dashboardQuickMenuKind: SwitchKind?
    @State private var dashboardQuickMenuOpeningEventNumber: Int?
    @State private var dashboardRowFrames: [SwitchKind: CGRect] = [:]
    @State private var dashboardQuickMenuSizes: [SwitchKind: CGSize] = [:]

    private var panelSize: NSSize {
        DashboardLayout.size(
            visibleCount: store.visibleKinds.count,
            visibleModeCount: store.visibleModes.count,
            showsError: store.lastError != nil
        )
    }

    private var activeCount: Int {
        store.visibleKinds.filter { store.snapshots[$0]?.isOn == true }.count
    }

    private var dashboardDisplayKinds: [SwitchKind] {
        let visibleKinds = store.visibleKinds
        guard dashboardVisualKinds.count == visibleKinds.count,
              Set(dashboardVisualKinds) == Set(visibleKinds)
        else { return visibleKinds }
        return dashboardVisualKinds
    }

    var body: some View {
        VStack(spacing: 0) {
            DashboardHeader(store: store, activeCount: activeCount)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .background(DashboardBandBackground(placement: .header))

            Rectangle()
                .fill(DashboardColors.separator)
                .frame(height: 1)

            Group {
                if store.visibleKinds.isEmpty {
                    EmptyDashboardView(store: store)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            if !store.visibleModes.isEmpty {
                                DashboardModesStrip(store: store)
                                    .padding(.bottom, 4)
                            }

                            ForEach(Array(dashboardDisplayKinds.enumerated()), id: \.element.id) { index, kind in
                                DashboardReorderRow(
                                    kind: kind,
                                    store: store,
                                    showsSeparator: index < dashboardDisplayKinds.count - 1,
                                    isDragging: dashboardDragState?.kind == kind,
                                    isPlaceholder: dashboardDragState?.kind == kind,
                                    quickMenuKind: $dashboardQuickMenuKind,
                                    quickMenuOpeningEventNumber: $dashboardQuickMenuOpeningEventNumber,
                                    dragChanged: { value in
                                        updateDashboardDrag(kind: kind, value: value)
                                    },
                                    dragEnded: { value in
                                        finishDashboardDrag(kind: kind, value: value)
                                    }
                                )
                            }
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 7)
                        .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.88, blendDuration: 0.06), value: dashboardVisualKinds)
                        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: store.visibleKinds)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            if let error = store.lastError {
                DashboardErrorBanner(message: error, store: store)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 7)
            }

            FooterBar(store: store)
        }
        .frame(width: panelSize.width, height: panelSize.height)
        .background {
            DashboardBackdrop()
        }
        .compositingGroup()
        .clipShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous)
                .stroke(DashboardColors.border, lineWidth: 1)
        )
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous)
                .stroke(DashboardColors.highlight, lineWidth: 1)
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            if let dragState = dashboardDragState {
                DashboardFloatingDragRow(
                    kind: dragState.kind,
                    store: store,
                    initialFrame: dragState.initialFrame,
                    translationY: dragState.translationY
                )
                .zIndex(35)
            }
        }
        .overlay(alignment: .topLeading) {
            if let kind = dashboardQuickMenuKind,
               let rowFrame = dashboardRowFrames[kind] {
                DashboardQuickMenuDismissLayer {
                    closeQuickMenu()
                }
                .ignoredEventNumber(dashboardQuickMenuOpeningEventNumber)
                .rightClickPassthrough(rowFrames: dashboardRowFrames, panelHeight: panelSize.height)
                .frame(width: panelSize.width, height: panelSize.height)
                .zIndex(39)

                DashboardRowQuickMenu(
                    kind: kind,
                    store: store,
                    hideDisabledReason: hideFromMenuDisabledReason(for: kind),
                    availableHeight: panelSize.height - 20,
                    configure: {
                        closeQuickMenu()
                        openSettingsDetail(for: kind)
                    },
                    hideFromMenu: {
                        closeQuickMenu()
                        store.setEnabled(kind, false)
                    },
                    dismiss: closeQuickMenu
                )
                .position(quickMenuPosition(for: rowFrame, kind: kind))
                .transition(.opacity)
                .zIndex(40)
            }
        }
        .coordinateSpace(name: DashboardLayout.coordinateSpaceName)
        .onPreferenceChange(DashboardQuickMenuSizePreferenceKey.self) { sizes in
            MainActor.assumeIsolated { dashboardQuickMenuSizes.merge(sizes) { _, new in new } }
        }
        .onPreferenceChange(DashboardRowFramePreferenceKey.self) { frames in
            MainActor.assumeIsolated {
                dashboardRowFrames = frames
            }
        }
        .shadow(color: .black.opacity(0.14), radius: 24, y: 12)
        .environment(\.locale, Locale(identifier: store.effectiveLanguage.localeIdentifier))
        .onAppear {
            syncDashboardVisualKinds(with: store.visibleKinds)
        }
        .onChange(of: store.visibleKinds) { _, visibleKinds in
            if let dashboardQuickMenuKind, !visibleKinds.contains(dashboardQuickMenuKind) {
                self.dashboardQuickMenuKind = nil
            }
            guard dashboardDragState == nil else { return }
            syncDashboardVisualKinds(with: visibleKinds)
        }
        .onReceive(NotificationCenter.default.publisher(for: .resetMacSwitchDashboardTransientState)) { _ in
            resetTransientState()
        }
    }

    private func quickMenuPosition(for rowFrame: CGRect, kind: SwitchKind) -> CGPoint {
        let size = dashboardQuickMenuSizes[kind] ?? DashboardRowQuickMenu.size(for: kind, availableHeight: panelSize.height - 20)
        let halfWidth = size.width / 2
        let halfHeight = size.height / 2
        let x = min(
            panelSize.width - halfWidth - 10,
            max(halfWidth + 10, rowFrame.maxX - halfWidth - 4)
        )
        // Reserve expansion space below the title so Custom can open without moving the menu header.
        let maximumHeight = min(DashboardRowQuickMenu.maximumHeight(for: kind), panelSize.height - 20)
        let top = min(panelSize.height - maximumHeight - 10, max(10, rowFrame.minY - 6))
        let y = top + halfHeight
        return CGPoint(x: x, y: y)
    }

    private func hideFromMenuDisabledReason(for kind: SwitchKind) -> String? {
        if store.visibleKinds.count <= 1 {
            return "Keep at least one item"
        }
        if store.isCustomizationBusy(kind) {
            return "Finish current action first"
        }
        return nil
    }

    private func openSettingsDetail(for kind: SwitchKind) {
        store.preferredCustomizeKind = kind
        store.preferredPreferencesTab = "customize"
        NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
        store.clearLastError()
    }

    private func closeQuickMenu() {
        withAnimation(.easeOut(duration: 0.10)) {
            dashboardQuickMenuKind = nil
            dashboardQuickMenuOpeningEventNumber = nil
        }
    }

    private func syncDashboardVisualKinds(with visibleKinds: [SwitchKind]) {
        guard dashboardDragState == nil else { return }
        dashboardVisualKinds = visibleKinds
    }

    private func updateDashboardDrag(kind: SwitchKind, value: DragGesture.Value) {
        let visibleKinds = store.visibleKinds
        guard visibleKinds.contains(kind) else { return }

        if dashboardVisualKinds.count != visibleKinds.count || Set(dashboardVisualKinds) != Set(visibleKinds) {
            dashboardVisualKinds = visibleKinds
        }

        let dragState: DashboardDragState
        if let activeDragState = dashboardDragState {
            guard activeDragState.kind == kind else { return }
            dragState = activeDragState
        } else {
            let initialOrder = dashboardDisplayKinds
            let measuredFrames = dashboardRowFrames
            guard let initialFrame = measuredFrames[kind] else { return }
            let rowHeights = Dictionary(uniqueKeysWithValues: initialOrder.map { candidate in
                (candidate, ControlRow.rowHeight(for: store.snapshots[candidate] ?? .off))
            })
            let frozenFrames = DashboardReorderGeometry.completedFrames(
                orderedKinds: initialOrder,
                measuredFrames: measuredFrames,
                rowHeights: rowHeights,
                anchorKind: kind
            )
            dragState = DashboardDragState(
                kind: kind,
                initialOrder: initialOrder,
                frozenFrames: frozenFrames,
                initialFrame: initialFrame,
                translationY: 0,
                targetIndex: initialOrder.firstIndex(of: kind) ?? 0
            )
        }
        let translatedDragState = dragState.withTranslation(value.translation.height)
        let updatedDragState = translatedDragState.withTargetIndex(
            DashboardReorderGeometry.insertionIndex(
                using: translatedDragState,
                hysteresis: DashboardLayout.reorderHysteresis
            )
        )
        dashboardDragState = updatedDragState

        dashboardQuickMenuKind = nil
        dashboardQuickMenuOpeningEventNumber = nil

        let currentOrder = dashboardVisualKinds
        let reordered = DashboardReorderGeometry.reorderedKinds(using: updatedDragState)
        guard reordered != currentOrder else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.88, blendDuration: 0.06)) {
            dashboardVisualKinds = reordered
        }
    }

    private func finishDashboardDrag(kind: SwitchKind, value: DragGesture.Value) {
        updateDashboardDrag(kind: kind, value: value)

        let finalOrder = dashboardDisplayKinds
        withAnimation(.interactiveSpring(response: 0.20, dampingFraction: 0.90, blendDuration: 0.05)) {
            dashboardDragState = nil
            dashboardVisualKinds = finalOrder
        }

        DispatchQueue.main.async {
            guard dashboardDragState == nil,
                  dashboardVisualKinds == finalOrder,
                  Set(finalOrder) == Set(store.visibleKinds)
            else { return }
            store.setVisibleOrder(finalOrder)
            syncDashboardVisualKinds(with: store.visibleKinds)
        }
    }

    private func resetTransientState() {
        dashboardDragState = nil
        dashboardVisualKinds = store.visibleKinds
        dashboardQuickMenuKind = nil
        dashboardQuickMenuOpeningEventNumber = nil
    }
}

private struct DashboardReorderRow: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    let showsSeparator: Bool
    let isDragging: Bool
    let isPlaceholder: Bool
    @Binding var quickMenuKind: SwitchKind?
    @Binding var quickMenuOpeningEventNumber: Int?
    let dragChanged: (DragGesture.Value) -> Void
    let dragEnded: (DragGesture.Value) -> Void

    var body: some View {
        ControlRow(
            kind: kind,
            store: store,
            showsSeparator: showsSeparator,
            isDragging: isDragging,
            reportsFrame: true,
            quickMenuKind: $quickMenuKind,
            quickMenuOpeningEventNumber: $quickMenuOpeningEventNumber,
            dragChanged: dragChanged,
            dragEnded: dragEnded
        )
        .contentShape(Rectangle())
        .opacity(isPlaceholder ? 0 : 1)
        .zIndex(quickMenuKind == kind ? 20 : isDragging ? 10 : 0)
        .accessibilityAction(named: Text("Move Up")) {
            move(by: -1)
        }
        .accessibilityAction(named: Text("Move Down")) {
            move(by: 1)
        }
    }

    private func move(by offset: Int) {
        var order = store.visibleKinds
        guard let index = order.firstIndex(of: kind) else { return }
        let destination = index + offset
        guard order.indices.contains(destination) else { return }
        order.swapAt(index, destination)
        store.setVisibleOrder(order)
    }
}

private struct DashboardFloatingDragRow: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    let initialFrame: CGRect
    let translationY: CGFloat

    var body: some View {
        ControlRow(
            kind: kind,
            store: store,
            showsSeparator: false,
            isDragging: true,
            reportsFrame: false,
            quickMenuKind: Binding<SwitchKind?>.constant(nil),
            quickMenuOpeningEventNumber: Binding<Int?>.constant(nil),
            dragChanged: { _ in },
            dragEnded: { _ in }
        )
        .frame(width: initialFrame.width, height: initialFrame.height)
        .position(x: initialFrame.midX, y: initialFrame.midY + translationY)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 7)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

struct DashboardDragState: Equatable {
    let kind: SwitchKind
    let initialOrder: [SwitchKind]
    let frozenFrames: [SwitchKind: CGRect]
    let initialFrame: CGRect
    let translationY: CGFloat
    let targetIndex: Int

    func withTranslation(_ translationY: CGFloat) -> DashboardDragState {
        DashboardDragState(
            kind: kind,
            initialOrder: initialOrder,
            frozenFrames: frozenFrames,
            initialFrame: initialFrame,
            translationY: translationY,
            targetIndex: targetIndex
        )
    }

    func withTargetIndex(_ targetIndex: Int) -> DashboardDragState {
        DashboardDragState(
            kind: kind,
            initialOrder: initialOrder,
            frozenFrames: frozenFrames,
            initialFrame: initialFrame,
            translationY: translationY,
            targetIndex: targetIndex
        )
    }
}

enum DashboardReorderGeometry {
    static func completedFrames(
        orderedKinds: [SwitchKind],
        measuredFrames: [SwitchKind: CGRect],
        rowHeights: [SwitchKind: CGFloat],
        anchorKind: SwitchKind
    ) -> [SwitchKind: CGRect] {
        guard let anchorIndex = orderedKinds.firstIndex(of: anchorKind),
              let anchorFrame = measuredFrames[anchorKind]
        else { return [:] }

        var completed: [SwitchKind: CGRect] = [anchorKind: anchorFrame]

        if anchorIndex > 0 {
            for index in stride(from: anchorIndex - 1, through: 0, by: -1) {
                let kind = orderedKinds[index]
                if let measured = measuredFrames[kind] {
                    completed[kind] = measured
                    continue
                }
                guard let nextFrame = completed[orderedKinds[index + 1]] else { continue }
                let height = max(rowHeights[kind] ?? nextFrame.height, 1)
                completed[kind] = CGRect(
                    x: nextFrame.minX,
                    y: nextFrame.minY - height,
                    width: nextFrame.width,
                    height: height
                )
            }
        }

        if anchorIndex + 1 < orderedKinds.count {
            for index in (anchorIndex + 1)..<orderedKinds.count {
                let kind = orderedKinds[index]
                if let measured = measuredFrames[kind] {
                    completed[kind] = measured
                    continue
                }
                guard let previousFrame = completed[orderedKinds[index - 1]] else { continue }
                let height = max(rowHeights[kind] ?? previousFrame.height, 1)
                completed[kind] = CGRect(
                    x: previousFrame.minX,
                    y: previousFrame.maxY,
                    width: previousFrame.width,
                    height: height
                )
            }
        }

        return completed
    }

    static func reorderedKinds(using dragState: DashboardDragState) -> [SwitchKind] {
        let otherKinds = dragState.initialOrder.filter { $0 != dragState.kind }
        var reordered = otherKinds
        reordered.insert(dragState.kind, at: min(max(dragState.targetIndex, 0), reordered.count))
        return reordered
    }

    static func insertionIndex(using dragState: DashboardDragState, hysteresis: CGFloat) -> Int {
        let rawIndex = rawInsertionIndex(using: dragState)
        guard !dragState.initialOrder.isEmpty else { return rawIndex }
        let currentIndex = min(max(dragState.targetIndex, 0), dragState.initialOrder.count - 1)
        guard rawIndex != currentIndex else { return rawIndex }

        let draggedCenterY = dragState.initialFrame.midY + dragState.translationY
        let otherKinds = dragState.initialOrder.filter { $0 != dragState.kind }
        guard !otherKinds.isEmpty else { return rawIndex }

        if rawIndex > currentIndex {
            let boundaryIndex = min(max(rawIndex - 1, 0), otherKinds.count - 1)
            if let frame = dragState.frozenFrames[otherKinds[boundaryIndex]],
               draggedCenterY < frame.midY + hysteresis {
                return currentIndex
            }
        } else {
            let boundaryIndex = min(max(rawIndex, 0), otherKinds.count - 1)
            if let frame = dragState.frozenFrames[otherKinds[boundaryIndex]],
               draggedCenterY > frame.midY - hysteresis {
                return currentIndex
            }
        }

        return rawIndex
    }

    private static func rawInsertionIndex(using dragState: DashboardDragState) -> Int {
        let draggedCenterY = dragState.initialFrame.midY + dragState.translationY
        let otherKinds = dragState.initialOrder.filter { $0 != dragState.kind }
        for (index, candidate) in otherKinds.enumerated() {
            guard let frame = dragState.frozenFrames[candidate] else { continue }
            if draggedCenterY < frame.midY {
                return index
            }
        }
        return otherKinds.count
    }
}

private struct DashboardRowFramePreferenceKey: PreferenceKey {
    static let defaultValue: [SwitchKind: CGRect] = [:]

    static func reduce(value: inout [SwitchKind: CGRect], nextValue: () -> [SwitchKind: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct EmptyDashboardView: View {
    let store: SwitchStore

    var body: some View {
        VStack(spacing: 11) {
            Image(systemName: "switch.2")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
                .frame(width: 58, height: 58)
                .background(DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(store.text(.noSwitchAdded))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.primary)

            Text(store.text(.selectSwitchPrompt))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(DashboardColors.subtleText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 210)

            Button {
                store.preferredPreferencesTab = "customize"
                NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
            } label: {
                Text(store.text(.customize))
                    .font(.system(size: 12.5, weight: .bold))
                    .frame(width: 112, height: 30)
                    .background(DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

private struct DashboardModesStrip: View {
    @ObservedObject var store: SwitchStore

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(store.visibleModes) { mode in
                    DashboardModeButton(
                        mode: mode,
                        isActive: store.isModeActive(mode.id),
                        isBusy: store.isModeBusy(mode),
                        isDisabled: store.isModeInteractionDisabled(mode),
                        action: {
                            store.toggleMode(mode)
                        }
                    )
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            DashboardModesMenu(store: store)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 34)
    }
}

private struct DashboardModesMenu: View {
    @ObservedObject var store: SwitchStore

    var body: some View {
        Menu {
            ForEach(store.visibleModes) { mode in
                Button {
                    store.toggleMode(mode)
                } label: {
                    Label(
                        mode.title,
                        systemImage: store.isModeActive(mode.id) ? "checkmark.circle.fill" : mode.symbolName
                    )
                }
                .disabled(store.isModeInteractionDisabled(mode))
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: activeMode?.symbolName ?? "square.stack.3d.up")
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 14)
                Text(activeMode?.compactTitle ?? store.text(.modes))
                    .font(.system(size: 10.8, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(store.visibleModes.count)")
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(activeMode == nil ? DashboardColors.subtleText : Color.accentColor)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 27)
            .background(DashboardColors.controlFill.opacity(0.88), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Choose a mode")
    }

    private var activeMode: SwitchModeDefinition? {
        store.visibleModes.first { store.isModeActive($0.id) }
    }
}

private struct DashboardModeButton: View {
    let mode: SwitchModeDefinition
    let isActive: Bool
    let isBusy: Bool
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Group {
                    if isBusy {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 10.5, weight: .bold))
                    }
                }
                .frame(width: 13, height: 13)
                Text(mode.compactTitle)
                    .font(.system(size: 10.6, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isActive ? Color.accentColor : DashboardColors.subtleText)
            .padding(.horizontal, 6)
            .frame(minWidth: 54, minHeight: 27)
            .background(
                Capsule()
                    .fill(backgroundFill)
            )
            .overlay(
                Capsule()
                    .stroke(borderFill, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isBusy ? 0.62 : 1)
        .help(mode.subtitle)
        .onHover { isHovering = $0 }
    }

    private var backgroundFill: Color {
        if isActive {
            return Color.accentColor.opacity(0.17)
        }
        if isHovering {
            return DashboardColors.controlHoverFill
        }
        return DashboardColors.controlFill.opacity(0.82)
    }

    private var borderFill: Color {
        isActive ? Color.accentColor.opacity(0.28) : Color.white.opacity(isHovering ? 0.26 : 0.16)
    }
}

private enum DashboardColors {
    static let border = Color.primary.opacity(0.095)
    static let highlight = Color.white.opacity(0.26)
    static let separator = Color.primary.opacity(0.055)
    static let headerFill = Color.white.opacity(0.10)
    static let footerFill = Color.white.opacity(0.08)
    static let rowFill = Color.clear
    static let rowHoverFill = Color.white.opacity(0.15)
    static let rowOnFill = Color.accentColor.opacity(0.12)
    static let rowDragFill = Color.accentColor.opacity(0.16)
    static let controlFill = Color.white.opacity(0.20)
    static let controlHoverFill = Color.white.opacity(0.30)
    static let subtleText = Color.secondary.opacity(0.88)
    static let windowVeil = Color(nsColor: .windowBackgroundColor).opacity(0.08)
    static let glassGlow = Color.white.opacity(0.14)
    static let bottomShade = Color.black.opacity(0.035)
}

private struct DashboardBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous)
                    .fill(DashboardColors.windowVeil)
            }
            .overlay {
                LinearGradient(
                    colors: [
                        DashboardColors.glassGlow.opacity(colorScheme == .dark ? 0.10 : 1),
                        Color.clear,
                        DashboardColors.bottomShade.opacity(colorScheme == .dark ? 0.25 : 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous))
            }
            .clipShape(RoundedRectangle(cornerRadius: DashboardLayout.cornerRadius, style: .continuous))
    }
}

private struct DashboardBandBackground: View {
    let placement: Placement

    enum Placement {
        case header
        case footer
    }

    var body: some View {
        ZStack {
            Color.clear
            LinearGradient(
                colors: colors,
                startPoint: placement == .header ? .top : .bottom,
                endPoint: placement == .header ? .bottom : .top
            )
        }
    }

    private var colors: [Color] {
        switch placement {
        case .header:
            return [
                DashboardColors.headerFill.opacity(1),
                DashboardColors.headerFill.opacity(0.40),
                Color.clear
            ]
        case .footer:
            return [
                DashboardColors.footerFill.opacity(0.95),
                DashboardColors.footerFill.opacity(0.46),
                Color.clear
            ]
        }
    }
}

private struct DashboardHeader: View {
    let store: SwitchStore
    let activeCount: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "switch.2")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text("Mac Switch")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(activeCount == 0
                     ? L10n.controlsReady(store.visibleKinds.count, language: store.effectiveLanguage)
                     : L10n.activeOf(activeCount, total: store.visibleKinds.count, language: store.effectiveLanguage))
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(DashboardColors.subtleText)
            }

            Spacer()

            if activeCount > 0 {
                Text(L10n.onBadge(activeCount, language: store.effectiveLanguage))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(Color.accentColor.opacity(0.13), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            }

            CompactIconButton(symbol: "gearshape", accessibilityLabel: store.text(.preferences)) {
                store.preferredPreferencesTab = "general"
                NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
            }
        }
        .frame(height: 30)
    }
}

private struct ControlRow: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    let showsSeparator: Bool
    let isDragging: Bool
    let reportsFrame: Bool
    @Binding var quickMenuKind: SwitchKind?
    @Binding var quickMenuOpeningEventNumber: Int?
    let dragChanged: (DragGesture.Value) -> Void
    let dragEnded: (DragGesture.Value) -> Void
    @State private var isHovering = false

    private var snapshot: SwitchSnapshot {
        store.snapshots[kind] ?? .off
    }

    private var hasDetailText: Bool {
        snapshot.warning != nil || snapshot.subtitle != nil
    }

    private var isRunning: Bool {
        store.isActionBusy(kind)
    }

    private var isQuickMenuPresented: Bool {
        quickMenuKind == kind
    }

    private var rowFixMessage: String? {
        let accessibilityPrompt = snapshot.warning == "Open System Settings"
            && (kind == .screenClean || kind == .lockKeyboard)
        guard snapshot.isAvailable == false || accessibilityPrompt else { return nil }
        let message = [kind.title, snapshot.warning, snapshot.subtitle]
            .compactMap { $0 }
            .joined(separator: " ")
        let lowercased = message.lowercased()
        guard !lowercased.contains("not supported"),
              !lowercased.contains("does not work on your current system"),
              !lowercased.contains("does not expose"),
              !lowercased.contains("does not allow"),
              !lowercased.contains("trash empty"),
              !lowercased.contains("pasteboard empty"),
              !lowercased.contains("no ejectable disks"),
              !lowercased.contains("no apps to hide"),
              !lowercased.contains("deriveddata: zero")
        else { return nil }
        return message
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                RowIdentityContent(
                    kind: kind,
                    title: store.switchTitle(kind),
                    snapshot: snapshot
                )

                Spacer(minLength: 0)
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.trailing, 9)
                .contentShape(.interaction, Rectangle())
                .modifier(DashboardRowDragModifier(onChanged: dragChanged, onEnded: dragEnded))
                .layoutPriority(1)

            HStack(spacing: 9) {
                if kind == .keepAwake {
                    KeepAwakeDurationMenu(store: store, isPresented: isQuickMenuPresented) {
                        withAnimation(.snappy(duration: 0.16)) {
                            quickMenuOpeningEventNumber = NSApp.currentEvent?.eventNumber
                            quickMenuKind = isQuickMenuPresented ? nil : .keepAwake
                        }
                    }
                } else if kind == .nightShift {
                    NightShiftOptionsButton(store: store, isPresented: isQuickMenuPresented) {
                        withAnimation(.snappy(duration: 0.16)) {
                            quickMenuOpeningEventNumber = NSApp.currentEvent?.eventNumber
                            quickMenuKind = isQuickMenuPresented ? nil : .nightShift
                        }
                    }
                } else if kind == .chargeLimit, store.chargeLimitAcceptsLevels {
                    ChargeLimitLevelButton(store: store, isPresented: isQuickMenuPresented) {
                        withAnimation(.snappy(duration: 0.16)) {
                            quickMenuOpeningEventNumber = NSApp.currentEvent?.eventNumber
                            quickMenuKind = isQuickMenuPresented ? nil : .chargeLimit
                        }
                    }
                } else if kind == .doNotDisturb {
                    DoNotDisturbDurationMenu(store: store)
                }

                if let rowFixMessage {
                    RowFixButton(remediation: ErrorFixRouter.remediation(for: rowFixMessage)) {
                        ErrorFixRouter.route(message: rowFixMessage, store: store)
                    }
                } else if kind.isMomentaryAction {
                    RowActionButton(kind: kind, isEnabled: snapshot.isAvailable, isRunning: isRunning) {
                        store.trigger(kind)
                    }
                } else {
                    DashboardSwitchButton(
                        title: store.switchTitle(kind),
                        isOn: snapshot.isOn,
                        isEnabled: snapshot.isAvailable && !isRunning,
                        accessibilityValue: store.text(snapshot.isOn ? .on : .off),
                        action: {
                            store.toggle(kind)
                        }
                    )
                }
            }
        }
        .padding(.horizontal, 9)
        .frame(height: Self.rowHeight(for: snapshot))
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowFill)
        )
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: DashboardRowFramePreferenceKey.self,
                    value: reportsFrame ? [kind: proxy.frame(in: .named(DashboardLayout.coordinateSpaceName))] : [:]
                )
            }
        }
        .overlay {
            if isHovering || snapshot.isOn || isDragging || isQuickMenuPresented {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            }
        }
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(DashboardColors.separator)
                    .frame(height: 1)
                    .padding(.leading, 35)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            DashboardRightClickDetector { event in
                withAnimation(.snappy(duration: 0.16)) {
                    quickMenuOpeningEventNumber = event.eventNumber
                    quickMenuKind = kind
                }
            }
        }
        .onHover { isHovering = $0 }
        .onDisappear {
            if isQuickMenuPresented {
                quickMenuKind = nil
                quickMenuOpeningEventNumber = nil
            }
        }
        .opacity(rowOpacity)
        .animation(.snappy(duration: 0.16), value: isQuickMenuPresented)
        .animation(.easeOut(duration: 0.12), value: isDragging)
    }

    private var rowFill: Color {
        if isDragging {
            return DashboardColors.rowDragFill
        }
        if isHovering || isQuickMenuPresented {
            return DashboardColors.rowHoverFill
        }
        if snapshot.isOn {
            return DashboardColors.rowOnFill
        }
        return DashboardColors.rowFill
    }

    private var rowOpacity: Double {
        if isDragging {
            return 0.58
        }
        if !snapshot.isAvailable {
            return 0.70
        }
        return isRunning ? 0.78 : 1
    }

    fileprivate static func rowHeight(for snapshot: SwitchSnapshot) -> CGFloat {
        snapshot.warning != nil || snapshot.subtitle != nil ? 49 : 43
    }
}

private struct DashboardSwitchButton: View {
    let title: String
    let isOn: Bool
    let isEnabled: Bool
    let accessibilityValue: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button {
            guard isEnabled else { return }
            action()
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackFill)
                    .overlay(
                        Capsule()
                            .stroke(trackStroke, lineWidth: 0.7)
                    )

                Circle()
                    .fill(Color.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(isOn ? 0.20 : 0.16), radius: 2.8, y: 1.2)
                    .offset(x: isOn ? 22 : 2)
            }
            .frame(width: 44, height: 24)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.58)
        .onHover { isHovering = $0 }
        .animation(.snappy(duration: 0.16), value: isOn)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(accessibilityValue))
    }

    private var trackFill: Color {
        if isOn {
            return Color.accentColor
        }
        return isHovering && isEnabled
            ? Color.primary.opacity(0.16)
            : Color.primary.opacity(0.105)
    }

    private var trackStroke: Color {
        if isOn {
            return Color.white.opacity(0.16)
        }
        return Color.white.opacity(isHovering && isEnabled ? 0.34 : 0.22)
    }
}

private struct DashboardQuickMenuSizePreferenceKey: PreferenceKey {
    static let defaultValue: [SwitchKind: CGSize] = [:]
    static func reduce(value: inout [SwitchKind: CGSize], nextValue: () -> [SwitchKind: CGSize]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct DashboardRowQuickMenu: View {
    static func size(for kind: SwitchKind, availableHeight: CGFloat = DashboardLayout.maxHeight - 20, isCustomNightShift: Bool = false) -> CGSize {
        switch kind {
        case .keepAwake: return CGSize(width: QuickOptionsCardMetrics.width, height: min(247, availableHeight))
        case .nightShift: return CGSize(width: QuickOptionsCardMetrics.width, height: min(isCustomNightShift ? 257 : 213, availableHeight))
        case .chargeLimit:
            return CGSize(width: QuickOptionsCardMetrics.width,
                          height: min(ChargeLimitQuickOptions.contentHeight + QuickOptionsCardMetrics.chromeHeight, availableHeight))
        default: return CGSize(width: 154, height: 84)
        }
    }

    static func maximumHeight(for kind: SwitchKind) -> CGFloat {
        kind == .nightShift ? 297 : size(for: kind).height
    }

    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    let hideDisabledReason: String?
    var availableHeight: CGFloat = DashboardLayout.maxHeight - 20
    let configure: () -> Void
    let hideFromMenu: () -> Void
    var dismiss: () -> Void = {}

    var body: some View {
        Group {
            if kind == .keepAwake {
                QuickOptionsCard(title: store.switchTitle(kind), symbol: "cup.and.saucer.fill", tint: kind.accentColor,
                                 contentHeight: 175, availableHeight: availableHeight, hideDisabledReason: hideDisabledReason,
                                 configure: configure, hideFromMenu: hideFromMenu, dismiss: dismiss) {
                    KeepAwakeQuickOptions(store: store)
                }
            } else if kind == .nightShift {
                NightShiftQuickMenu(store: store, model: store.nightShiftSettings, availableHeight: availableHeight,
                                    hideDisabledReason: hideDisabledReason, configure: configure,
                                    hideFromMenu: hideFromMenu, dismiss: dismiss)
            } else if kind == .chargeLimit {
                QuickOptionsCard(title: store.switchTitle(kind), symbol: "battery.75percent", tint: kind.accentColor,
                                 contentHeight: ChargeLimitQuickOptions.contentHeight, availableHeight: availableHeight,
                                 hideDisabledReason: hideDisabledReason,
                                 configure: configure, hideFromMenu: hideFromMenu, dismiss: dismiss) {
                    ChargeLimitQuickOptions(store: store)
                }
            } else {
                VStack(spacing: 3) {
                    DashboardQuickMenuButton(symbol: "slider.horizontal.3", title: "Configure", subtitle: nil,
                                             isDisabled: false, action: configure)
                    Divider().padding(.horizontal, 7)
                    DashboardQuickMenuButton(symbol: "eye.slash", title: "Hide from Menu", subtitle: hideDisabledReason,
                                             isDisabled: hideDisabledReason != nil, action: hideFromMenu)
                }
                .padding(6)
                .frame(width: Self.size(for: kind).width)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: DashboardQuickMenuSizePreferenceKey.self, value: [kind: proxy.size])
            }
        }
    }
}

private enum QuickOptionsCardMetrics {
    static let width: CGFloat = 272
    static let chromeHeight: CGFloat = 72
}

private struct QuickOptionsCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let contentHeight: CGFloat
    let availableHeight: CGFloat
    let hideDisabledReason: String?
    let configure: () -> Void
    let hideFromMenu: () -> Void
    let dismiss: () -> Void
    @ViewBuilder let content: Content

    private var height: CGFloat { min(contentHeight + QuickOptionsCardMetrics.chromeHeight, availableHeight) }
    private var viewportHeight: CGFloat { max(0, height - QuickOptionsCardMetrics.chromeHeight) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(tint)
                Text(verbatim: title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                    .buttonStyle(.plain).foregroundStyle(Color.primary.opacity(0.55))
                    .accessibilityLabel(Text("Close options"))
                    .help("Close options")
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1)
            Group {
                if contentHeight > viewportHeight {
                    ScrollView(.vertical) { content.frame(maxWidth: .infinity, alignment: .topLeading) }
                        .scrollIndicators(.hidden)
                } else {
                    content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .padding(.horizontal, 3)
            .frame(height: viewportHeight)
            Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1)
            HStack(spacing: 0) {
                QuickMenuFooterAction(symbol: "gearshape", title: "Configure", action: configure)
                Spacer(minLength: 4)
                QuickMenuFooterAction(symbol: "eye.slash", title: "Hide from Menu", isDisabled: hideDisabledReason != nil, action: hideFromMenu)
                    .help(Text(LocalizedStringKey(hideDisabledReason ?? "Hide from Menu")))
            }
            .padding(.horizontal, 3)
            .frame(height: 28)
        }
        .padding(6)
        .frame(width: QuickOptionsCardMetrics.width, height: height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.20), radius: 14, y: 6)
        .transaction { $0.animation = nil }
    }
}

private struct QuickMenuFooterAction: View {
    let symbol: String
    let title: String
    var isDisabled = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label(LocalizedStringKey(title), systemImage: symbol)
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(isDisabled ? 0.35 : 0.72))
                .padding(.horizontal, 5).frame(height: 24)
                .background(hovered && !isDisabled ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(isDisabled)
        .onHover { hovered = $0 }
    }
}

private struct QuickMenuChoice: View {
    let title: String
    let isSelected: Bool
    var isEnabled = true
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button { if isEnabled { action() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                    .frame(width: 13).opacity(isSelected ? 1 : 0)
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color.accentColor)
                Text(LocalizedStringKey(title)).font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(hovered ? Color.primary.opacity(0.07) : (isSelected ? Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.09) : .clear),
                        in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityRespondsToUserInteraction(isEnabled)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }
}

private struct QuickMenuDivider: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1).padding(.horizontal, 6).frame(height: 9) }
}

private struct QuickMenuToggle: View {
    let title: String
    let explanation: String
    @Binding var isOn: Bool
    var isEnabled = true

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { if isEnabled { isOn = $0 } })) {
            Text(LocalizedStringKey(title)).font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch).controlSize(.mini)
        .padding(.horizontal, 6)
        .frame(minHeight: 36)
        .accessibilityRespondsToUserInteraction(isEnabled)
        .help(Text(LocalizedStringKey(explanation)))
    }
}

private struct DashboardQuickMenuButton: View {
    let symbol: String
    let title: String
    let subtitle: String?
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.locale) private var locale

    var body: some View {
        Button {
            guard !isDisabled else { return }
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(isDisabled ? DashboardColors.subtleText.opacity(0.55) : Color.accentColor)

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: L10n.localizedResource(title, locale: locale))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isDisabled ? DashboardColors.subtleText.opacity(0.62) : .primary)
                        .lineLimit(1)

                    if subtitle != nil {
                        Text(verbatim: L10n.localizedResource(subtitle ?? " ", locale: locale))
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundStyle(DashboardColors.subtleText.opacity(isDisabled ? 0.62 : 0.86))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(!isDisabled && isHovering ? DashboardColors.controlHoverFill : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovering = $0 }
    }
}

private struct DashboardQuickMenuDismissLayer: NSViewRepresentable {
    let dismiss: () -> Void
    var ignoredEventNumber: Int? = nil
    var rightClickPassthroughRowFrames: [SwitchKind: CGRect] = [:]
    var rightClickPassthroughPanelHeight: CGFloat = 0

    func makeNSView(context: Context) -> DashboardQuickMenuDismissLayerView {
        let view = DashboardQuickMenuDismissLayerView()
        view.dismiss = dismiss
        view.ignoredEventNumber = ignoredEventNumber
        view.rightClickPassthroughRowFrames = rightClickPassthroughRowFrames
        view.rightClickPassthroughPanelHeight = rightClickPassthroughPanelHeight
        return view
    }

    func updateNSView(_ nsView: DashboardQuickMenuDismissLayerView, context: Context) {
        nsView.dismiss = dismiss
        nsView.ignoredEventNumber = ignoredEventNumber
        nsView.rightClickPassthroughRowFrames = rightClickPassthroughRowFrames
        nsView.rightClickPassthroughPanelHeight = rightClickPassthroughPanelHeight
    }

    func ignoredEventNumber(_ eventNumber: Int?) -> Self {
        var copy = self
        copy.ignoredEventNumber = eventNumber
        return copy
    }

    func rightClickPassthrough(rowFrames: [SwitchKind: CGRect], panelHeight: CGFloat) -> Self {
        var copy = self
        copy.rightClickPassthroughRowFrames = rowFrames
        copy.rightClickPassthroughPanelHeight = panelHeight
        return copy
    }
}

private final class DashboardQuickMenuDismissLayerView: NSView {
    var dismiss: (() -> Void)?
    var ignoredEventNumber: Int?
    var rightClickPassthroughRowFrames: [SwitchKind: CGRect] = [:]
    var rightClickPassthroughPanelHeight: CGFloat = 0

    override func hitTest(_ point: NSPoint) -> NSView? {
        if shouldPassRightClickThrough(at: point, event: window?.currentEvent ?? NSApp.currentEvent) {
            return nil
        }
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        dismissUnlessOpeningEvent(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        dismissUnlessOpeningEvent(event)
    }

    override func otherMouseDown(with event: NSEvent) {
        dismissUnlessOpeningEvent(event)
    }

    override func scrollWheel(with event: NSEvent) {
        dismissUnlessOpeningEvent(event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    private func dismissUnlessOpeningEvent(_ event: NSEvent) {
        guard event.eventNumber != ignoredEventNumber else { return }
        dismiss?()
    }

    private func shouldPassRightClickThrough(at point: NSPoint, event: NSEvent?) -> Bool {
        guard isRightClickEvent(event), bounds.contains(point) else { return false }
        let swiftUIPoint = CGPoint(x: point.x, y: rightClickPassthroughPanelHeight - point.y)
        return rightClickPassthroughRowFrames.values.contains { $0.contains(swiftUIPoint) }
    }

    private func isRightClickEvent(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        if event.type == .rightMouseDown {
            return true
        }
        return event.type == .leftMouseDown && event.modifierFlags.contains(.control)
    }
}

private struct DashboardRightClickDetector: NSViewRepresentable {
    let onRightClick: (NSEvent) -> Void

    func makeNSView(context: Context) -> DashboardRightClickDetectorView {
        let view = DashboardRightClickDetectorView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: DashboardRightClickDetectorView, context: Context) {
        nsView.onRightClick = onRightClick
    }
}

private final class DashboardRightClickDetectorView: NSView {
    var onRightClick: ((NSEvent) -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point),
              Self.shouldHandleRightClickEvent(window?.currentEvent ?? NSApp.currentEvent)
        else { return nil }
        return self
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?(event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    private static func shouldHandleRightClickEvent(_ event: NSEvent?) -> Bool {
        guard let event else { return false }
        if event.type == .rightMouseDown {
            return true
        }
        return event.type == .leftMouseDown && event.modifierFlags.contains(.control)
    }
}

private struct RowIdentityContent: View {
    let kind: SwitchKind
    let title: String
    let snapshot: SwitchSnapshot
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 9) {
            SwitchGlyph(kind: kind, snapshot: snapshot)

            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let warning = snapshot.warning {
                    Text(verbatim: L10n.localizedResource(warning, locale: locale))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 0.94, green: 0.04, blue: 0.16))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else if let subtitle = snapshot.subtitle {
                    Text(verbatim: L10n.localizedResource(subtitle, locale: locale))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DashboardColors.subtleText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
    }
}

private struct DashboardRowDragModifier: ViewModifier {
    let onChanged: (DragGesture.Value) -> Void
    let onEnded: (DragGesture.Value) -> Void

    func body(content: Content) -> some View {
        content.highPriorityGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(DashboardLayout.coordinateSpaceName))
                .onChanged(onChanged)
                .onEnded(onEnded)
        )
    }
}

private struct SwitchGlyph: View {
    let kind: SwitchKind
    let snapshot: SwitchSnapshot

    var body: some View {
        Image(systemName: kind.modernSymbol)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(iconColor)
            .frame(width: 24, height: 24)
    }

    private var iconColor: Color {
        if !snapshot.isAvailable {
            return Color.secondary.opacity(0.52)
        }
        if snapshot.isOn {
            return kind.accentColor
        }
        return Color.secondary
    }
}

private struct KeepAwakeDurationMenu: View {
    @ObservedObject var store: SwitchStore
    let isPresented: Bool
    let openOptions: () -> Void

    var body: some View {
        DashboardScheduleButton(isPresented: isPresented, action: openOptions)
        .disabled(store.isActionBusy(.keepAwake))
        .opacity(store.isActionBusy(.keepAwake) ? 0.55 : 1)
        .accessibilityLabel(Text("Keep Awake options"))
        .accessibilityValue(Text(LocalizedStringKey(store.keepAwakeDuration.menuTitle)))
        .help("Choose duration and lid-closed behavior")
    }
}

/// A quiet, fixed-size entry point; schedule details belong in the row and quick panel.
private struct DashboardScheduleButton: View {
    let isPresented: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 13, weight: .regular))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .rotationEffect(.degrees(isPresented ? 180 : 0))
            }
            .frame(width: 36, height: 26)
            .contentShape(Capsule())
        }
        .buttonStyle(DashboardScheduleButtonStyle(isPresented: isPresented))
    }
}

private struct DashboardScheduleButtonStyle: ButtonStyle {
    let isPresented: Bool
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isPresented ? Color.accentColor : Color.secondary)
            .background {
                Capsule()
                    .fill(isPresented
                          ? Color.accentColor.opacity(configuration.isPressed ? 0.18 : 0.12)
                          : Color.primary.opacity(configuration.isPressed ? 0.10 : isHovering ? 0.07 : 0.035))
            }
            .onHover { isHovering = $0 }
    }
}

private struct ChargeLimitLevelButton: View {
    @ObservedObject var store: SwitchStore
    let isPresented: Bool
    let openOptions: () -> Void

    var body: some View {
        Button(action: openOptions) {
            HStack(spacing: 3) {
                Text(verbatim: ChargeLimitStatus.percent(store.chargeLimitLevel))
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .rotationEffect(.degrees(isPresented ? 180 : 0))
            }
            .frame(width: 46, height: 26)
            .contentShape(Capsule())
        }
        .buttonStyle(DashboardScheduleButtonStyle(isPresented: isPresented))
        .accessibilityLabel(Text("Charge Limit options"))
        .accessibilityValue(Text(verbatim: ChargeLimitStatus.percent(store.chargeLimitLevel)))
        .help("Choose charge limit")
    }
}

/// A stepper for any level and one-tap presets. Choosing a level applies it.
private struct ChargeLimitQuickOptions: View {
    static let contentHeight: CGFloat = 96
    @ObservedObject var store: SwitchStore
    private let presets = [50, 60, 70, 80, 90]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                stepButton("minus", delta: -1, label: "Decrease charge limit")
                Text(verbatim: ChargeLimitStatus.percent(store.chargeLimitLevel))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 66)
                    .accessibilityLabel(Text("Charge limit"))
                stepButton("plus", delta: 1, label: "Increase charge limit")
            }
            .frame(height: 44)
            QuickMenuDivider()
            HStack(spacing: 4) {
                ForEach(presets, id: \.self) { preset in
                    ChargeLimitPresetChip(level: preset, isSelected: store.chargeLimitLevel == preset) {
                        store.setChargeLimitLevel(preset)
                    }
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 34)
        }
        .padding(.vertical, 4)
        .disabled(!store.chargeLimitAcceptsLevels)
        .opacity(store.chargeLimitAcceptsLevels ? 1 : 0.4)
    }

    private func stepButton(_ symbol: String, delta: Int, label: LocalizedStringKey) -> some View {
        let target = store.chargeLimitLevel + delta
        let isEnabled = (ChargeLimitPolicy.minimum...ChargeLimitPolicy.maximum).contains(target)
        return Button {
            // Debounced: a run of taps sends one request, for the level it ends on.
            store.setChargeLimitLevel(target, debounced: true)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 26)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(Text(label))
    }
}

private struct ChargeLimitPresetChip: View {
    let level: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(verbatim: ChargeLimitStatus.percent(level))
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(isSelected ? Color.accentColor.opacity(colorScheme == .dark ? 0.30 : 0.14)
                                       : Color.primary.opacity(hovered ? 0.09 : 0.045),
                            in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovered = $0 }
    }
}

private struct KeepAwakeQuickOptions: View {
    @ObservedObject var store: SwitchStore
    private let minutes: [KeepAwakeDuration] = [.fiveMinutes, .fifteenMinutes, .twentyFiveMinutes, .thirtyMinutes]
    private let hours: [KeepAwakeDuration] = [.oneHour, .twoHours, .fiveHours, .eightHours]

    var body: some View {
        VStack(spacing: 0) {
            choice(.indefinitely)
            HStack(spacing: 6) {
                VStack(spacing: 0) { ForEach(minutes) { choice($0) } }
                VStack(spacing: 0) { ForEach(hours) { choice($0) } }
            }
            QuickMenuDivider()
            QuickMenuToggle(title: "Keep awake when the lid is closed",
                            explanation: "Authorize Keep Awake once with your Mac password. Later changes and updates do not ask again.",
                            isOn: Binding(get: { store.keepAwakeWhenLidClosed }, set: { store.setKeepAwakeWhenLidClosed($0) }),
                            isEnabled: !store.isActionBusy(.keepAwake))
        }
        .padding(.vertical, 5)
    }

    private func choice(_ duration: KeepAwakeDuration) -> some View {
        QuickMenuChoice(title: duration.menuTitle, isSelected: store.keepAwakeDuration == duration,
                        isEnabled: !store.isActionBusy(.keepAwake)) { store.setKeepAwakeDuration(duration) }
    }
}

private struct DoNotDisturbDurationMenu: View {
    @ObservedObject var store: SwitchStore

    var body: some View {
        Menu {
            ForEach(DoNotDisturbDuration.allCases) { duration in
                Button {
                    store.doNotDisturbDuration = duration
                } label: {
                    Text(LocalizedStringKey(duration.menuTitle))
                }
            }
        } label: {
            DurationMenuLabel(title: store.doNotDisturbDuration.compactDashboardTitle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(store.isActionBusy(.doNotDisturb))
        .opacity(store.isActionBusy(.doNotDisturb) ? 0.55 : 1)
    }
}

private struct DurationMenuLabel: View {
    let title: String
    @State private var isHovering = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: L10n.localizedResource(title, locale: locale))
                .font(.system(size: 10.5, weight: .bold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
        }
        .foregroundStyle(.secondary)
        .frame(width: 50, height: 23)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .background(isHovering ? DashboardColors.controlHoverFill : DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.055), lineWidth: 1))
        .onHover { isHovering = $0 }
    }
}

private struct RowActionButton: View {
    let kind: SwitchKind
    let isEnabled: Bool
    let isRunning: Bool
    let action: () -> Void
    @State private var isHovering = false

    private var accent: Color { kind.accentColor }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRunning {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.64)
                } else {
                    Image(systemName: kind.actionSymbol)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isEnabled ? accent : Color.secondary)
                }
            }
            .frame(width: 34, height: 23)
            .background(isHovering ? DashboardColors.controlHoverFill : DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.055), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isRunning)
        .opacity(isEnabled ? 1 : 0.52)
        .onHover { isHovering = $0 }
    }
}

private struct RowFixButton: View {
    let remediation: ErrorRemediation?
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.locale) private var locale

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: remediation?.symbol ?? "wrench.and.screwdriver")
                    .font(.system(size: 10, weight: .bold))
                Text("Fix")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(Color.accentColor)
            .frame(width: 42, height: 23)
            .background(isHovering ? DashboardColors.controlHoverFill : DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.055), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: L10n.localizedResource("Fix", locale: locale)))
        .onHover { isHovering = $0 }
    }
}

private struct DashboardErrorBanner: View {
    let message: String
    @ObservedObject var store: SwitchStore
    @Environment(\.locale) private var locale

    private var localizedMessage: String {
        L10n.localizedRuntimeMessage(message, locale: locale)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.92, green: 0.16, blue: 0.20))

            Text(verbatim: localizedMessage)
                .font(.system(size: 11.2, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.84)

            Spacer(minLength: 4)

            Button {
                routeFix()
            } label: {
                Label("Fix", systemImage: "wrench.and.screwdriver")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.clearLastError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(DashboardColors.controlFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.red.opacity(0.16), lineWidth: 1)
        )
        .help(localizedMessage)
    }

    private func routeFix() {
        ErrorFixRouter.route(message: message, store: store)
    }
}

private struct ErrorRemediation {
    let title: String
    let symbol: String
}

@MainActor
private enum ErrorFixRouter {
    static func remediation(for message: String) -> ErrorRemediation? {
        let lowercased = message.lowercased()
        if lowercased.contains("charge limit") {
            return ErrorRemediation(title: "Open Charge Limit", symbol: "battery.75percent")
        }
        if lowercased.contains("keep awake needs one-time authorization") || lowercased.contains("set up keep awake access")
            || lowercased.contains("could not update its helper") {
            return ErrorRemediation(title: "Open Settings", symbol: "switch.2")
        }
        if lowercased.contains("automation") || lowercased.contains("apple events") {
            return ErrorRemediation(title: "Open Automation", symbol: "gearshape")
        }
        if lowercased.contains("accessibility") || lowercased.contains("input event tap")
            || lowercased.contains("screen clean") || lowercased.contains("lock keyboard") {
            return ErrorRemediation(title: "Open Accessibility", symbol: "gearshape")
        }
        if lowercased.contains("do not disturb") || lowercased.contains("shortcut") || lowercased.contains("focus") {
            return ErrorRemediation(title: "Open DND Setup", symbol: "moon")
        }
        if lowercased.contains("play music") || lowercased.contains("spotify") || lowercased.contains("itunes")
            || lowercased.contains("music is not installed") || lowercased.contains("open music") {
            return ErrorRemediation(title: "Open Music Setup", symbol: "music.note")
        }
        if lowercased.contains("headphones") || lowercased.contains("audio device") || lowercased.contains("device not found") {
            return ErrorRemediation(title: "Open Bluetooth Audio", symbol: "headphones")
        }
        if lowercased.contains("handoff") {
            return ErrorRemediation(title: "Open Handoff", symbol: "arrow.left.arrow.right.circle")
        }
        if lowercased.contains("bluetooth access") || lowercased.contains("bluetooth privacy") {
            return ErrorRemediation(title: "Open Bluetooth Privacy", symbol: "hand.raised")
        }
        if lowercased.contains("audio output") || lowercased.contains("sound settings") {
            return ErrorRemediation(title: "Open Sound", symbol: "speaker.wave.2")
        }
        if lowercased.contains("bluetooth") {
            return ErrorRemediation(title: "Open Bluetooth", symbol: "antenna.radiowaves.left.and.right")
        }
        if lowercased.contains("display") || lowercased.contains("resolution") || lowercased.contains("true tone") {
            return ErrorRemediation(title: "Open Displays", symbol: "display")
        }
        if lowercased.contains("microphone") || lowercased.contains("input device") || lowercased.contains("sound") {
            return ErrorRemediation(title: "Open Sound", symbol: "speaker.wave.2")
        }
        if lowercased.contains("power") || lowercased.contains("energy") || lowercased.contains("battery")
            || lowercased.contains("disable sleep") || lowercased.contains("lid-closed sleep")
            || lowercased.contains("pmset") {
            return ErrorRemediation(title: "Open Battery", symbol: "battery.50percent")
        }
        if lowercased.contains("deriveddata") || lowercased.contains("xcode") {
            return ErrorRemediation(title: "Reveal DerivedData", symbol: "folder")
        }
        if lowercased.contains("trash") {
            return ErrorRemediation(title: "Open Trash", symbol: "trash")
        }
        if lowercased.contains("eject") || lowercased.contains("disk") {
            return ErrorRemediation(title: "Open Disk Utility", symbol: "internaldrive")
        }
        if lowercased.contains("stage manager") || lowercased.contains("widget") || lowercased.contains("dock")
            || lowercased.contains("desktop") || lowercased.contains("finder")
            || lowercased.contains("appleshowallfiles") || lowercased.contains("createdesktop")
            || lowercased.contains("autohide") || lowercased.contains("globallyenabled") {
            return ErrorRemediation(title: "Open Desktop & Dock", symbol: "dock.rectangle")
        }
        if lowercased.contains("lock screen") || lowercased.contains("screen saver") {
            return ErrorRemediation(title: "Open Lock Screen", symbol: "lock.display")
        }
        if lowercased.contains("location") {
            return ErrorRemediation(title: "Open Location", symbol: "location")
        }
        if lowercased.contains("start at login") || lowercased.contains("launch agent") || lowercased.contains("login item") {
            return ErrorRemediation(title: "Open Login Items", symbol: "person.crop.circle.badge.checkmark")
        }
        return ErrorRemediation(title: "Open Settings", symbol: "switch.2")
    }

    static func route(message: String, store: SwitchStore) {
        let lowercased = message.lowercased()
        if lowercased.contains("charge limit") {
            openCustomize(.chargeLimit, store: store)
            return
        }
        // Authorization starts from the Authorize button in Keep Awake settings.
        if lowercased.contains("keep awake needs one-time authorization") || lowercased.contains("set up keep awake access")
            || lowercased.contains("could not update its helper") {
            openCustomize(.keepAwake, store: store)
            return
        }
        if lowercased.contains("start at login") || lowercased.contains("launch agent") || lowercased.contains("login item") {
            clearLastErrorIfOpened(SystemSettingsLinks.openLoginItems(), store: store)
            store.refreshStartAtLoginStatusAsync()
            return
        }
        if lowercased.contains("automation") || lowercased.contains("apple events") {
            clearLastErrorIfOpened(AutomationPermission.openSettings(), store: store)
            return
        }
        if lowercased.contains("accessibility") || lowercased.contains("input event tap")
            || lowercased.contains("screen clean") || lowercased.contains("lock keyboard") {
            clearLastErrorIfOpened(AccessibilityPermission.requestAndOpenSettings(), store: store)
            return
        }
        if lowercased.contains("do not disturb") || lowercased.contains("shortcut") || lowercased.contains("focus") {
            openCustomize(.doNotDisturb, store: store)
            return
        }
        if lowercased.contains("play music") || lowercased.contains("spotify") || lowercased.contains("itunes")
            || lowercased.contains("music is not installed") || lowercased.contains("open music") {
            openCustomize(.playMusic, store: store)
            return
        }
        if lowercased.contains("headphones") || lowercased.contains("audio device") || lowercased.contains("device not found") {
            openCustomize(.bluetoothAudio, store: store)
            return
        }
        if lowercased.contains("handoff") {
            openCustomize(.handoff, store: store)
            return
        }
        if lowercased.contains("bluetooth access") || lowercased.contains("bluetooth privacy") {
            clearLastErrorIfOpened(SystemSettingsLinks.openBluetoothPrivacy(), store: store)
            return
        }
        if lowercased.contains("audio output") || lowercased.contains("sound settings") {
            clearLastErrorIfOpened(SystemSettingsLinks.openSound(), store: store)
            return
        }
        if lowercased.contains("bluetooth") {
            clearLastErrorIfOpened(SystemSettingsLinks.openBluetooth(), store: store)
            return
        }
        if lowercased.contains("display") || lowercased.contains("resolution") || lowercased.contains("true tone") {
            clearLastErrorIfOpened(SystemSettingsLinks.openDisplays(), store: store)
            return
        }
        if lowercased.contains("microphone") || lowercased.contains("input device") || lowercased.contains("sound") {
            clearLastErrorIfOpened(SystemSettingsLinks.openSound(), store: store)
            return
        }
        if lowercased.contains("power") || lowercased.contains("energy") || lowercased.contains("battery")
            || lowercased.contains("disable sleep") || lowercased.contains("lid-closed sleep")
            || lowercased.contains("pmset") {
            clearLastErrorIfOpened(SystemSettingsLinks.openBattery(), store: store)
            return
        }
        if lowercased.contains("deriveddata") || lowercased.contains("xcode") {
            clearLastErrorIfOpened(XcodeCleanPreferences.revealDerivedData(), store: store)
            return
        }
        if lowercased.contains("trash") {
            clearLastErrorIfOpened(TrashPreferences.openTrash(), store: store)
            return
        }
        if lowercased.contains("eject") || lowercased.contains("disk") {
            clearLastErrorIfOpened(openWorkspaceURL(AppLinks.diskUtility), store: store)
            return
        }
        if lowercased.contains("stage manager") || lowercased.contains("widget") || lowercased.contains("dock")
            || lowercased.contains("desktop") || lowercased.contains("finder")
            || lowercased.contains("appleshowallfiles") || lowercased.contains("createdesktop")
            || lowercased.contains("autohide") || lowercased.contains("globallyenabled") {
            clearLastErrorIfOpened(SystemSettingsLinks.openDesktopDock(), store: store)
            return
        }
        if lowercased.contains("lock screen") || lowercased.contains("screen saver") {
            clearLastErrorIfOpened(SystemSettingsLinks.openLockScreen(), store: store)
            return
        }
        if lowercased.contains("location") {
            clearLastErrorIfOpened(SystemSettingsLinks.openLocationServices(), store: store)
            return
        }

        store.preferredPreferencesTab = "general"
        NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
        store.clearLastError()
    }

    private static func clearLastErrorIfOpened(_ opened: Bool, store: SwitchStore) {
        if opened {
            store.clearLastError()
        }
    }

    private static func openCustomize(_ kind: SwitchKind, store: SwitchStore) {
        store.preferredCustomizeKind = kind
        store.preferredPreferencesTab = "customize"
        NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
        store.clearLastError()
    }
}

@discardableResult
@MainActor
private func reportOpenResult(_ opened: Bool, store: SwitchStore, failureMessage: String) -> Bool {
    if !opened {
        store.lastError = failureMessage
    } else if store.lastError == failureMessage {
        store.clearLastError()
    }
    return opened
}

@discardableResult
@MainActor
private func openWorkspaceURLOrReport(_ url: URL, store: SwitchStore, failureMessage: String) -> Bool {
    reportOpenResult(openWorkspaceURL(url), store: store, failureMessage: failureMessage)
}

@MainActor
private func scheduleAfterSwitchActionSettles(
    store: SwitchStore,
    kind: SwitchKind,
    delay: TimeInterval = 0.25,
    remainingAttempts: Int = 300,
    action: @escaping @MainActor @Sendable () -> Void
) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        if store.isActionBusy(kind), remainingAttempts > 0 {
            scheduleAfterSwitchActionSettles(
                store: store,
                kind: kind,
                delay: delay,
                remainingAttempts: remainingAttempts - 1,
                action: action
            )
            return
        }
        action()
    }
}

private extension SwitchKind {
    var actionSymbol: String {
        switch self {
        case .screenSaver: return "display"
        case .displaySleep: return "moon.zzz.fill"
        case .lockScreen: return "lock.fill"
        case .xcodeClean: return "hammer.fill"
        case .emptyTrash: return "trash.fill"
        case .ejectDisk: return "eject.fill"
        case .emptyPasteboard: return "doc.on.clipboard.fill"
        case .hideWindows: return "macwindow.on.rectangle"
        default: return "play.fill"
        }
    }
}

private struct FooterBar: View {
    let store: SwitchStore

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(DashboardColors.separator)
                .frame(height: 1)

            ZStack {
                DashboardFooterButton(title: store.text(.customize)) {
                    store.preferredPreferencesTab = "customize"
                    NotificationCenter.default.post(name: .openMacSwitchPreferences, object: nil)
                }

                HStack {
                    Spacer()
                    CompactIconButton(symbol: "power", accessibilityLabel: store.text(.quitMacSwitch)) {
                        store.quit()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(DashboardBandBackground(placement: .footer))
    }
}

private struct DashboardFooterButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "square.grid.2x2")
                .font(.system(size: 12, weight: .medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.primary.opacity(0.78))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    isHovering ? DashboardColors.controlHoverFill : DashboardColors.controlFill.opacity(0.54),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.035), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct CompactIconButton: View {
    let symbol: String
    let accessibilityLabel: String
    var isBusy = false
    var isDisabled = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.72)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .frame(width: 28, height: 28)
            .background(
                isHovering ? DashboardColors.controlHoverFill : DashboardColors.controlFill.opacity(0.48),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.03), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary.opacity(0.74))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.70 : 1)
        .onHover { isHovering = $0 }
        .accessibilityLabel(Text(accessibilityLabel))
    }
}

private extension DoNotDisturbDuration {
    var compactDashboardTitle: String {
        switch self {
        case .indefinitely: return "All"
        case .fiveMinutes: return "5m"
        case .fifteenMinutes: return "15m"
        case .twentyFiveMinutes: return "25m"
        case .thirtyMinutes: return "30m"
        case .oneHour: return "1h"
        case .twoHours: return "2h"
        case .fiveHours: return "5h"
        case .eightHours: return "8h"
        case .tomorrow: return "Tmr"
        }
    }
}

private extension SwitchKind {
    var modernSymbol: String {
        switch self {
        case .stageManager: return "rectangle.3.group.fill"
        case .hideWidgets: return "rectangle.grid.2x2"
        case .muteMicrophone: return "mic.slash.fill"
        case .hideDesktopIcons: return "square.grid.3x3.square"
        case .darkMode: return "moon.stars.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .screenSaver: return "display"
        case .bluetoothAudio: return "headphones"
        case .handoff: return "arrow.left.arrow.right.circle.fill"
        case .doNotDisturb: return "moon.fill"
        case .nightShift: return "lightbulb.fill"
        case .trueTone: return "sun.max.fill"
        case .playMusic: return "music.note"
        case .showHiddenFiles: return "eye.fill"
        case .displaySleep: return "display.trianglebadge.exclamationmark"
        case .screenResolution: return "rectangle.inset.filled"
        case .screenClean: return "paintbrush.pointed.fill"
        case .lockKeyboard: return "keyboard.fill"
        case .lockScreen: return "lock.display"
        case .xcodeClean: return "hammer.fill"
        case .emptyTrash: return "trash.fill"
        case .ejectDisk: return "eject.fill"
        case .emptyPasteboard: return "doc.on.clipboard"
        case .hideWindows: return "macwindow.on.rectangle"
        case .hideDock: return "dock.rectangle"
        case .lowPowerMode: return "battery.25percent"
        case .energyMode: return "bolt.circle.fill"
        case .chargeLimit: return "battery.75percent"
        }
    }

    var accentColor: Color {
        switch self {
        case .stageManager: return Color(red: 0.98, green: 0.38, blue: 0.15)
        case .hideWidgets: return Color(red: 0.20, green: 0.53, blue: 0.92)
        case .muteMicrophone: return Color(red: 0.94, green: 0.16, blue: 0.22)
        case .hideDesktopIcons: return Color(red: 0.22, green: 0.49, blue: 0.95)
        case .darkMode: return Color(red: 0.34, green: 0.31, blue: 0.86)
        case .keepAwake: return Color(red: 0.95, green: 0.50, blue: 0.12)
        case .screenSaver: return Color(red: 0.58, green: 0.28, blue: 0.84)
        case .bluetoothAudio: return Color(red: 0.15, green: 0.49, blue: 0.95)
        case .handoff: return Color(red: 0.10, green: 0.62, blue: 0.58)
        case .doNotDisturb: return Color(red: 0.47, green: 0.39, blue: 0.88)
        case .nightShift: return Color(red: 0.98, green: 0.70, blue: 0.15)
        case .trueTone: return Color(red: 0.98, green: 0.54, blue: 0.12)
        case .playMusic: return Color(red: 0.98, green: 0.18, blue: 0.42)
        case .showHiddenFiles: return Color(red: 0.20, green: 0.60, blue: 0.74)
        case .displaySleep: return Color(red: 0.32, green: 0.44, blue: 0.74)
        case .screenResolution: return Color(red: 0.28, green: 0.44, blue: 0.92)
        case .screenClean: return Color(red: 0.03, green: 0.62, blue: 0.65)
        case .lockKeyboard: return Color(red: 0.20, green: 0.62, blue: 0.93)
        case .lockScreen: return Color(red: 0.26, green: 0.33, blue: 0.47)
        case .xcodeClean: return Color(red: 0.95, green: 0.42, blue: 0.18)
        case .emptyTrash: return Color(red: 0.74, green: 0.28, blue: 0.30)
        case .ejectDisk: return Color(red: 0.28, green: 0.42, blue: 0.72)
        case .emptyPasteboard: return Color(red: 0.46, green: 0.45, blue: 0.68)
        case .hideWindows: return Color(red: 0.26, green: 0.49, blue: 0.76)
        case .hideDock: return Color(red: 0.23, green: 0.60, blue: 0.72)
        case .lowPowerMode: return Color(red: 0.24, green: 0.66, blue: 0.32)
        case .energyMode: return Color(red: 0.98, green: 0.58, blue: 0.10)
        case .chargeLimit: return Color(red: 0.16, green: 0.62, blue: 0.56)
        }
    }

}

struct PreferencesView: View {
    @ObservedObject var store: SwitchStore
    @State private var tab: PreferencesTab = .general

    init(store: SwitchStore) {
        self.store = store
        _tab = State(initialValue: PreferencesTab(rawValue: store.preferredPreferencesTab) ?? .general)
    }

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()

            PreferencesColors.windowVeil
                .ignoresSafeArea()

            HStack(spacing: 10) {
                PreferencesSidebar(selection: $tab, store: store)

                ZStack(alignment: .bottom) {
                    Group {
                        switch tab {
                        case .general:
                            GeneralPreferencesView(store: store)
                        case .modes:
                            ModesPreferencesView(store: store)
                        case .customize:
                            CustomizePreferencesView(store: store)
                        case .about:
                            AboutPreferencesView(store: store)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if let error = store.lastError {
                        PreferencesErrorBanner(message: error, store: store)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 540, minHeight: 320)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .environment(\.locale, Locale(identifier: store.effectiveLanguage.localeIdentifier))
        .onAppear {
            publishParentLayoutIfNeeded(for: tab)
        }
        .onReceive(store.$preferredPreferencesTab) { rawValue in
            if let requested = PreferencesTab(rawValue: rawValue) {
                tab = requested
                publishParentLayoutIfNeeded(for: requested)
            } else if rawValue == "shortcuts" {
                tab = .customize
                publishParentLayoutIfNeeded(for: .customize)
            }
        }
        .onChange(of: tab) { _, newValue in
            if store.preferredPreferencesTab != newValue.rawValue {
                store.preferredPreferencesTab = newValue.rawValue
            }
            publishParentLayoutIfNeeded(for: newValue)
        }
    }

    private func publishParentLayoutIfNeeded(for tab: PreferencesTab) {
        guard tab != .customize, tab != .modes else { return }
        NotificationCenter.default.post(
            name: .setMacSwitchPreferencesLayout,
            object: nil,
            userInfo: ["mode": "compact"]
        )
    }
}

private enum PreferencesTab: String, CaseIterable, Identifiable {
    case general
    case modes
    case customize
    case about

    var id: String { rawValue }

    func title(language: AppLanguage) -> String {
        switch self {
        case .general: return L10n.text(.general, language: language)
        case .modes: return L10n.text(.modes, language: language)
        case .customize: return L10n.text(.customize, language: language)
        case .about: return L10n.text(.about, language: language)
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .modes: return "square.stack.3d.up"
        case .customize: return "wand.and.stars"
        case .about: return "info.circle"
        }
    }

    var isImplemented: Bool {
        true
    }
}

private enum PreferencesColors {
    static let windowVeil = Color(nsColor: .windowBackgroundColor).opacity(0.10)
    static let surface = Color.primary.opacity(0.035)
    static let surfaceElevated = Color(nsColor: .controlBackgroundColor).opacity(0.34)
    static let selected = Color.accentColor.opacity(0.18)
    static let selectedStroke = Color.accentColor.opacity(0.16)
    static let border = Color.primary.opacity(0.10)
    static let separator = Color.primary.opacity(0.075)
    static let subduedFill = Color.primary.opacity(0.055)
    static let subtleText = Color.secondary.opacity(0.88)
    static let titlebarInset: CGFloat = 14
    static let glassGlow = Color.white.opacity(0.22)
}

private struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    var fillOpacity: Double = 0.18

    func body(content: Content) -> some View {
        content
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PreferencesColors.glassGlow.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(PreferencesColors.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 14, y: 5)
    }
}

private extension View {
    func glassCard(cornerRadius: CGFloat = 12, fillOpacity: Double = 0.18) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, fillOpacity: fillOpacity))
    }
}

private struct PreferencesSidebar: View {
    @Binding var selection: PreferencesTab
    @ObservedObject var store: SwitchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "switch.2")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Mac Switch")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(store.text(.preferences))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 16)

            VStack(spacing: 4) {
                ForEach(PreferencesTab.allCases) { item in
                    SidebarTabButton(item: item, title: item.title(language: store.effectiveLanguage), isSelected: selection == item) {
                        if item.isImplemented {
                            selection = item
                        }
                    }
                }
            }

            Spacer()

            Text(store.text(.menuBarUtility))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
                .padding(.bottom, 2)
        }
        .padding(.horizontal, 10)
        .padding(.top, PreferencesColors.titlebarInset)
        .padding(.bottom, 10)
        .frame(width: 132)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background {
            VisualEffectView(material: .sidebar, blendingMode: .withinWindow)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(PreferencesColors.border, lineWidth: 1)
        )
    }
}

private struct PreferencesErrorBanner: View {
    let message: String
    @ObservedObject var store: SwitchStore
    @Environment(\.locale) private var locale

    private var localizedMessage: String {
        L10n.localizedRuntimeMessage(message, locale: locale)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)

            Text(verbatim: localizedMessage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let remediation {
                Button {
                    ErrorFixRouter.route(message: message, store: store)
                } label: {
                    Label {
                        Text(verbatim: L10n.localizedResource(remediation.title, locale: locale))
                    } icon: {
                        Image(systemName: remediation.symbol)
                    }
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                store.clearLastError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.red.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.10), radius: 12, y: 5)
        .help(localizedMessage)
    }

    private var remediation: ErrorRemediation? {
        ErrorFixRouter.remediation(for: message)
    }
}

private struct SidebarTabButton: View {
    let item: PreferencesTab
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 12.6, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)

                Text(title)
                    .font(.system(size: 12.1, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.90)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? PreferencesColors.selected : (isHovering ? PreferencesColors.subduedFill : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? PreferencesColors.selectedStroke : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!item.isImplemented)
        .onHover { isHovering = $0 }
    }
}

private struct SettingsPage<Content: View>: View {
    let title: String
    let subtitle: String
    let scrolls: Bool
    let contentMaxWidth: CGFloat
    let content: Content
    @Environment(\.locale) private var locale

    init(
        title: String,
        subtitle: String,
        scrolls: Bool = true,
        contentMaxWidth: CGFloat = 560,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.scrolls = scrolls
        self.contentMaxWidth = contentMaxWidth
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: L10n.localizedResource(title, locale: locale))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: L10n.localizedResource(subtitle, locale: locale))
                    .font(.system(size: 11.2, weight: .regular))
                    .foregroundStyle(PreferencesColors.subtleText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.top, PreferencesColors.titlebarInset + 1)
            .padding(.bottom, 11)

            if scrolls {
                ScrollView {
                    content
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                        .frame(maxWidth: contentMaxWidth, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content
    @State private var isExpanded = true
    @Environment(\.locale) private var locale

    init(_ title: String, defaultExpanded: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        _isExpanded = State(initialValue: defaultExpanded)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)

                    Text(verbatim: L10n.localizedResource(title, locale: locale))
                        .textCase(.uppercase)
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: L10n.localizedResource(title, locale: locale)))
            .accessibilityValue(Text(isExpanded ? "Expanded" : "Collapsed"))
            .accessibilityHint(Text("Shows or hides this settings section"))

            if isExpanded {
                Rectangle()
                    .fill(PreferencesColors.separator)
                    .frame(height: 1)

                VStack(spacing: 0) {
                    content
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .glassCard(cornerRadius: 11, fillOpacity: 0.12)
        .clipped()
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(PreferencesColors.separator)
            .frame(height: 1)
            .padding(.leading, 12)
    }
}

private struct SettingsRow<Accessory: View>: View {
    let title: String
    let subtitle: String?
    let systemImage: String?
    let accessory: Accessory
    @State private var isExpanded = false
    @Environment(\.locale) private var locale

    init(
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Group {
                    if subtitle != nil {
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                isExpanded.toggle()
                            }
                        } label: {
                            rowTitle
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: L10n.localizedResource(title, locale: locale)))
                        .accessibilityValue(Text(isExpanded ? "Expanded" : "Collapsed"))
                        .accessibilityHint(Text("Shows or hides details for this setting"))
                    } else {
                        rowTitle
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 8)

                accessory
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: 38)

            if isExpanded, let subtitle {
                Text(verbatim: L10n.localizedResource(subtitle, locale: locale))
                    .font(.system(size: 11.3, weight: .regular))
                    .foregroundStyle(PreferencesColors.subtleText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 30)
                    .padding(.trailing, 12)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var rowTitle: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(subtitle == nil ? Color.clear : .secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 10)
                .accessibilityHidden(true)

            if let systemImage {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }

            Text(verbatim: L10n.localizedResource(title, locale: locale))
                .font(.system(size: 12.6, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(title.contains(where: \.isWhitespace) ? 2 : 1)
                .minimumScaleFactor(0.78)
                .allowsTightening(true)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private struct SettingsPill: View {
    let text: String
    var color: Color = .secondary
    @Environment(\.locale) private var locale

    var body: some View {
        Text(verbatim: L10n.localizedResource(text, locale: locale))
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

private struct GeneralPreferencesView: View {
    @ObservedObject var store: SwitchStore
    @State private var accessibilityTrusted = false
    @State private var isCheckingAccessibility = false
    @State private var pendingAccessibilityCheck = false

    var body: some View {
        SettingsPage(
            title: store.text(.general),
            subtitle: store.text(.generalSubtitle)
        ) {
            VStack(alignment: .leading, spacing: 12) {
                SettingsGroup(store.text(.startup)) {
                    SettingsRow(
                        title: store.text(.startAtLogin)
                    ) {
                        HStack(spacing: 8) {
                            SettingsPill(
                                text: startAtLoginPillText,
                                color: startAtLoginPillColor
                            )

                            Button {
                                if reportOpenResult(
                                    SystemSettingsLinks.openLoginItems(),
                                    store: store,
                                    failureMessage: "Could not open Login Items settings."
                                ) {
                                    refreshStartAtLoginStatusSoon()
                                }
                            } label: {
                                Label(store.text(.review), systemImage: "gearshape")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(store.isUpdatingStartAtLogin)

                            if store.startAtLoginNeedsApproval {
                                Button {
                                    if reportOpenResult(
                                        SystemSettingsLinks.openLoginItems(),
                                        store: store,
                                        failureMessage: "Could not open Login Items settings."
                                    ) {
                                        refreshStartAtLoginStatusSoon()
                                    }
                                } label: {
                                    Label(store.text(.approve), systemImage: "checkmark.circle")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(store.isUpdatingStartAtLogin)

                                Button {
                                    store.cancelStartAtLoginApproval()
                                } label: {
                                    Label(store.text(.cancel), systemImage: "xmark.circle")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(store.isUpdatingStartAtLogin)
                            } else if store.startAtLoginNeedsRepair {
                                Button {
                                    store.repairStartAtLogin()
                                } label: {
                                    Label(store.text(.repair), systemImage: "wrench.and.screwdriver")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(store.isUpdatingStartAtLogin)
                            }

                            Toggle(store.text(.startAtLogin), isOn: $store.startAtLogin)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .disabled(store.isUpdatingStartAtLogin || store.startAtLoginNeedsApproval)
                                .opacity((store.isUpdatingStartAtLogin || store.startAtLoginNeedsApproval) ? 0.65 : 1)
                                .help(store.startAtLoginNeedsApproval ? "Approve Mac Switch in Login Items to finish enabling Start at Login." : "")
                        }
                    }
                }

                SettingsGroup(store.text(.language)) {
                    SettingsRow(
                        title: store.text(.language),
                        subtitle: store.text(.languageSubtitle)
                    ) {
                        Picker(store.text(.language), selection: $store.appLanguage) {
                            ForEach(AppLanguage.allCases) { language in
                                Text(language.pickerTitle(in: store.effectiveLanguage)).tag(language)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 178)
                    }
                }

                SettingsGroup(store.text(.menuBar)) {
                    SettingsRow(
                        title: store.text(.menuBarIcon)
                    ) {
                        Picker(store.text(.menuBarIcon), selection: $store.menuBarIcon) {
                            ForEach(MenuBarIcon.allCases) { icon in
                                HStack(spacing: 8) {
                                    Image(nsImage: icon.templateImage(size: NSSize(width: 17, height: 17)))
                                        .renderingMode(.template)
                                        .frame(width: 17, height: 17)
                                    Text(store.menuBarIconTitle(icon))
                                }
                                .tag(icon)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 178)
                    }
                }

                SettingsGroup(store.text(.permissions), defaultExpanded: true) {
                    SettingsRow(
                        title: store.text(.accessibility),
                        subtitle: accessibilitySubtitle
                    ) {
                        HStack(spacing: 8) {
                            SettingsPill(
                                text: accessibilityPillText,
                                color: accessibilityPillColor
                            )
                            Button {
                                if reportOpenResult(
                                    AccessibilityPermission.requestAndOpenSettings(),
                                    store: store,
                                    failureMessage: "Could not open Accessibility settings."
                                ) {
                                    refreshPermissionStatusSoon()
                                }
                            } label: {
                                Label(store.text(.open), systemImage: "gearshape")
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: store.text(.automation),
                        subtitle: store.text(.automationSubtitle)
                    ) {
                        Button {
                            reportOpenResult(
                                SystemSettingsLinks.openAutomation(),
                                store: store,
                                failureMessage: "Could not open Automation settings."
                            )
                        } label: {
                            Label(store.text(.review), systemImage: "gearshape")
                        }
                        .buttonStyle(.bordered)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: store.text(.location),
                        subtitle: store.text(.locationSubtitle)
                    ) {
                        Button {
                            reportOpenResult(
                                SystemSettingsLinks.openLocationServices(),
                                store: store,
                                failureMessage: "Could not open Location Services settings."
                            )
                        } label: {
                            Label(store.text(.open), systemImage: "location")
                        }
                        .buttonStyle(.bordered)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: store.text(.bluetooth),
                        subtitle: store.text(.bluetoothSubtitle)
                    ) {
                        Button {
                            reportOpenResult(
                                SystemSettingsLinks.openBluetooth(),
                                store: store,
                                failureMessage: "Could not open Bluetooth settings."
                            )
                        } label: {
                            Label(store.text(.open), systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                SettingsGroup(store.text(.application)) {
                    SettingsRow(
                        title: store.text(.quitMacSwitch)
                    ) {
                        Button {
                            store.quit()
                        } label: {
                            Label(store.text(.quit), systemImage: "power")
                        }
                        .buttonStyle(.bordered)
                    }
                }

            }
        }
        .onAppear {
            store.refreshStartAtLoginStatusAsync()
            refreshAccessibilityStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshDynamicStatus(forceSwitchRefresh: true)
        }
    }

    private func refreshPermissionStatusSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            refreshDynamicStatus(forceSwitchRefresh: true)
        }
    }

    private func refreshStartAtLoginStatusSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            store.refreshStartAtLoginStatusAsync()
        }
    }

    private func refreshDynamicStatus(forceSwitchRefresh: Bool = false) {
        if !store.isUpdatingStartAtLogin {
            store.refreshStartAtLoginStatusAsync()
        }
        refreshAccessibilityStatus(forceSwitchRefresh: forceSwitchRefresh)
    }

    private func refreshAccessibilityStatus(forceSwitchRefresh: Bool = false) {
        guard !isCheckingAccessibility else {
            pendingAccessibilityCheck = pendingAccessibilityCheck || forceSwitchRefresh
            return
        }
        isCheckingAccessibility = true
        DispatchQueue.global(qos: .utility).async {
            let latestAccessibilityTrusted = AccessibilityPermission.isTrusted
            DispatchQueue.main.async {
                let shouldRefreshSwitches = forceSwitchRefresh || latestAccessibilityTrusted != accessibilityTrusted
                accessibilityTrusted = latestAccessibilityTrusted
                let shouldCheckAgain = pendingAccessibilityCheck
                pendingAccessibilityCheck = false
                isCheckingAccessibility = false
                if shouldRefreshSwitches {
                    store.refreshAsync(.screenClean)
                    store.refreshAsync(.lockKeyboard)
                }
                if shouldCheckAgain {
                    refreshAccessibilityStatus(forceSwitchRefresh: true)
                }
            }
        }
    }

    private var accessibilitySubtitle: String {
        if isCheckingAccessibility && !accessibilityTrusted {
            return store.text(.checkingAccessibilitySubtitle)
        }
        return accessibilityTrusted
            ? store.text(.accessibilityGrantedSubtitle)
            : store.text(.accessibilityRequiredSubtitle)
    }

    private var accessibilityPillText: String {
        if isCheckingAccessibility && !accessibilityTrusted {
            return store.text(.checking)
        }
        return accessibilityTrusted ? store.text(.granted) : store.text(.needsAccess)
    }

    private var accessibilityPillColor: Color {
        if isCheckingAccessibility && !accessibilityTrusted {
            return .secondary
        }
        return accessibilityTrusted ? .green : .orange
    }

    private var startAtLoginPillText: String {
        if store.isUpdatingStartAtLogin {
            return store.text(.checking)
        }
        if store.startAtLoginNeedsApproval {
            return store.text(.pending)
        }
        if store.startAtLoginNeedsRepair {
            return store.text(.repair)
        }
        return store.startAtLogin ? store.text(.on) : store.text(.off)
    }

    private var startAtLoginPillColor: Color {
        if store.isUpdatingStartAtLogin {
            return .secondary
        }
        if store.startAtLoginNeedsApproval || store.startAtLoginNeedsRepair {
            return .orange
        }
        return store.startAtLogin ? .green : .secondary
    }
}

private struct ModesPreferencesView: View {
    @ObservedObject var store: SwitchStore
    @State private var selectedCustomModeID: SwitchModeID?

    var body: some View {
        SettingsPage(
            title: store.text(.modes),
            subtitle: store.text(.modesSubtitle),
            scrolls: false
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    SettingsPill(text: store.modesInMenuText(store.visibleModes.count), color: Color.accentColor)

                    Spacer(minLength: 0)

                    Button {
                        openDetailPanel(for: store.createCustomMode())
                    } label: {
                        Label(store.modeText(.addMode), systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                GeometryReader { proxy in
                    HStack(alignment: .top, spacing: selectedCustomMode == nil ? 0 : 10) {
                        ModesLibraryPanel(
                            store: store,
                            selectedCustomModeID: selectedCustomModeID,
                            openCustomMode: toggleDetailPanel
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if let selectedCustomMode {
                            CustomModeDetailPanel(
                                modeID: selectedCustomMode.id,
                                store: store,
                                onClose: closeDetailPanel
                            )
                            .frame(width: min(360, max(330, proxy.size.width * 0.36)))
                            .frame(maxHeight: .infinity)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                            .zIndex(2)
                        }
                    }
                    .animation(.snappy(duration: 0.24), value: selectedCustomModeID)
                }
            }
        }
        .onAppear {
            reconcileSelectionIfNeeded()
            publishModesLayout(detailVisible: selectedCustomMode != nil)
        }
        .onChange(of: store.customModes.map(\.id)) { _, _ in
            reconcileSelectionIfNeeded()
        }
        .onDisappear {
            selectedCustomModeID = nil
            publishModesLayout(detailVisible: false)
        }
    }

    private var selectedCustomMode: SwitchModeDefinition? {
        guard let selectedCustomModeID else { return nil }
        return store.customModes.first { $0.id == selectedCustomModeID }
    }

    private func toggleDetailPanel(_ modeID: SwitchModeID) {
        if selectedCustomModeID == modeID {
            closeDetailPanel()
        } else {
            openDetailPanel(for: modeID)
        }
    }

    private func openDetailPanel(for modeID: SwitchModeID) {
        guard store.customModes.contains(where: { $0.id == modeID }) else { return }
        publishModesLayout(detailVisible: true)
        withAnimation(.snappy(duration: 0.24)) {
            selectedCustomModeID = modeID
        }
    }

    private func closeDetailPanel() {
        withAnimation(.snappy(duration: 0.20)) {
            selectedCustomModeID = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            if selectedCustomModeID == nil {
                publishModesLayout(detailVisible: false)
            }
        }
    }

    private func reconcileSelectionIfNeeded() {
        guard let selectedCustomModeID,
              !store.customModes.contains(where: { $0.id == selectedCustomModeID })
        else { return }
        closeDetailPanel()
    }

    private func publishModesLayout(detailVisible: Bool) {
        NotificationCenter.default.post(
            name: .setMacSwitchPreferencesLayout,
            object: nil,
            userInfo: ["mode": detailVisible ? "detail" : "compact"]
        )
    }
}

private struct ModesLibraryPanel: View {
    @ObservedObject var store: SwitchStore
    let selectedCustomModeID: SwitchModeID?
    let openCustomMode: (SwitchModeID) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.modeText(.modeLibrary))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(store.modeCountText(store.customModes.count))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(PreferencesColors.surface)

            Divider()

            if store.customModes.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 26, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)

                    Text(store.modeText(.noModesYet))
                        .font(.system(size: 13, weight: .semibold))

                    Text(store.modeText(.createModePrompt))
                        .font(.system(size: 11.2))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 260)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(store.customModes.enumerated()), id: \.element.id) { index, mode in
                            CustomModeSettingsRow(
                                mode: mode,
                                store: store,
                                isSelected: selectedCustomModeID == mode.id,
                                openEditor: { openCustomMode(mode.id) }
                            )

                            if index < store.customModes.count - 1 {
                                SettingsDivider()
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassCard(cornerRadius: 11, fillOpacity: 0.10)
    }
}

private struct CustomModeSettingsRow: View {
    let mode: SwitchModeDefinition
    @ObservedObject var store: SwitchStore
    let isSelected: Bool
    let openEditor: () -> Void
    @State private var confirmsDeletion = false

    var body: some View {
        HStack(spacing: 10) {
            Toggle(store.modeText(.showModeInMenu), isOn: Binding(
                get: { store.enabledModeIDs.contains(mode.id) },
                set: { value, _ in store.setModeVisible(mode.id, value) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .frame(width: 20)
            .disabled(store.isModeInteractionDisabled(mode) || store.hasModeSession(mode.id) || mode.items.isEmpty)
            .help(store.hasModeSession(mode.id) ? store.modeText(.turnOffBeforeHiding) : store.modeText(.showModeInMenu))

            Button(action: openEditor) {
                HStack(spacing: 10) {
                    Image(systemName: mode.symbolName)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 22, height: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.title.isEmpty ? store.modeText(.customMode) : mode.title)
                            .font(.system(size: 12.7, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(store.modeStatusText(for: mode))
                            .font(.system(size: 10.8, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor.opacity(0.82) : Color.secondary.opacity(0.45))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                confirmsDeletion = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(store.isModeInteractionDisabled(mode))
            .help(store.hasModeSession(mode.id) ? store.modeText(.restoreThenDelete) : store.modeText(.deleteMode))
            .accessibilityLabel(Text(store.hasModeSession(mode.id) ? store.modeText(.restoreThenDelete) : store.modeText(.deleteMode)))
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? PreferencesColors.selected : Color.clear)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
        )
        .confirmationDialog(
            store.modeText(.deleteModeTitle, mode.title),
            isPresented: $confirmsDeletion,
            titleVisibility: .visible
        ) {
            Button(store.hasModeSession(mode.id) ? store.modeText(.turnOffAndDelete) : store.modeText(.deleteMode), role: .destructive) {
                store.deleteCustomMode(mode.id)
            }
            Button(store.text(.cancel), role: .cancel) {}
        } message: {
            Text(
                store.hasModeSession(mode.id)
                    ? store.modeText(.deleteActiveModeMessage)
                    : store.modeText(.deleteModeIrreversible)
            )
        }
    }
}

private struct CustomModeDetailPanel: View {
    let modeID: SwitchModeID
    @ObservedObject var store: SwitchStore
    let onClose: () -> Void
    @State private var draftTitle = ""
    @State private var draftSubtitle = ""
    @State private var draftSymbolName = "slider.horizontal.3"

    private static let modeEligibleSwitches = SwitchKind.allCases.filter { $0.isModeEligible && $0.isOffered }
    private static let iconChoices: [ModeIconChoice] = [
        ModeIconChoice(symbol: "slider.horizontal.3", titleKey: .modeIconControls),
        ModeIconChoice(symbol: "rectangle.on.rectangle.angled", titleKey: .modeIconWindows),
        ModeIconChoice(symbol: "target", titleKey: .modeIconTarget),
        ModeIconChoice(symbol: "person.2.wave.2", titleKey: .modeIconPeople),
        ModeIconChoice(symbol: "sparkles.rectangle.stack", titleKey: .modeIconStack),
        ModeIconChoice(symbol: "moon.stars.fill", titleKey: .modeIconNight),
        ModeIconChoice(symbol: "display", titleKey: .modeIconDisplay),
        ModeIconChoice(symbol: "cup.and.saucer.fill", titleKey: .modeIconAwake),
        ModeIconChoice(symbol: "briefcase.fill", titleKey: .modeIconWork)
    ]

    var body: some View {
        Group {
            if let mode {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .center, spacing: 10) {
                            Button(action: onClose) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(width: 22, height: 22)
                                    .background(PreferencesColors.subduedFill, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help(store.modeText(.closeModeSettings))

                            Image(systemName: mode.symbolName)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(Color.accentColor)
                                .font(.system(size: 19, weight: .medium))
                                .frame(width: 26, height: 26)

                            SettingsPill(text: store.modeStatusText(for: mode), color: statusColor(for: mode))

                            Spacer(minLength: 0)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(mode.title.isEmpty ? store.modeText(.customMode) : mode.title)
                                .font(.system(size: 15.5, weight: .semibold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.86)
                            Text(store.modeText(.modeSettings))
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Divider()

                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 12) {
                            if store.modeNeedsManualRecovery(mode.id) {
                                Text("This older Mode did not record its original microphone or display. Restore those devices manually, then confirm below.")
                                    .font(.system(size: 12)).foregroundStyle(.orange)
                                Button("Confirm manual recovery") {
                                    let alert = NSAlert()
                                    alert.messageText = L10n.localizedResource("Confirm manual recovery", locale: Locale(identifier: store.effectiveLanguage.localeIdentifier))
                                    alert.informativeText = L10n.localizedResource("Confirm only after restoring the original microphone and display settings yourself. Other saved settings will still be restored automatically.", locale: Locale(identifier: store.effectiveLanguage.localeIdentifier))
                                    alert.addButton(withTitle: L10n.localizedResource("Confirm manual recovery", locale: Locale(identifier: store.effectiveLanguage.localeIdentifier)))
                                    alert.addButton(withTitle: store.text(.cancel))
                                    if alert.runModal() == .alertFirstButtonReturn { store.confirmManualModeRecovery(mode.id) }
                                }
                                .disabled(store.isModeBusy(mode))
                            }
                            if !isEditable {
                                Label(store.modeText(.turnOffBeforeEditing), systemImage: "lock.fill")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.modeText(.name))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                TextField(store.modeText(.customMode), text: $draftTitle)
                                    .textFieldStyle(.roundedBorder)
                                    .disabled(!isEditable)
                                    .onSubmit(commitMetadataChanges)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.modeText(.descriptionLabel))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                TextField(store.modeText(.customWorkflow), text: $draftSubtitle)
                                    .textFieldStyle(.roundedBorder)
                                    .disabled(!isEditable)
                                    .onSubmit(commitMetadataChanges)
                            }

                            HStack(alignment: .bottom, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(store.modeText(.icon))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Picker(store.modeText(.icon), selection: $draftSymbolName) {
                                        ForEach(Self.iconChoices) { choice in
                                            Label(store.modeText(choice.titleKey), systemImage: choice.symbol)
                                                .tag(choice.symbol)
                                        }
                                    }
                                    .labelsHidden()
                                    .pickerStyle(.menu)
                                    .frame(maxWidth: .infinity)
                                    .disabled(!isEditable)
                                }

                                Button {
                                    commitMetadataChanges()
                                } label: {
                                    Label(store.modeText(.save), systemImage: "checkmark")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(!hasMetadataChanges || !isEditable)
                            }

                            Divider()

                            HStack {
                                Text(store.modeText(.switchTargets))
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                SettingsPill(text: store.selectedModeSwitchCountText(mode.items.count), color: mode.items.isEmpty ? .orange : .secondary)
                            }

                            VStack(spacing: 0) {
                                ForEach(Array(Self.modeEligibleSwitches.enumerated()), id: \.element.id) { index, kind in
                                    CustomModeSwitchTargetRow(kind: kind, modeID: mode.id, store: store)

                                    if index < Self.modeEligibleSwitches.count - 1 {
                                        Rectangle()
                                            .fill(PreferencesColors.separator)
                                            .frame(height: 1)
                                            .padding(.leading, 44)
                                    }
                                }
                            }
                            .background(PreferencesColors.subduedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .controlSize(.small)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .glassCard(cornerRadius: 11, fillOpacity: 0.10)
            }
        }
        .onAppear {
            syncDrafts()
        }
        .onChange(of: modeID) { _, _ in
            syncDrafts()
        }
    }

    private var mode: SwitchModeDefinition? {
        store.customModes.first { $0.id == modeID }
    }

    private func statusColor(for mode: SwitchModeDefinition) -> Color {
        if store.isModeActive(mode.id) {
            return Color.accentColor
        }
        if mode.items.isEmpty {
            return .orange
        }
        return store.enabledModeIDs.contains(mode.id) ? Color.secondary : Color.gray
    }

    private var isEditable: Bool {
        guard let mode else { return false }
        return !store.hasModeSession(mode.id) && !store.isModeInteractionDisabled(mode)
    }

    private var hasMetadataChanges: Bool {
        guard let mode else { return false }
        return draftTitle != mode.title ||
            draftSubtitle != mode.subtitle ||
            draftSymbolName != mode.symbolName
    }

    private func syncDrafts() {
        guard let currentMode = mode else { return }
        draftTitle = currentMode.title
        draftSubtitle = currentMode.subtitle
        draftSymbolName = currentMode.symbolName
    }

    private func commitMetadataChanges() {
        guard isEditable else { return }
        updateMode { updated in
            updated.title = draftTitle
            updated.subtitle = draftSubtitle
            updated.symbolName = draftSymbolName
        }
        DispatchQueue.main.async {
            syncDrafts()
        }
    }

    private func updateMode(_ mutate: (inout SwitchModeDefinition) -> Void) {
        guard var updated = mode else { return }
        mutate(&updated)
        store.updateCustomMode(updated)
    }
}

private struct ModeIconChoice: Identifiable {
    let symbol: String
    let titleKey: ModeL10nKey
    var id: String { symbol }
}

private struct CustomModeSwitchTargetRow: View {
    let kind: SwitchKind
    let modeID: SwitchModeID
    @ObservedObject var store: SwitchStore

    var body: some View {
        HStack(spacing: 10) {
            Toggle(store.switchTitle(kind), isOn: Binding(
                get: { isIncluded },
                set: { value, _ in setIncluded(value) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .frame(width: 20)
            .disabled(!isEditable)

            Image(systemName: kind.modernSymbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(kind.accentColor)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 20, height: 20)

            Text(store.switchTitle(kind))
                .font(.system(size: 11.8, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 0)

            Picker(store.switchTitle(kind), selection: Binding(
                get: { targetIsOn },
                set: { value, _ in setTarget(value) }
            )) {
                Text(store.text(.on)).tag(true)
                Text(store.text(.off)).tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 82)
            .disabled(!isIncluded || !isEditable)
            .opacity(isIncluded ? 1 : 0.30)
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .opacity(isEditable || isIncluded ? 1 : 0.70)
    }

    private var mode: SwitchModeDefinition? {
        store.customModes.first { $0.id == modeID }
    }

    private var currentItem: SwitchModeItem? {
        mode?.items.first { $0.kind == kind }
    }

    private var isIncluded: Bool {
        currentItem != nil
    }

    private var targetIsOn: Bool {
        currentItem?.targetIsOn ?? true
    }

    private var isEditable: Bool {
        guard let mode else { return false }
        return !store.hasModeSession(mode.id) && !store.isModeInteractionDisabled(mode)
    }

    private func setIncluded(_ include: Bool) {
        guard isEditable else { return }
        updateMode { updated in
            if include {
                guard !updated.items.contains(where: { $0.kind == kind }) else { return }
                updated.items.append(SwitchModeItem(kind: kind, targetIsOn: true))
            } else {
                updated.items.removeAll { $0.kind == kind }
            }
        }
    }

    private func setTarget(_ targetIsOn: Bool) {
        guard isEditable else { return }
        updateMode { updated in
            if let index = updated.items.firstIndex(where: { $0.kind == kind }) {
                updated.items[index].targetIsOn = targetIsOn
            } else {
                updated.items.append(SwitchModeItem(kind: kind, targetIsOn: targetIsOn))
            }
        }
    }

    private func updateMode(_ mutate: (inout SwitchModeDefinition) -> Void) {
        guard var updated = mode else { return }
        mutate(&updated)
        store.updateCustomMode(updated)
    }
}

private enum AppLinks {
    static var feedback: URL? {
        guard let rawValue = Bundle.main.object(forInfoDictionaryKey: "MacSwitchFeedbackURL") as? String,
              let url = URL(string: rawValue)
        else {
            return nil
        }
        return url
    }

    static let shortcutsApp = URL(fileURLWithPath: "/System/Applications/Shortcuts.app")
    static let diskUtility = URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app")
}

@MainActor
private enum AppDiagnostics {
    private static let refreshPollInterval: TimeInterval = 0.1
    private static let refreshPollLimit = 12

    static func copyToPasteboard(
        store: SwitchStore,
        completion: @escaping @MainActor @Sendable () -> Void
    ) {
        store.refreshAllAsync()
        DispatchQueue.global(qos: .utility).async {
            let loginSummary = LoginItemManager.diagnosticSummary
            let accessibilityTrusted = AccessibilityPermission.isTrusted
            Task { @MainActor in
                writeWhenRefreshSettled(
                    store: store,
                    loginSummary: loginSummary,
                    accessibilityTrusted: accessibilityTrusted,
                    remainingAttempts: refreshPollLimit,
                    completion: completion
                )
            }
        }
    }

    private static func writeWhenRefreshSettled(
        store: SwitchStore,
        loginSummary: String,
        accessibilityTrusted: Bool,
        remainingAttempts: Int,
        completion: @escaping @MainActor @Sendable () -> Void
    ) {
        guard store.isRefreshing && remainingAttempts > 0 else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(
                summary(store: store, loginSummary: loginSummary, accessibilityTrusted: accessibilityTrusted),
                forType: .string
            )
            store.refreshAsync(.emptyPasteboard)
            completion()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + refreshPollInterval) {
            writeWhenRefreshSettled(
                store: store,
                loginSummary: loginSummary,
                accessibilityTrusted: accessibilityTrusted,
                remainingAttempts: remainingAttempts - 1,
                completion: completion
            )
        }
    }

    static func summary(store: SwitchStore, loginSummary: String, accessibilityTrusted: Bool) -> String {
        let processInfo = ProcessInfo.processInfo
        let os = processInfo.operatingSystemVersion
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        let capturedAt = ISO8601DateFormatter().string(from: Date())
        let actions = (
            store.actionsInProgress.map(\.title) +
            store.actionsPreparing.map { "Preparing \($0.title)" }
        ).sorted()
        let switchLines = SwitchKind.allCases.map { kind -> String in
            let snapshot = store.snapshots[kind] ?? .off
            return DiagnosticExport.switchLine(kind, snapshot: snapshot)
        }
        let lastError = DiagnosticExport.errorSummary(store.lastError)
        let nightShiftChange = NightShiftPreferences.lastChange.map { record in
            "\(ISO8601DateFormatter().string(from: record.date)) \(record.cause.rawValue) enabled=\(record.enabled)"
        } ?? "none"
        let appPath = DiagnosticRedactor.redact(Bundle.main.bundleURL.path)
        let executablePath = DiagnosticRedactor.redact(Bundle.main.executablePath ?? "-")

        return """
        Mac Switch \(version) (\(build))
        Captured: \(capturedAt)
        macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        Start at Login: \(store.startAtLogin ? "on" : "off")
        Login item: \(loginSummary)
        Accessibility trusted: \(accessibilityTrusted ? "yes" : "no")
        Location: \(store.darkModeLocationStatus)
        Snapshot refresh requested before copy: yes
        Refresh in progress: \(store.isRefreshing ? "yes" : "no")
        Actions in progress: \(actions.isEmpty ? "none" : actions.joined(separator: ", "))
        Last error: \(lastError)
        Night Shift keeps switch state: \(NightShiftPreferences.keepsSwitchState ? "yes" : "no")
        Night Shift last change: \(nightShiftChange)
        App path: \(appPath)
        Executable: \(executablePath)
        Visible switches: \(store.visibleKinds.count)

        Switch status:
        \(switchLines.joined(separator: "\n"))
        """
    }
}

private struct SwitchShortcutSection: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    @Environment(\.locale) private var locale

    private var snapshot: SwitchSnapshot {
        store.snapshots[kind] ?? .off
    }

    private var helperText: (text: String, color: Color)? {
        if let shortcut = store.shortcuts[kind],
           let owner = store.shortcutOwner(for: shortcut, excluding: kind) {
            return ("Already used by \(owner.title)", .red)
        }
        if !snapshot.isAvailable {
            return (snapshot.warning ?? "Unavailable on this Mac", .orange)
        }
        if !store.enabledKinds.contains(kind), store.shortcuts[kind] != nil {
            return ("Hidden from dashboard; shortcut still works", .secondary)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "keyboard")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 13.5, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text("Shortcut")
                    .font(.system(size: 12.4, weight: .semibold))
                    .lineLimit(1)

                Spacer()
            }

            HStack(spacing: 8) {
                ShortcutRecorderButton(
                    shortcut: store.shortcuts[kind],
                    recordTitle: L10n.localizedResource("Record Shortcut", locale: locale),
                    recordingTitle: L10n.localizedResource("Type shortcut...", locale: locale)
                ) { shortcut in
                    store.setShortcut(kind, shortcut: shortcut)
                }
                .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26)

                Button {
                    store.setShortcut(kind, shortcut: nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .disabled(store.shortcuts[kind] == nil)
                .opacity(store.shortcuts[kind] == nil ? 0.28 : 1)
                .help("Clear shortcut")
            }

            Text("Two modifiers + key. Delete clears.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(PreferencesColors.subtleText)
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            if let helperText {
                Label(helperText.text, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(helperText.color)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
            }
        }
        .padding(10)
        .background(PreferencesColors.subduedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct ShortcutRecorderButton: NSViewRepresentable {
    let shortcut: HotKeyShortcut?
    let recordTitle: String
    let recordingTitle: String
    let onRecord: (HotKeyShortcut?) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButtonView {
        let view = ShortcutRecorderButtonView(frame: .zero)
        view.onRecord = onRecord
        view.shortcut = shortcut
        view.recordTitle = recordTitle
        view.recordingTitle = recordingTitle
        view.updateTitle()
        return view
    }

    func updateNSView(_ nsView: ShortcutRecorderButtonView, context: Context) {
        nsView.onRecord = onRecord
        nsView.shortcut = shortcut
        nsView.recordTitle = recordTitle
        nsView.recordingTitle = recordingTitle
        nsView.updateTitle()
    }
}

private final class ShortcutRecorderButtonView: NSButton {
    var shortcut: HotKeyShortcut?
    var onRecord: ((HotKeyShortcut?) -> Void)?
    var recordTitle = "Record Shortcut"
    var recordingTitle = "Type shortcut..."
    private var recording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        controlSize = .small
        font = NSFont.systemFont(ofSize: 12, weight: .regular)
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(startRecording)
        focusRingType = .default
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override var acceptsFirstResponder: Bool { true }

    @objc private func startRecording() {
        recording = true
        window?.makeFirstResponder(self)
        updateTitle()
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }

        switch event.keyCode {
        case 53:
            recording = false
            window?.makeFirstResponder(nil)
            updateTitle()
        case 51, 117:
            shortcut = nil
            onRecord?(nil)
            recording = false
            window?.makeFirstResponder(nil)
            updateTitle()
        default:
            let modifiers = HotKeyShortcut.carbonModifiers(from: event.modifierFlags)
            guard HotKeyShortcut.isValidGlobalShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers) else {
                title = HotKeyShortcut.recordingFailureTitle(keyCode: UInt32(event.keyCode), modifiers: modifiers)
                NSSound.beep()
                return
            }

            let newShortcut = HotKeyShortcut(
                keyCode: UInt32(event.keyCode),
                modifiers: modifiers,
                display: HotKeyShortcut.displayText(for: event, modifiers: modifiers)
            )
            shortcut = newShortcut
            onRecord?(newShortcut)
            recording = false
            window?.makeFirstResponder(nil)
            updateTitle()
        }
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        updateTitle()
        return super.resignFirstResponder()
    }

    func updateTitle() {
        if recording {
            title = recordingTitle
        } else {
            title = shortcut?.display ?? recordTitle
        }
    }
}

private struct AboutPreferencesView: View {
    @ObservedObject var store: SwitchStore
    @ObservedObject private var softwareUpdates = SoftwareUpdateManager.shared
    @Environment(\.locale) private var locale
    @State private var diagnosticsCopied = false
    @State private var diagnosticsCopyInProgress = false
    @State private var confirmsClearingShortcuts = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
    }

    var body: some View {
        SettingsPage(
            title: store.text(.about),
            subtitle: "Mac Switch is a compact native switchboard for everyday system controls."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "switch.2")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 48, height: 48)
                        .background(PreferencesColors.subduedFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mac Switch")
                            .font(.system(size: 18, weight: .semibold))
                        Text("\(L10n.localizedResource("Version", locale: locale)) \(version) (\(build))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("A menu bar utility designed for fast, low-friction control over display, focus, power, input, and cleanup workflows.")
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(PreferencesColors.subtleText)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                SettingsGroup("Updates") {
                    SettingsRow(
                        title: "Check for Updates",
                        subtitle: updateCheckSubtitle
                    ) {
                        HStack(spacing: 8) {
                            SettingsPill(
                                text: softwareUpdates.isAvailable ? "Ready" : "Unavailable",
                                color: softwareUpdates.isAvailable ? .green : .secondary
                            )

                            Button {
                                softwareUpdates.checkForUpdates()
                            } label: {
                                Label("Check", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.bordered)
                            .disabled(!softwareUpdates.canCheckForUpdates)
                        }
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: "Update Channel",
                        subtitle: softwareUpdates.updateChannel.subtitle(language: store.effectiveLanguage)
                    ) {
                        Picker("Update Channel", selection: $softwareUpdates.updateChannel) {
                            ForEach(SoftwareUpdateChannel.allCases) { channel in
                                Text(channel.title(language: store.effectiveLanguage)).tag(channel)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 132)
                        .disabled(!softwareUpdates.isAvailable)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: "Automatically Check"
                    ) {
                        Toggle("Automatically Check", isOn: $softwareUpdates.automaticallyChecksForUpdates)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(!softwareUpdates.isAvailable)
                    }

                    SettingsDivider()

                    SettingsRow(
                        title: "Download Updates in Background"
                    ) {
                        Toggle("Download Updates in Background", isOn: $softwareUpdates.automaticallyDownloadsUpdates)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(!softwareUpdates.isAvailable || !softwareUpdates.automaticallyChecksForUpdates)
                    }
                }

                SettingsGroup("Resources") {
                    SettingsRow(title: "App Bundle", subtitle: "Reveal the currently running Mac Switch app in Finder.") {
                        Button {
                            reportOpenResult(
                                revealInFinder(Bundle.main.bundleURL),
                                store: store,
                                failureMessage: "Could not reveal the Mac Switch app bundle."
                            )
                        } label: {
                            Label("Reveal", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                    }

                    SettingsDivider()

                    SettingsRow(title: "Feedback", subtitle: "File a bug report or feature request on GitHub.") {
                        Button {
                            if let feedback = AppLinks.feedback {
                                openWorkspaceURLOrReport(
                                    feedback,
                                    store: store,
                                    failureMessage: "Could not open GitHub issues."
                                )
                            } else {
                                store.lastError = "Feedback URL is not configured for this build."
                            }
                        } label: {
                            Label("Issue", systemImage: "exclamationmark.bubble")
                        }
                        .buttonStyle(.bordered)
                    }

                    SettingsDivider()

                    SettingsRow(title: "Diagnostics", subtitle: "Copy a short technical summary for support.") {
                        Button {
                            copyDiagnostics()
                        } label: {
                            Label(
                                L10n.localizedResource(diagnosticsButtonTitle, locale: locale),
                                systemImage: diagnosticsCopied ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .buttonStyle(.bordered)
                        .disabled(diagnosticsCopyInProgress)
                    }

                    SettingsDivider()

                    SettingsRow(title: "Shortcuts", subtitle: "Remove every global shortcut assignment.") {
                        Button {
                            confirmsClearingShortcuts = true
                        } label: {
                            Label("Clear All", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.shortcuts.isEmpty)
                        .confirmationDialog(
                            "Clear all shortcuts?",
                            isPresented: $confirmsClearingShortcuts,
                            titleVisibility: .visible
                        ) {
                            Button("Clear All Shortcuts", role: .destructive) {
                                store.clearAllShortcuts()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This removes every global shortcut assignment.")
                        }
                    }
                }
            }
        }
        .onAppear {
            softwareUpdates.refresh()
        }
    }

    private func showDiagnosticsCopied() {
        diagnosticsCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            diagnosticsCopied = false
        }
    }

    private var diagnosticsButtonTitle: String {
        if diagnosticsCopyInProgress {
            return "Copying"
        }
        return diagnosticsCopied ? "Copied" : "Copy"
    }

    private var updateCheckSubtitle: String {
        guard softwareUpdates.isAvailable else {
            return "Available in the signed app bundle."
        }
        let channel = "\(softwareUpdates.updateChannel.title(language: store.effectiveLanguage)) channel"
        if let lastUpdateCheckDate = softwareUpdates.lastUpdateCheckDate {
            return "\(channel). Last checked \(lastUpdateCheckDate.formatted(date: .abbreviated, time: .shortened))."
        }
        return "\(channel). Check the official release feed for a newer notarized build."
    }

    private func copyDiagnostics() {
        guard !diagnosticsCopyInProgress else { return }
        diagnosticsCopyInProgress = true
        AppDiagnostics.copyToPasteboard(store: store) {
            diagnosticsCopyInProgress = false
            showDiagnosticsCopied()
        }
    }
}

private struct CustomizePreferencesView: View {
    @ObservedObject var store: SwitchStore
    @State private var selectedKind: SwitchKind?
    @State private var didInitializeSelection = false

    init(store: SwitchStore) {
        self.store = store
        _selectedKind = State(initialValue: Self.initialSelection(in: store))
    }

    private var enabledCount: Int {
        store.orderedKinds.filter { $0.isOffered && store.enabledKinds.contains($0) }.count
    }

    private var sortedKinds: [SwitchKind] {
        store.orderedKinds.filter(\.isOffered).sorted { lhs, rhs in
            let lhsEnabled = store.enabledKinds.contains(lhs)
            let rhsEnabled = store.enabledKinds.contains(rhs)
            if lhsEnabled != rhsEnabled {
                return lhsEnabled && !rhsEnabled
            }

            let titleOrder = store.switchTitle(lhs).localizedStandardCompare(store.switchTitle(rhs))
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }

            return lhs.rawValue < rhs.rawValue
        }
    }

    var body: some View {
        SettingsPage(
            title: store.text(.customize),
            subtitle: "Choose which switches appear in the menu.",
            scrolls: false
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    SettingsPill(
                        text: L10n.visibleCount(enabledCount, language: store.effectiveLanguage),
                        color: Color.accentColor
                    )
                    Text("Drag items in the menu bar menu to change order.")
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundStyle(PreferencesColors.subtleText)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.resetCustomization()
                        closeDetailPanel()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.hasBusyActions)
                    .help("Restore the default switch order and visible switches.")
                }

                GeometryReader { proxy in
                    HStack(alignment: .top, spacing: selectedKind == nil ? 0 : 10) {
                        VStack(spacing: 0) {
                            HStack {
                                Text("Dashboard Switches")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(L10n.totalCount(store.orderedKinds.filter(\.isOffered).count, language: store.effectiveLanguage))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(PreferencesColors.surface)

                            Divider()

                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(sortedKinds) { kind in
                                        CustomizeRow(
                                            kind: kind,
                                            store: store,
                                            title: store.switchTitle(kind),
                                            isSelected: selectedKind == kind,
                                            isEnabled: store.enabledKinds.contains(kind),
                                            isBusy: store.isCustomizationBusy(kind),
                                            statusText: store.customizationStatusText(for: kind),
                                            openOptions: {
                                                toggleDetailPanel(for: kind)
                                            }
                                        )
                                            .contentShape(Rectangle())

                                        if kind != sortedKinds.last {
                                            SettingsDivider()
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .glassCard(cornerRadius: 11, fillOpacity: 0.10)

                        if let selectedKind {
                            SwitchPreferencePanel(
                                kind: selectedKind,
                                store: store,
                                onClose: {
                                    closeDetailPanel()
                                }
                            )
                                .frame(width: min(360, max(330, proxy.size.width * 0.36)))
                                .frame(maxHeight: .infinity)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                                .zIndex(2)
                        }
                    }
                    .animation(.snappy(duration: 0.24), value: selectedKind)
                }
            }
        }
        .onAppear {
            applyRequestedSelectionIfNeeded()
            reconcileSelectionIfNeeded()
            publishCustomizeLayout(detailVisible: selectedKind != nil)
        }
        .onReceive(store.$preferredCustomizeKind) { _ in
            applyRequestedSelectionIfNeeded()
        }
        .onDisappear {
            selectedKind = nil
            publishCustomizeLayout(detailVisible: false)
        }
    }

    private static func initialSelection(in store: SwitchStore) -> SwitchKind? {
        store.preferredCustomizeKind
    }

    private func applyRequestedSelectionIfNeeded() {
        guard let requested = store.preferredCustomizeKind,
              store.orderedKinds.contains(requested)
        else { return }
        openDetailPanel(for: requested)
        didInitializeSelection = true
        DispatchQueue.main.async {
            if store.preferredCustomizeKind == requested {
                store.preferredCustomizeKind = nil
            }
        }
    }

    private func reconcileSelectionIfNeeded() {
        if !didInitializeSelection {
            didInitializeSelection = true
        } else if let selectedKind, !store.orderedKinds.contains(selectedKind) {
            closeDetailPanel()
        }
    }

    private func toggleDetailPanel(for kind: SwitchKind) {
        if selectedKind == kind {
            closeDetailPanel()
        } else {
            openDetailPanel(for: kind)
        }
    }

    private func openDetailPanel(for kind: SwitchKind) {
        publishCustomizeLayout(detailVisible: true)
        withAnimation(.snappy(duration: 0.24)) {
            selectedKind = kind
        }
    }

    private func closeDetailPanel() {
        withAnimation(.snappy(duration: 0.20)) {
            selectedKind = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            if selectedKind == nil {
                publishCustomizeLayout(detailVisible: false)
            }
        }
    }

    private func publishCustomizeLayout(detailVisible: Bool) {
        NotificationCenter.default.post(
            name: .setMacSwitchPreferencesLayout,
            object: nil,
            userInfo: ["mode": detailVisible ? "detail" : "compact"]
        )
    }
}

private struct CustomizeRow: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    let title: String
    let isSelected: Bool
    let isEnabled: Bool
    let isBusy: Bool
    let statusText: String
    let openOptions: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(title, isOn: Binding(
                get: { isEnabled },
                set: { value, _ in store.setEnabled(kind, value) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .frame(width: 20)
            .disabled(isBusy)

            Button(action: openOptions) {
                HStack(spacing: 10) {
                    Image(systemName: kind.modernSymbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(kind.accentColor)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 22, height: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 12.7, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(statusText)
                            .font(.system(size: 10.8, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Color.accentColor.opacity(0.82) : Color.secondary.opacity(0.45))
        }
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? PreferencesColors.selected : Color.clear)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
        )
    }

    fileprivate static let rowHeight: CGFloat = 46
}

private struct SwitchPreferencePanel: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    var onClose: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 10) {
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 22)
                                .background(PreferencesColors.subduedFill, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Close switch preferences")
                    }

                    Image(systemName: kind.modernSymbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(kind.accentColor)
                        .font(.system(size: 19, weight: .medium))
                        .frame(width: 26, height: 26)

                    SettingsPill(
                        text: store.isCustomizationBusy(kind)
                            ? "Updating"
                            : (store.enabledKinds.contains(kind) ? "Visible" : "Hidden"),
                        color: store.isCustomizationBusy(kind)
                            ? Color.orange
                            : (store.enabledKinds.contains(kind) ? Color.accentColor : Color.secondary)
                    )

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(store.switchTitle(kind))
                        .font(.system(size: 15.5, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.86)
                    Text("Switch preferences")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        switch kind {
                        case .bluetoothAudio:
                            BluetoothAudioPreferencesPanel(store: store)
                        case .handoff:
                            HandoffPreferencesPanel(store: store)
                        case .screenResolution:
                            ScreenResolutionPreferencesPanel(store: store)
                        case .doNotDisturb:
                            DoNotDisturbPreferencesPanel(store: store)
                        case .darkMode:
                            DarkModePreferencesPanel(store: store)
                        case .nightShift:
                            NightShiftPreferencesPanel(store: store)
                        case .keepAwake:
                            KeepAwakePreferencesPanel(store: store)
                        case .playMusic:
                            PlayMusicPreferencesPanel(store: store)
                        case .screenClean, .lockKeyboard:
                            AccessibilityPreferencesPanel(kind: kind, store: store)
                        case .muteMicrophone:
                            MicrophonePreferencesPanel(store: store)
                        case .stageManager, .hideWidgets, .hideDesktopIcons, .showHiddenFiles, .hideDock:
                            DesktopDockPreferencesPanel(kind: kind, store: store)
                        case .screenSaver, .lockScreen:
                            LockScreenPreferencesPanel(kind: kind, store: store)
                        case .displaySleep, .trueTone:
                            DisplayUtilityPreferencesPanel(kind: kind, store: store)
                        case .lowPowerMode:
                            LowPowerModePreferencesPanel(store: store)
                        case .emptyTrash:
                            TrashPreferencesPanel(store: store)
                        case .emptyPasteboard:
                            PasteboardPreferencesPanel(store: store)
                        case .hideWindows:
                            HideWindowsPreferencesPanel(store: store)
                        case .ejectDisk:
                            EjectDiskPreferencesPanel(store: store)
                        case .xcodeClean:
                            XcodeCleanPreferencesPanel(store: store)
                        case .energyMode:
                            EnergyModePreferencesPanel(store: store)
                        case .chargeLimit:
                            ChargeLimitPreferencesPanel(store: store)
                        }
                    }

                    Divider()

                    SwitchShortcutSection(kind: kind, store: store)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .controlSize(.small)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(cornerRadius: 11, fillOpacity: 0.10)
    }
}

private struct HandoffPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @Environment(\.locale) private var locale

    private var snapshot: SwitchSnapshot {
        store.snapshots[.handoff] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "arrow.left.arrow.right.circle.fill",
                title: handoffStatusTitle,
                message: snapshot.warning
                    ?? "Continue supported tasks across nearby Apple devices."
            )

            Text("Handoff requires Wi-Fi, Bluetooth, and the same Apple Account on each device.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Turning off Handoff also affects Universal Clipboard, Universal Control, and Sidecar.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    store.toggle(.handoff)
                } label: {
                    Label {
                        Text(verbatim: L10n.localizedResource(snapshot.isOn ? "Turn Off" : "Turn On", locale: locale))
                    } icon: {
                        Image(systemName: "switch.2")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(.handoff))

                Button {
                    store.refreshAsync(.handoff)
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(.handoff))
            }

            Button {
                reportOpenResult(
                    SystemSettingsLinks.openAirDropHandoff(),
                    store: store,
                    failureMessage: "Could not open AirDrop & Handoff settings."
                )
            } label: {
                Label("AirDrop & Handoff", systemImage: "gearshape")
            }
            .buttonStyle(.bordered)
        }
        .onAppear {
            store.refreshAsync(.handoff)
        }
    }

    private var handoffStatusTitle: String {
        if !snapshot.isAvailable { return "Handoff unavailable" }
        return snapshot.isOn ? "Handoff enabled" : "Handoff disabled"
    }
}

private struct BluetoothAudioPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var selectedAddress = BluetoothAudioPreferences.selectedAddress
    @State private var devices: [BluetoothAudioDeviceOption] = []
    @State private var bluetoothAuthorizationMessage: String?
    @State private var bluetoothPoweredOn = true
    @State private var isRefreshingDevices = false
    @State private var pendingDeviceRefresh = false
    @State private var pendingResetMissingSelection = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose the Bluetooth audio device Mac Switch connects from the dashboard.")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            if let bluetoothAuthorizationMessage {
                Text(bluetoothAuthorizationMessage)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.red)
                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBluetoothPrivacy(),
                        store: store,
                        failureMessage: "Could not open Bluetooth privacy settings."
                    )
                } label: {
                    Label("Open Bluetooth Privacy", systemImage: "hand.raised")
                }
                .buttonStyle(.bordered)
            } else if isRefreshingDevices && devices.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking paired audio devices...")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } else if !bluetoothPoweredOn {
                Text("Please turn on Bluetooth.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.red)
                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBluetooth(),
                        store: store,
                        failureMessage: "Could not open Bluetooth settings."
                    )
                } label: {
                    Label("Open Bluetooth Settings", systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)
            } else if devices.isEmpty {
                Text("No paired Bluetooth audio devices found.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.red)
                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBluetooth(),
                        store: store,
                        failureMessage: "Could not open Bluetooth settings."
                    )
                } label: {
                    Label("Pair Audio Device", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            } else {
                if selectedDeviceMissing {
                    RecoveryNotice(
                        symbol: "headphones",
                        title: "Selected device is no longer paired",
                        message: "Mac Switch will not connect a different device until you choose one or reset to Automatic."
                    ) {
                        selectedAddress = ""
                        BluetoothAudioPreferences.selectedAddress = ""
                        reloadDevices(resetMissingSelection: true)
                    }
                }

                Picker("Device:", selection: $selectedAddress) {
                    Text("Automatic (last connected)").tag("")
                    ForEach(devices) { device in
                        Text(device.name + deviceStatusSuffix(device))
                            .tag(device.address)
                    }
                }
                .pickerStyle(.menu)
                .disabled(isRefreshingDevices || store.isActionBusy(.bluetoothAudio))
                .onChange(of: selectedAddress) { _, value in
                    BluetoothAudioPreferences.selectedAddress = value
                    store.refreshAsync(.bluetoothAudio)
                }

                if selectedAddress.isEmpty {
                    if let automaticTargetDevice {
                        Label("Automatic target: \(automaticTargetDevice.name)", systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Choose a device once so Automatic can reconnect it reliably.", systemImage: "info.circle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    reloadDevices(resetMissingSelection: false)
                } label: {
                    Label(isRefreshingDevices ? "Checking..." : "Refresh Devices", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingDevices || store.isActionBusy(.bluetoothAudio))

                if selectedDeviceMissing {
                    Button {
                        selectedAddress = ""
                        BluetoothAudioPreferences.selectedAddress = ""
                        reloadDevices(resetMissingSelection: true)
                    } label: {
                        Label("Use Automatic", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRefreshingDevices || store.isActionBusy(.bluetoothAudio))
                }
            }
        }
        .onAppear {
            selectedAddress = BluetoothAudioPreferences.selectedAddress
            reloadDevices(resetMissingSelection: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reloadDevices(resetMissingSelection: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .bluetoothDeviceConnected)) { _ in
            reloadDevices(resetMissingSelection: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: .bluetoothDeviceDisconnected)) { _ in
            reloadDevices(resetMissingSelection: false)
        }
    }

    private var selectedDeviceMissing: Bool {
        let normalized = BluetoothAudioPreferences.selectedAddress
        return !normalized.isEmpty && !devices.contains {
            BluetoothAudioPreferences.addressesMatch($0.address, normalized)
        }
    }

    private var automaticTargetDevice: BluetoothAudioDeviceOption? {
        guard let address = BluetoothAudioPreferences.automaticTargetAddress(in: devices) else { return nil }
        return devices.first { BluetoothAudioPreferences.addressesMatch($0.address, address) }
    }

    private func deviceStatusSuffix(_ device: BluetoothAudioDeviceOption) -> String {
        if device.isAudioReady {
            return device.isDefaultOutput ? " - current output" : " - audio ready"
        }
        return device.isConnected ? " - connected" : ""
    }

    private func reloadDevices(resetMissingSelection: Bool) {
        guard !isRefreshingDevices else {
            pendingDeviceRefresh = true
            pendingResetMissingSelection = pendingResetMissingSelection || resetMissingSelection
            return
        }
        isRefreshingDevices = true
        let shouldResetMissingSelection = resetMissingSelection

        DispatchQueue.global(qos: .utility).async {
            let authorizationMessage = BluetoothAudioPreferences.authorizationMessage
            let poweredOn = authorizationMessage == nil && BluetoothAudioPreferences.bluetoothPoweredOn
            let refreshedDevices = poweredOn ? BluetoothAudioPreferences.deviceOptions : []

            DispatchQueue.main.async {
                let latestAddress = BluetoothAudioPreferences.selectedAddress
                bluetoothAuthorizationMessage = authorizationMessage
                bluetoothPoweredOn = poweredOn
                devices = refreshedDevices

                if shouldResetMissingSelection,
                   !latestAddress.isEmpty,
                   !refreshedDevices.contains(where: { BluetoothAudioPreferences.addressesMatch($0.address, latestAddress) }) {
                    selectedAddress = ""
                    BluetoothAudioPreferences.selectedAddress = ""
                } else if selectedAddress != latestAddress {
                    selectedAddress = latestAddress
                }

                let shouldRefreshAgain = pendingDeviceRefresh
                let shouldResetAgain = pendingResetMissingSelection
                pendingDeviceRefresh = false
                pendingResetMissingSelection = false
                isRefreshingDevices = false
                store.refreshAsync(.bluetoothAudio)

                if shouldRefreshAgain {
                    reloadDevices(resetMissingSelection: shouldResetAgain)
                }
            }
        }
    }
}

private struct RecoveryNotice: View {
    let symbol: String
    let title: String
    let message: String
    let action: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.orange)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: L10n.localizedResource(title, locale: locale))
                    .font(.system(size: 13.5, weight: .bold))
                Text(verbatim: L10n.localizedResource(message, locale: locale))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button("Fix") {
                action()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(11)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.orange.opacity(0.20), lineWidth: 1)
        )
    }
}

private struct StatusSummaryRow: View {
    let symbol: String
    let title: String
    let message: String
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: L10n.localizedResource(title, locale: locale))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.primary)
                Text(verbatim: L10n.localizedResource(message, locale: locale))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ConfirmationToggle: View {
    let kind: SwitchKind
    let title: String
    @State private var required: Bool

    init(kind: SwitchKind, title: String) {
        self.kind = kind
        self.title = title
        _required = State(initialValue: ActionSafetyPreferences.confirmationRequired(for: kind))
    }

    var body: some View {
        Toggle(title, isOn: Binding(
            get: { required },
            set: { value, _ in
                required = value
                ActionSafetyPreferences.setConfirmationRequired(value, for: kind)
            }
        ))
        .toggleStyle(.checkbox)
        .onAppear {
            required = ActionSafetyPreferences.confirmationRequired(for: kind)
        }
    }
}

private struct ScreenResolutionPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var displays: [DisplayOption] = []
    @State private var selectedDisplayIndex = 0
    @State private var onlyHiDPI = ScreenResolutionPreferences.onlyHiDPI
    @State private var selectedModeID = 0
    @State private var modes: [DisplayModeOption] = []
    @State private var currentResolutionText = "Checking..."
    @State private var isRefreshingDisplays = false
    @State private var pendingDisplayRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if displays.isEmpty && isRefreshingDisplays {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking displays...")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } else if displays.isEmpty {
                RecoveryNotice(
                    symbol: "display.trianglebadge.exclamationmark",
                    title: "No active display found",
                    message: "macOS did not return an online display list. Open Displays or refresh after reconnecting a display."
                ) {
                    reportOpenResult(
                        SystemSettingsLinks.openDisplays(),
                        store: store,
                        failureMessage: "Could not open Displays settings."
                    )
                }
            } else {
                Picker("Display:", selection: $selectedDisplayIndex) {
                    ForEach(displays) { display in
                        Text(display.title).tag(display.id)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: selectedDisplayIndex) { _, value in
                    ScreenResolutionPreferences.setSelectedDisplayIndex(value, in: displays)
                    reloadDisplays()
                    store.refreshAsync(.screenResolution)
                }
                .disabled(isRefreshingDisplays || store.isActionBusy(.screenResolution))

                Toggle("Only show HiDPI modes", isOn: $onlyHiDPI)
                    .toggleStyle(.checkbox)
                    .onChange(of: onlyHiDPI) { _, value in
                        ScreenResolutionPreferences.onlyHiDPI = value
                        reloadDisplays()
                        store.refreshAsync(.screenResolution)
                    }
                    .disabled(isRefreshingDisplays || store.isActionBusy(.screenResolution))

                Picker("Resolution:", selection: $selectedModeID) {
                    Text("Auto lower resolution").tag(0)
                    ForEach(modes) { mode in
                        Text(mode.title).tag(mode.id)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: selectedModeID) { _, value in
                    ScreenResolutionPreferences.setSelectedModeID(value, for: selectedDisplay?.displayID)
                    store.refreshAsync(.screenResolution)
                }
                .disabled(isRefreshingDisplays || store.isActionBusy(.screenResolution))

                if modes.isEmpty {
                    Text("No usable target modes were reported for this display. Turn off the HiDPI filter or open Displays.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Current: \(currentResolutionText)")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    reloadDisplays()
                } label: {
                    Label(isRefreshingDisplays ? "Checking..." : "Refresh Displays", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingDisplays || store.isActionBusy(.screenResolution))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openDisplays(),
                        store: store,
                        failureMessage: "Could not open Displays settings."
                    )
                } label: {
                    Label("Display Settings", systemImage: "display")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            reloadDisplays()
        }
    }

    private var selectedDisplay: DisplayOption? {
        displays.first { $0.id == selectedDisplayIndex } ?? displays.first
    }

    private func reloadDisplays() {
        guard !isRefreshingDisplays else {
            pendingDisplayRefresh = true
            return
        }
        isRefreshingDisplays = true
        currentResolutionText = "Checking..."

        DispatchQueue.global(qos: .utility).async {
            let refreshedDisplays = ScreenResolutionPreferences.displayOptions
            let refreshedDisplayIndex = ScreenResolutionPreferences.selectedDisplayIndex(in: refreshedDisplays)
            let refreshedOnlyHiDPI = ScreenResolutionPreferences.onlyHiDPI
            let selectedDisplay = refreshedDisplays.indices.contains(refreshedDisplayIndex)
                ? refreshedDisplays[refreshedDisplayIndex]
                : refreshedDisplays.first
            let refreshedModes = selectedDisplay.map {
                ScreenResolutionPreferences.modeOptions(for: $0.displayID, onlyHiDPI: refreshedOnlyHiDPI)
            } ?? []
            var refreshedModeID = ScreenResolutionPreferences.selectedModeID(for: selectedDisplay?.displayID)
            if refreshedModeID != 0,
               !refreshedModes.contains(where: { $0.id == refreshedModeID }) {
                refreshedModeID = 0
                ScreenResolutionPreferences.setSelectedModeID(0, for: selectedDisplay?.displayID)
            }
            let currentText: String
            if let selectedDisplay,
               let currentModeTitle = ScreenResolutionPreferences.currentModeTitle(for: selectedDisplay.displayID) {
                currentText = "\(selectedDisplay.title): \(currentModeTitle)"
            } else {
                currentText = "Unknown"
            }

            DispatchQueue.main.async {
                displays = refreshedDisplays
                selectedDisplayIndex = refreshedDisplayIndex
                onlyHiDPI = refreshedOnlyHiDPI
                selectedModeID = refreshedModeID
                modes = refreshedModes
                currentResolutionText = currentText

                let shouldRefreshAgain = pendingDisplayRefresh
                pendingDisplayRefresh = false
                isRefreshingDisplays = false
                store.refreshAsync(.screenResolution)

                if shouldRefreshAgain {
                    reloadDisplays()
                }
            }
        }
    }
}

private struct DoNotDisturbPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var installation = DNDShortcutInstallation()
    @State private var isRefreshing = false
    @State private var pendingRefresh = false
    @State private var statusText = "Checking shortcut installation..."
    @State private var statusIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Default activation duration:")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Picker("Default activation duration", selection: $store.doNotDisturbDuration) {
                ForEach(DoNotDisturbDuration.allCases) { duration in
                    Text(LocalizedStringKey(duration.menuTitle)).tag(duration)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(store.isActionBusy(.doNotDisturb))
            Divider()
            Text("Install these two shortcuts once. Mac Switch then controls Do Not Disturb in the background.")
                .font(.system(size: 13.5))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(DNDShortcut.allCases, id: \.self) { shortcut in
                ShortcutInstallRow(
                    shortcut: shortcut,
                    installed: installation.identifiers[shortcut] != nil,
                    store: store,
                    isDisabled: isRefreshing || store.isActionBusy(.doNotDisturb)
                )
            }
            Text("After adding both, verify setup. Verification briefly turns Do Not Disturb on, then restores it to off. Turn off any active Focus before the first verification.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Verify Setup") { refreshStatus(force: true, verify: true) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!installation.allInstalled || isRefreshing || store.isActionBusy(.doNotDisturb))
                Button("Refresh") { refreshStatus(force: true) }
                    .buttonStyle(.bordered)
                    .disabled(isRefreshing || store.isActionBusy(.doNotDisturb))
                if isRefreshing { ProgressView().controlSize(.small) }
            }
            Text(LocalizedStringKey(statusText))
                .font(.system(size: 12))
                .foregroundStyle(statusIsError ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { refreshStatus(force: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus(force: true)
        }
    }

    private func refreshStatus(force: Bool, verify: Bool = false) {
        guard !isRefreshing else { pendingRefresh = true; return }
        isRefreshing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let backend = DoNotDisturbShortcuts.shared
            let verificationError = verify ? backend.verifySetup() : nil
            let updated = backend.installation(force: force)
            let snapshot = updated.isVerified ? backend.snapshot(force: verify) : nil
            DispatchQueue.main.async {
                installation = updated
                isRefreshing = false
                let error = verificationError ?? updated.error ?? snapshot?.warning
                statusIsError = error != nil
                statusText = error ?? (updated.isVerified
                    ? "Ready. Do Not Disturb runs in the background."
                    : (updated.allInstalled ? "Both shortcuts are installed. Verify setup to continue." : "Add both shortcuts, then return here to verify setup."))
                store.refreshAsync(.doNotDisturb)
                if pendingRefresh {
                    pendingRefresh = false
                    // Keep a failed verification visible until the next explicit action.
                    if verificationError == nil { refreshStatus(force: true) }
                }
            }
        }
    }
}

private struct ShortcutInstallRow: View {
    let shortcut: DNDShortcut
    let installed: Bool
    @ObservedObject var store: SwitchStore
    var isDisabled = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: installed ? "checkmark.circle.fill" : "arrow.down.circle")
                .foregroundStyle(installed ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(shortcut.name)
                    .font(.system(size: 13.5, weight: .medium))
                Text(installed ? "Installed" : "Not installed")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(installed ? "Reinstall" : "Install") {
                guard let url = shortcut.resourceURL else {
                    store.lastError = "Do Not Disturb setup is unavailable in this version of Mac Switch."
                    return
                }
                openWorkspaceURLOrReport(url, store: store, failureMessage: "Could not open the Do Not Disturb shortcut installer.")
            }
            .buttonStyle(.bordered)
            .disabled(isDisabled)
        }
    }
}

private struct KeepAwakePreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var sleepDisabled = false
    @State private var helperReady = false
    @State private var sleepStatusLoading = false
    @State private var pendingSleepStatusRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "cup.and.saucer.fill",
                title: store.snapshots[.keepAwake]?.isOn == true ? "Keep Awake active" : "Keep Awake ready",
                message: store.keepAwakeWhenLidClosed
                    ? sleepStatusMessage
                    : "Keep Awake prevents idle sleep for the selected duration."
            )

            Text("Default activation duration:")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Picker("Default activation duration", selection: Binding(
                get: { store.keepAwakeDuration },
                set: { value, _ in store.setKeepAwakeDuration(value) }
            )) {
                ForEach(KeepAwakeDuration.allCases) { duration in
                    Text(LocalizedStringKey(duration.menuTitle)).tag(duration)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(store.isActionBusy(.keepAwake))

            Divider()

            Toggle("Keep awake when the lid is closed", isOn: Binding(
                get: { store.keepAwakeWhenLidClosed },
                set: { value, _ in store.setKeepAwakeWhenLidClosed(value) }
            ))
            .disabled(store.isActionBusy(.keepAwake))

            Text("Authorize Keep Awake once with your Mac password. Later changes and updates do not ask again.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                if helperReady {
                    PrivilegedHelperStatusRow(store: store, readyTitle: "Keep Awake access is ready")
                    if store.snapshots[.keepAwake]?.isOn == true {
                        Button("Apply to current session") { store.retryKeepAwakeLidSetup() }
                            .disabled(store.isActionBusy(.keepAwake))
                    }
                } else {
                    Button("Authorize Keep Awake") { store.installPrivilegedHelper(for: .keepAwake) }
                        .disabled(store.privilegedHelperInstalling || store.isActionBusy(.keepAwake))
                    if store.privilegedHelperInstalling { ProgressView().controlSize(.small) }
                }
            }

            HStack(spacing: 10) {
                Button {
                    refreshSleepStatus()
                    store.refreshAsync(.keepAwake)
                } label: {
                    Label(sleepStatusLoading ? "Checking..." : "Refresh Status", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(sleepStatusLoading || store.isActionBusy(.keepAwake))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBattery(),
                        store: store,
                        failureMessage: "Could not open Battery settings."
                    )
                } label: {
                    Label("Battery", systemImage: "battery.50percent")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear { refreshSleepStatus() }
        .onChange(of: store.privilegedHelperRevision) { _, _ in refreshSleepStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSleepStatus()
        }
    }

    private func refreshSleepStatus() {
        guard !sleepStatusLoading else {
            pendingSleepStatusRefresh = true
            return
        }
        sleepStatusLoading = true
        DispatchQueue.global(qos: .utility).async {
            let disabled = KeepAwakePreferences.sleepDisabled
            let ready = SleepHelperClient.shared.isReady
            DispatchQueue.main.async {
                sleepDisabled = disabled
                helperReady = ready
                let shouldRefreshAgain = pendingSleepStatusRefresh
                pendingSleepStatusRefresh = false
                sleepStatusLoading = false
                if shouldRefreshAgain {
                    refreshSleepStatus()
                }
            }
        }
    }

    private var sleepStatusMessage: String {
        if sleepStatusLoading {
            return "Checking system sleep status..."
        }
        return sleepDisabled
            ? "System sleep is disabled while Keep Awake is active."
            : "Authorize Keep Awake once with your Mac password. Later changes and updates do not ask again."
    }
}

private struct DarkModePreferencesPanel: View {
    @ObservedObject var store: SwitchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Schedule:", selection: $store.darkModeScheduleMode) {
                ForEach(DarkModeScheduleMode.allCases) { mode in
                    Text(LocalizedStringKey(mode.title)).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .disabled(store.isActionBusy(.darkMode))

            if store.darkModeScheduleMode == .custom {
                TimeOfDayPickerRow(label: "From", time: $store.darkModeScheduleStart)
                    .disabled(store.isActionBusy(.darkMode))
                TimeOfDayPickerRow(label: "To", time: $store.darkModeScheduleEnd)
                    .disabled(store.isActionBusy(.darkMode))

                Text("Dark Mode will turn on from \(store.darkModeScheduleStart.display) to \(store.darkModeScheduleEnd.display).")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.darkModeScheduleMode == .sunriseSunset {
                Text(store.darkModeSunScheduleDescription)
                    .font(.system(size: 13))
                    .foregroundStyle(darkModeLocationNeedsAttention ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Dark Mode turns on at sunset and turns off at sunrise.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        store.requestDarkModeLocation()
                    } label: {
                        Label("Refresh Location", systemImage: "location")
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isActionBusy(.darkMode))

                    if darkModeLocationNeedsAttention {
                        Button {
                            reportOpenResult(
                                SystemSettingsLinks.openLocationServices(),
                                store: store,
                                failureMessage: "Could not open Location Services settings."
                            )
                        } label: {
                            Label("Open Location Settings", systemImage: "gearshape")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isActionBusy(.darkMode))
                    }
                }
            } else {
                Text("Use the dashboard switch or global shortcut to change Dark Mode manually.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var darkModeLocationNeedsAttention: Bool {
        let status = store.darkModeSunScheduleDescription.lowercased()
        return status.contains("not available")
            || status.contains("denied")
            || status.contains("restricted")
            || status.contains("off")
            || status.contains("failed")
    }
}

private struct NightShiftPreferencesPanel: View {
    @ObservedObject var store: SwitchStore

    var body: some View {
        NightShiftSettingsPanel(store: store, model: store.nightShiftSettings)
    }
}

private struct NightShiftSettingsPanel: View {
    @ObservedObject var store: SwitchStore
    @ObservedObject var model: NightShiftSettingsModel
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.isSupported == true {
                if let currentStatus = model.currentStatus {
                    Label {
                        Text(verbatim: L10n.localizedResource(currentStatus, locale: locale))
                    } icon: { Image(systemName: "clock") }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                NightShiftScheduleControls(model: model, isBusy: model.isBusy)
                if let lastChange = model.lastChange {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Last change").font(.system(size: 12.5, weight: .semibold))
                        Text(verbatim: lastChangeDescription(lastChange))
                            .font(.system(size: 12.5)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Label("External-display results vary by hardware.", systemImage: "display")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary)
            } else {
                NightShiftSupportNotice(isSupported: model.isSupported)
            }
            if let status = model.statusText {
                Text(verbatim: L10n.localizedRuntimeMessage(status, locale: locale))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.hasError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { model.refresh() } label: {
                    Label(model.isRefreshing ? "Checking..." : "Refresh Status", systemImage: "arrow.clockwise")
                }
                .disabled(model.isBusy)
                Button {
                    reportOpenResult(SystemSettingsLinks.openDisplays(), store: store, failureMessage: "Could not open Displays settings.")
                } label: { Label("Display Settings", systemImage: "display") }
            }
            .buttonStyle(.bordered)
        }
        .modifier(NightShiftSettingsRefresh(store: store, model: model))
    }

    private func lastChangeDescription(_ record: NightShiftChangeRecord) -> String {
        let time = record.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
        let cause = L10n.localizedResource(record.cause.description(enabled: record.enabled), locale: locale)
        return "\(time) · \(cause)"
    }
}

private struct NightShiftOptionsButton: View {
    @ObservedObject var store: SwitchStore
    let isPresented: Bool
    let openOptions: () -> Void

    var body: some View {
        DashboardScheduleButton(isPresented: isPresented, action: openOptions)
        .accessibilityLabel(Text("Night Shift options"))
        .help("Choose a schedule and switch behavior")
    }
}

private struct NightShiftQuickMenu: View {
    @ObservedObject var store: SwitchStore
    @ObservedObject var model: NightShiftSettingsModel
    let availableHeight: CGFloat
    let hideDisabledReason: String?
    let configure: () -> Void
    let hideFromMenu: () -> Void
    let dismiss: () -> Void

    private var contentHeight: CGFloat {
        let options: CGFloat = model.preset == .custom && model.isSupported == true ? 185 : 141
        return options + (model.hasError ? 40 : 0)
    }

    var body: some View {
        QuickOptionsCard(title: store.switchTitle(.nightShift), symbol: "moon.stars.fill", tint: SwitchKind.nightShift.accentColor,
                         contentHeight: contentHeight, availableHeight: availableHeight, hideDisabledReason: hideDisabledReason,
                         configure: configure, hideFromMenu: hideFromMenu, dismiss: dismiss) {
            VStack(spacing: 0) {
                if model.isSupported == true {
                    ForEach(NightShiftSchedulePreset.allCases) { preset in
                        QuickMenuChoice(title: preset.title, isSelected: model.preset == preset, isEnabled: !model.isBusy) {
                            model.applyPreset(preset)
                        }
                    }
                    if model.preset == .custom {
                        NightShiftQuickTimeEditor(model: model).frame(height: 44)
                    }
                    QuickMenuDivider()
                    QuickMenuToggle(title: "Keep the switch as set",
                                    explanation: model.keepsSwitchState
                                        ? "The switch stays as you set it, whatever the schedule."
                                        : "Like Control Center, a change lasts until the next scheduled time.",
                                    isOn: Binding(get: { model.keepsSwitchState }, set: { model.updateKeepsSwitchState($0) }),
                                    isEnabled: !model.isBusy)
                } else {
                    NightShiftSupportNotice(isSupported: model.isSupported).padding(8)
                }
                if model.hasError, let status = model.statusText {
                    NightShiftQuickError(message: status).frame(height: 40)
                }
            }
        }
        .modifier(NightShiftSettingsRefresh(store: store, model: model))
    }
}

private struct NightShiftQuickError: View {
    let message: String
    @Environment(\.locale) private var locale
    var body: some View {
        Text(verbatim: L10n.localizedRuntimeMessage(message, locale: locale))
            .font(.system(size: 11)).foregroundStyle(.red)
            .lineLimit(2).padding(.horizontal, 6)
            .help(Text(verbatim: L10n.localizedRuntimeMessage(message, locale: locale)))
    }
}

private struct NightShiftQuickTimeEditor: View {
    @ObservedObject var model: NightShiftSettingsModel
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            QuickTimeField(title: "From", time: Binding(get: { model.customSchedule.start }, set: { model.setCustomStart($0) }))
            QuickTimeField(title: "To", time: Binding(get: { model.customSchedule.end }, set: { model.setCustomEnd($0) }))
            Button("Apply") { model.applyPreset(.custom) }
            .font(.system(size: 11, weight: .medium))
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(!model.customScheduleHasChanges || model.isBusy)
            .accessibilityLabel(Text("Apply Custom Schedule"))
            .help("Apply Custom Schedule")
        }
        .disabled(model.isBusy)
        .padding(.horizontal, 6)
    }
}

private struct QuickTimeField: View {
    let title: String
    @Binding var time: TimeOfDay
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).font(.system(size: 10.5)).foregroundStyle(Color.primary.opacity(0.72))
            DatePicker(LocalizedStringKey(title), selection: date, displayedComponents: [.hourAndMinute])
                .datePickerStyle(.field).labelsHidden().controlSize(.small)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var date: Binding<Date> {
        Binding(get: {
            Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .distantPast
        }, set: { value in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: value)
            time = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        })
    }
}

private struct NightShiftSupportNotice: View {
    let isSupported: Bool?
    var body: some View {
        Label(isSupported == nil ? "Checking Night Shift support..." : "The current Mac or display did not report Night Shift support.",
              systemImage: isSupported == nil ? "clock" : "display")
            .font(.system(size: 12.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct NightShiftSettingsRefresh: ViewModifier {
    @ObservedObject var store: SwitchStore
    let model: NightShiftSettingsModel
    func body(content: Content) -> some View {
        content
            .onAppear { model.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .nightShiftStatusDidChange)) { _ in model.refresh() }
            .onChange(of: store.isActionBusy(.nightShift)) { _, busy in
                if !busy { model.refresh() }
            }
    }
}

private struct NightShiftScheduleControls: View {
    @ObservedObject var model: NightShiftSettingsModel
    let isBusy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Schedule", selection: Binding(get: { model.preset }, set: { model.applyPreset($0) })) {
                ForEach(NightShiftSchedulePreset.allCases) { preset in
                    Text(LocalizedStringKey(preset.title)).tag(preset)
                }
            }
            .pickerStyle(.menu).disabled(isBusy)
            if model.preset == .custom {
                VStack(alignment: .leading, spacing: 8) {
                    TimeOfDayPickerRow(label: "From", time: Binding(get: { model.customSchedule.start }, set: { model.setCustomStart($0) }))
                    TimeOfDayPickerRow(label: "To", time: Binding(get: { model.customSchedule.end }, set: { model.setCustomEnd($0) }))
                    Button { model.applyPreset(.custom) } label: {
                        Label("Apply Custom Schedule", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.customScheduleHasChanges || isBusy)
                }
                .disabled(isBusy)
            }
            Divider()
            Toggle("Keep the switch as set", isOn: Binding(get: { model.keepsSwitchState }, set: { model.updateKeepsSwitchState($0) }))
                .toggleStyle(.checkbox)
                .font(.system(size: 14))
                .disabled(isBusy)
            Text(LocalizedStringKey(model.keepsSwitchState
                                    ? "The switch stays as you set it, whatever the schedule."
                                    : "Like Control Center, a change lasts until the next scheduled time."))
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct TimeOfDayPickerRow: View {
    let label: String
    @Binding var time: TimeOfDay

    var body: some View {
        HStack(spacing: 10) {
            Text(LocalizedStringKey(label))
                .frame(width: 46, alignment: .trailing)
            Stepper(value: Binding(
                get: { time.hour },
                set: { value, _ in time = TimeOfDay(hour: min(max(value, 0), 23), minute: time.minute) }
            ), in: 0...23) {
                Text(String(format: "%02d", time.hour))
                    .monospacedDigit()
                    .frame(width: 30)
            }
            Stepper(value: Binding(
                get: { time.minute },
                set: { value, _ in time = TimeOfDay(hour: time.hour, minute: min(max(value, 0), 59)) }
            ), in: 0...59, step: 5) {
                Text(String(format: "%02d", time.minute))
                    .monospacedDigit()
                    .frame(width: 30)
            }
        }
        .font(.system(size: 14))
    }
}

private struct PlayMusicPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var selectedPlayer = PlayMusicPreferences.selectedPlayer
    @State private var playerInfos: [PlayMusicPlayerInfo] = []
    @State private var isRefreshingPlayers = false
    @State private var pendingPlayersRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Player:", selection: $selectedPlayer) {
                ForEach(PlayMusicPlayerSelection.allCases) { player in
                    Text(player.title).tag(player)
                }
            }
            .pickerStyle(.menu)
            .disabled(isRefreshingPlayers || store.isActionBusy(.playMusic))
            .onChange(of: selectedPlayer) { _, value in
                PlayMusicPreferences.selectedPlayer = value
                store.refreshAsync(.playMusic)
            }

            Text("Automatic controls the running player, preferring the one that is currently playing. Choose a specific player to make the dashboard switch always target it.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                if isRefreshingPlayers && playerInfos.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking installed players...")
                            .font(.system(size: 13.2, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(playerInfos) { info in
                        HStack(spacing: 8) {
                            Image(systemName: info.isRunning ? "play.circle.fill" : (info.isInstalled ? "checkmark.circle.fill" : "minus.circle"))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(info.isRunning ? Color.green : (info.isInstalled ? Color.secondary : Color.orange))
                                .frame(width: 18)
                            Text(info.displayName)
                                .font(.system(size: 13.2, weight: .medium))
                            Spacer()
                            Text(info.isRunning ? "Running" : (info.isInstalled ? "Installed" : "Not installed"))
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(info.isInstalled ? Color.secondary : Color.orange)
                        }
                    }
                }
            }
            .padding(10)
            .background(PreferencesColors.subduedFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            HStack(spacing: 10) {
                if let target = openTarget {
                    Button {
                        if reportOpenResult(
                            PlayMusicPreferences.open(target),
                            store: store,
                            failureMessage: "Could not open \(target.displayName)."
                        ) {
                            refreshPlayersSoon()
                        }
                    } label: {
                        Label("Open \(target.displayName)", systemImage: "play.rectangle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRefreshingPlayers || store.isActionBusy(.playMusic))
                }

                Button {
                    refreshPlayers()
                } label: {
                    Label(isRefreshingPlayers ? "Checking..." : "Refresh Players", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingPlayers || store.isActionBusy(.playMusic))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openAutomation(),
                        store: store,
                        failureMessage: "Could not open Automation settings."
                    )
                } label: {
                    Label("Review Automation", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
            }

            if let snapshot = store.snapshots[.playMusic] {
                Text(snapshot.warning ?? snapshot.subtitle ?? "No active player")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(snapshot.warning == nil ? Color.secondary : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            selectedPlayer = PlayMusicPreferences.selectedPlayer
            refreshPlayers()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPlayers()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshPlayers()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshPlayers()
        }
    }

    private var openTarget: PlayMusicPlayerInfo? {
        if selectedPlayer == .automatic {
            if let music = playerInfos.first(where: { $0.selection == .music && $0.isInstalled }) {
                return music
            }
            return playerInfos.first { $0.isInstalled }
        }
        return playerInfos.first { $0.selection == selectedPlayer && $0.isInstalled }
    }

    private func refreshPlayers() {
        guard !isRefreshingPlayers else {
            pendingPlayersRefresh = true
            return
        }
        isRefreshingPlayers = true
        DispatchQueue.global(qos: .utility).async {
            let refreshedPlayers = PlayMusicPreferences.playerInfos
            DispatchQueue.main.async {
                playerInfos = refreshedPlayers
                let shouldRefreshAgain = pendingPlayersRefresh
                pendingPlayersRefresh = false
                isRefreshingPlayers = false
                store.refreshAsync(.playMusic)
                if shouldRefreshAgain {
                    refreshPlayers()
                }
            }
        }
    }

    private func refreshPlayersSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            refreshPlayers()
            store.refreshAsync(.playMusic)
        }
    }
}

private struct EjectDiskPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var excludedPaths: [String] = []
    @State private var mountedVolumes: [EjectableVolumeOption] = []
    @State private var isRefreshingVolumes = false
    @State private var pendingVolumesRefresh = false
    private static let exclusionSelectionError = "Choose a removable or ejectable volume to exclude."

    private var snapshot: SwitchSnapshot {
        store.snapshots[.ejectDisk] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: snapshot.isAvailable ? "externaldrive.fill" : "externaldrive.badge.xmark")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(snapshot.isAvailable ? Color.accentColor : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.subtitle ?? "No ejectable disks")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Only removable or ejectable volumes that are not excluded will be ejected.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            ConfirmationToggle(kind: .ejectDisk, title: "Ask before ejecting disks")

            Text("Mounted removable volumes:")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            if mountedVolumes.isEmpty && isRefreshingVolumes {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking removable volumes...")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } else if mountedVolumes.isEmpty {
                Text("No removable or ejectable volumes are currently mounted.")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(mountedVolumes) { volume in
                            HStack(spacing: 9) {
                                Image(systemName: volume.isExcluded ? "externaldrive.badge.xmark" : "externaldrive.fill")
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(volume.isExcluded ? Color.secondary : Color.accentColor)
                                    .frame(width: 22)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(volume.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(volume.path)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer(minLength: 8)

                                SettingsPill(
                                    text: volume.isBuiltInExcluded ? "Protected" : (volume.isExcluded ? "Excluded" : "Included"),
                                    color: volume.isExcluded ? Color.secondary : Color.accentColor
                                )

                                Button {
                                    if volume.isExcluded {
                                        EjectDiskPreferences.include(volume.path)
                                        clearExclusionSelectionError()
                                    } else if EjectDiskPreferences.exclude(volume.url) {
                                        clearExclusionSelectionError()
                                    } else {
                                        store.lastError = Self.exclusionSelectionError
                                    }
                                    refresh()
                                } label: {
                                    Text(volume.isBuiltInExcluded ? "Protected" : (volume.isExcluded ? "Include" : "Exclude"))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(volume.isBuiltInExcluded || isRefreshingVolumes || store.isActionBusy(.ejectDisk))
                                .help(volume.isBuiltInExcluded
                                      ? "This volume is excluded by default to avoid ejecting a system or Boot Camp volume."
                                      : (volume.isExcluded ? "Remove this saved exclusion." : "Exclude this volume from Eject Disk."))
                            }
                            .padding(10)
                            .background(PreferencesColors.subduedFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                .frame(maxHeight: 156)
            }

            Text("Saved exclusions:")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)

            if excludedPaths.isEmpty {
                Text("No excluded disks.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(excludedPaths, id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(systemName: "externaldrive")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(URL(fileURLWithPath: path).lastPathComponent)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(path)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Button {
                                    EjectDiskPreferences.remove(path)
                                    clearExclusionSelectionError()
                                    refresh()
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .disabled(isRefreshingVolumes || store.isActionBusy(.ejectDisk))
                            }
                            .font(.system(size: 13.5))
                        }
                    }
                }
                .frame(maxHeight: 118)
            }

            HStack(spacing: 10) {
                Button {
                    store.trigger(.ejectDisk)
                    scheduleAfterSwitchActionSettles(store: store, kind: .ejectDisk) {
                        refresh()
                    }
                } label: {
                    Label(ejectActionTitle, systemImage: "eject.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || isRefreshingVolumes || store.isActionBusy(.ejectDisk))

                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = true
                    panel.prompt = "Exclude"
                    if panel.runModal() == .OK {
                        if !EjectDiskPreferences.add(panel.urls) {
                            store.lastError = Self.exclusionSelectionError
                        } else {
                            clearExclusionSelectionError()
                        }
                        refresh()
                    }
                } label: {
                    Label("Choose Exclusions", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingVolumes || store.isActionBusy(.ejectDisk))

                Button {
                    refresh()
                } label: {
                    Label(isRefreshingVolumes ? "Checking..." : "Refresh Disks", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingVolumes || store.isActionBusy(.ejectDisk))

                Button {
                    openWorkspaceURLOrReport(
                        AppLinks.diskUtility,
                        store: store,
                        failureMessage: "Could not open Disk Utility."
                    )
                } label: {
                    Label("Disk Utility", systemImage: "internaldrive")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        guard !isRefreshingVolumes else {
            pendingVolumesRefresh = true
            return
        }
        isRefreshingVolumes = true
        DispatchQueue.global(qos: .utility).async {
            let excluded = EjectDiskPreferences.excludedPaths
            let volumes = EjectDiskPreferences.mountedVolumeOptions
            DispatchQueue.main.async {
                excludedPaths = excluded
                mountedVolumes = volumes
                let shouldRefreshAgain = pendingVolumesRefresh
                pendingVolumesRefresh = false
                isRefreshingVolumes = false
                store.refreshAsync(.ejectDisk)
                if shouldRefreshAgain {
                    refresh()
                }
            }
        }
    }

    private func clearExclusionSelectionError() {
        if store.lastError == Self.exclusionSelectionError {
            store.clearLastError()
        }
    }

    private var ejectActionTitle: String {
        if store.actionsPreparing.contains(.ejectDisk) {
            return "Checking..."
        }
        return store.actionsInProgress.contains(.ejectDisk) ? "Ejecting..." : "Eject Now"
    }
}

private struct XcodeCleanPreferencesPanel: View {
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[.xcodeClean] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: snapshot.isAvailable ? "checkmark.circle.fill" : "info.circle.fill")
                    .foregroundStyle(snapshot.isAvailable ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.subtitle ?? "DerivedData status unknown")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Mac Switch removes the contents of Xcode DerivedData and then refreshes the size estimate.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ConfirmationToggle(kind: .xcodeClean, title: "Ask before cleaning DerivedData")

            HStack(spacing: 10) {
                Button {
                    store.trigger(.xcodeClean)
                } label: {
                    Label(store.isActionBusy(.xcodeClean) ? "Cleaning..." : "Clean Now", systemImage: "hammer.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(.xcodeClean))

                Button {
                    XcodeCleanPreferences.refreshSizeEstimate()
                    store.refreshAsync(.xcodeClean)
                } label: {
                    Label("Refresh Size", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isRefreshing || store.isActionBusy(.xcodeClean))

                Button {
                    reportOpenResult(
                        XcodeCleanPreferences.revealDerivedData(),
                        store: store,
                        failureMessage: "Could not reveal Xcode DerivedData."
                    )
                } label: {
                    Label("Reveal", systemImage: "folder")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            store.refreshAsync(.xcodeClean)
        }
    }
}

private struct MicrophonePreferencesPanel: View {
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[.muteMicrophone] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: snapshot.isAvailable ? "mic.fill" : "mic.slash.fill",
                title: snapshot.isAvailable ? (snapshot.isOn ? "Microphone muted" : "Microphone active") : "Microphone control unavailable",
                message: snapshot.warning ?? snapshot.subtitle ?? "Mac Switch controls the default input device when macOS exposes mute or input volume."
            )

            HStack(spacing: 10) {
                Button {
                    store.toggle(.muteMicrophone)
                } label: {
                    Label(snapshot.isOn ? "Unmute" : "Mute", systemImage: snapshot.isOn ? "mic.fill" : "mic.slash.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(.muteMicrophone))

                Button {
                    store.refreshAsync(.muteMicrophone)
                } label: {
                    Label("Refresh Input", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(.muteMicrophone))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openSound(),
                        store: store,
                        failureMessage: "Could not open Sound settings."
                    )
                } label: {
                    Label("Sound Settings", systemImage: "speaker.wave.2")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            store.refreshAsync(.muteMicrophone)
        }
    }
}

private struct DesktopDockPreferencesPanel: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[kind] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: kind.modernSymbol,
                title: snapshot.isAvailable ? (snapshot.isOn ? "Currently enabled" : "Currently disabled") : "Needs attention",
                message: snapshot.warning ?? snapshot.subtitle ?? kind.preferenceDescription
            )

            HStack(spacing: 10) {
                Button {
                    store.toggle(kind)
                } label: {
                    Label(snapshot.isOn ? "Off" : "On", systemImage: "switch.2")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(kind))

                Button {
                    store.refreshAsync(kind)
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(kind))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openDesktopDock(),
                        store: store,
                        failureMessage: "Could not open Desktop & Dock settings."
                    )
                } label: {
                    Label("Settings", systemImage: "dock.rectangle")
                }
                .buttonStyle(.bordered)
            }

            Text("These switches update Finder, Dock, or WindowManager defaults and refresh the affected system process when macOS accepts the change.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            store.refreshAsync(kind)
        }
    }
}

private struct TrashPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var itemCount = 0
    @State private var isRefreshingCount = false
    @State private var pendingCountRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "trash.fill",
                title: trashTitle,
                message: "Empty Trash uses Finder automation so macOS can perform the same operation as Finder."
            )

            ConfirmationToggle(kind: .emptyTrash, title: "Ask before emptying Trash")

            HStack(spacing: 10) {
                Button {
                    store.trigger(.emptyTrash)
                    scheduleAfterSwitchActionSettles(store: store, kind: .emptyTrash) {
                        refreshCount()
                    }
                } label: {
                    Label(emptyTrashActionTitle, systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(itemCount == 0 || isRefreshingCount || store.isActionBusy(.emptyTrash))

                Button {
                    refreshCount()
                } label: {
                    Label(isRefreshingCount ? "Checking..." : "Refresh Count", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingCount || store.isActionBusy(.emptyTrash))

                Button {
                    reportOpenResult(
                        TrashPreferences.openTrash(),
                        store: store,
                        failureMessage: "Could not open Trash."
                    )
                } label: {
                    Label("Open Trash", systemImage: "folder")
                }
                .buttonStyle(.bordered)

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openAutomation(),
                        store: store,
                        failureMessage: "Could not open Automation settings."
                    )
                } label: {
                    Label("Automation", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            refreshCount()
        }
    }

    private var trashTitle: String {
        if isRefreshingCount && itemCount == 0 {
            return "Checking Trash..."
        }
        return itemCount == 0 ? "Trash empty" : "\(itemCount) item\(itemCount == 1 ? "" : "s") in Trash"
    }

    private var emptyTrashActionTitle: String {
        if store.actionsPreparing.contains(.emptyTrash) {
            return "Checking..."
        }
        return store.actionsInProgress.contains(.emptyTrash) ? "Emptying..." : "Empty Now"
    }

    private func refreshCount() {
        guard !isRefreshingCount else {
            pendingCountRefresh = true
            return
        }
        isRefreshingCount = true
        DispatchQueue.global(qos: .utility).async {
            let count = TrashPreferences.itemCount
            DispatchQueue.main.async {
                itemCount = count
                let shouldRefreshAgain = pendingCountRefresh
                pendingCountRefresh = false
                isRefreshingCount = false
                store.refreshAsync(.emptyTrash)
                if shouldRefreshAgain {
                    refreshCount()
                }
            }
        }
    }

}

private struct PasteboardPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var itemCount = 0
    @State private var isRefreshingCount = false
    @State private var pendingCountRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "doc.on.clipboard",
                title: pasteboardTitle,
                message: "Clear the general pasteboard without touching files or app documents."
            )

            ConfirmationToggle(kind: .emptyPasteboard, title: "Ask before clearing pasteboard")

            HStack(spacing: 10) {
                Button {
                    store.trigger(.emptyPasteboard)
                    scheduleAfterSwitchActionSettles(store: store, kind: .emptyPasteboard) {
                        refreshCount()
                    }
                } label: {
                    Label(pasteboardActionTitle, systemImage: "xmark.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(itemCount == 0 || isRefreshingCount || store.isActionBusy(.emptyPasteboard))

                Button {
                    refreshCount()
                } label: {
                    Label(isRefreshingCount ? "Checking..." : "Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingCount || store.isActionBusy(.emptyPasteboard))
            }
        }
        .onAppear {
            refreshCount()
        }
    }

    private var pasteboardTitle: String {
        if isRefreshingCount && itemCount == 0 {
            return "Checking Pasteboard..."
        }
        return itemCount == 0 ? "Pasteboard empty" : "\(itemCount) item\(itemCount == 1 ? "" : "s") on pasteboard"
    }

    private var pasteboardActionTitle: String {
        if store.actionsPreparing.contains(.emptyPasteboard) {
            return "Checking..."
        }
        return store.actionsInProgress.contains(.emptyPasteboard) ? "Clearing..." : "Clear Now"
    }

    private func refreshCount() {
        guard !isRefreshingCount else {
            pendingCountRefresh = true
            return
        }
        isRefreshingCount = true
        DispatchQueue.main.async {
            let count = PasteboardPreferences.itemCount
            itemCount = count
            let shouldRefreshAgain = pendingCountRefresh
            pendingCountRefresh = false
            isRefreshingCount = false
            store.refreshAsync(.emptyPasteboard)
            if shouldRefreshAgain {
                refreshCount()
            }
        }
    }

}

private struct HideWindowsPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var hiddenCount = 0
    @State private var hidableCount = 0
    @State private var isRefreshingCounts = false
    @State private var isShowingHidden = false
    @State private var pendingCountsRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "macwindow.on.rectangle",
                title: hiddenWindowsTitle,
                message: hiddenCount == 0
                    ? "Hide Windows hides regular running apps except Mac Switch."
                    : "\(hiddenCount) app\(hiddenCount == 1 ? "" : "s") already hidden."
            )

            HStack(spacing: 10) {
                Button {
                    store.trigger(.hideWindows)
                    scheduleAfterSwitchActionSettles(store: store, kind: .hideWindows) {
                        refreshCounts()
                    }
                } label: {
                    Label(hideWindowsActionTitle, systemImage: "eye.slash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(hidableCount == 0 || isRefreshingCounts || isShowingHidden || store.isActionBusy(.hideWindows))

                Button {
                    showHiddenApps()
                } label: {
                    Label(isShowingHidden ? "Showing..." : "Show Hidden", systemImage: "eye")
                }
                .buttonStyle(.bordered)
                .disabled(hiddenCount == 0 || isRefreshingCounts || isShowingHidden || store.isActionBusy(.hideWindows))

                Button {
                    refreshCounts()
                    store.refreshAsync(.hideWindows)
                } label: {
                    Label(isRefreshingCounts ? "Checking..." : "Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshingCounts || isShowingHidden || store.isActionBusy(.hideWindows))
            }
        }
        .onAppear {
            refreshCounts()
            store.refreshAsync(.hideWindows)
        }
    }

    private var hiddenWindowsTitle: String {
        if isRefreshingCounts && hidableCount == 0 {
            return "Checking visible apps..."
        }
        return "\(hidableCount) visible app\(hidableCount == 1 ? "" : "s") can be hidden"
    }

    private var hideWindowsActionTitle: String {
        if store.actionsPreparing.contains(.hideWindows) {
            return "Checking..."
        }
        return store.actionsInProgress.contains(.hideWindows) ? "Hiding..." : "Hide Now"
    }

    private func showHiddenApps() {
        guard !isShowingHidden else { return }
        isShowingHidden = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = HideWindowsPreferences.unhideAll()
            DispatchQueue.main.async {
                isShowingHidden = false
                if !result.failed.isEmpty {
                    store.lastError = "Could not show \(HideWindowsPreferences.joinedAppNames(result.failed))."
                } else if store.lastError?.hasPrefix("Could not show ") == true {
                    store.clearLastError()
                }
                refreshCountsSoon()
                store.refreshAsync(.hideWindows)
            }
        }
    }

    private func refreshCounts() {
        guard !isRefreshingCounts else {
            pendingCountsRefresh = true
            return
        }
        isRefreshingCounts = true
        DispatchQueue.main.async {
            let hidable = HideWindowsPreferences.hidableApps.count
            let hidden = HideWindowsPreferences.hiddenApps.count
            hidableCount = hidable
            hiddenCount = hidden
            let shouldRefreshAgain = pendingCountsRefresh
            pendingCountsRefresh = false
            isRefreshingCounts = false
            store.refreshAsync(.hideWindows)
            if shouldRefreshAgain {
                refreshCounts()
            }
        }
    }

    private func refreshCountsSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            refreshCounts()
        }
    }
}

private struct LockScreenPreferencesPanel: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[kind] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: kind == .screenSaver ? "display" : "lock.display",
                title: kind == .screenSaver ? "Screen saver action" : "Lock screen action",
                message: snapshot.warning ?? snapshot.subtitle ?? kind.preferenceDescription
            )

            HStack(spacing: 10) {
                Button {
                    store.trigger(kind)
                } label: {
                    Label(lockActionTitle, systemImage: kind.actionSymbol)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(kind))

                Button {
                    store.refreshAsync(kind)
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(kind))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openLockScreen(),
                        store: store,
                        failureMessage: "Could not open Lock Screen settings."
                    )
                } label: {
                    Label("Lock Screen Settings", systemImage: "lock.display")
                }
                .buttonStyle(.bordered)

                if kind == .lockScreen {
                    Button {
                        reportOpenResult(
                            SystemSettingsLinks.openAutomation(),
                            store: store,
                            failureMessage: "Could not open Automation settings."
                        )
                    } label: {
                        Label("Automation", systemImage: "gearshape")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .onAppear {
            store.refreshAsync(kind)
        }
    }

    private var lockActionTitle: String {
        if store.isActionBusy(kind) {
            return kind == .screenSaver ? "Starting..." : "Locking..."
        }
        return kind == .screenSaver ? "Start Screen Saver" : "Lock Now"
    }
}

private struct DisplayUtilityPreferencesPanel: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[kind] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: kind == .displaySleep ? "display.trianglebadge.exclamationmark" : "sun.max.fill",
                title: displayTitle,
                message: snapshot.warning ?? snapshot.subtitle ?? kind.preferenceDescription
            )

            HStack(spacing: 10) {
                Button {
                    if kind.isMomentaryAction {
                        store.trigger(kind)
                    } else {
                        store.toggle(kind)
                    }
                } label: {
                    Label(actionTitle, systemImage: kind.isMomentaryAction ? kind.actionSymbol : "switch.2")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(kind))

                Button {
                    store.refreshAsync(kind)
                } label: {
                    Label("Refresh Display", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(kind))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openDisplays(),
                        store: store,
                        failureMessage: "Could not open Displays settings."
                    )
                } label: {
                    Label("Display Settings", systemImage: "display")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            store.refreshAsync(kind)
        }
    }

    private var displayTitle: String {
        if kind == .displaySleep { return "Display sleep action" }
        if snapshot.isAvailable { return snapshot.isOn ? "True Tone enabled" : "True Tone disabled" }
        return "True Tone unavailable"
    }

    private var actionTitle: String {
        if kind == .displaySleep {
            return store.isActionBusy(kind) ? "Sleeping..." : "Sleep Display"
        }
        return snapshot.isOn ? "Turn Off" : "Turn On"
    }
}

private struct LowPowerModePreferencesPanel: View {
    @ObservedObject var store: SwitchStore

    private var snapshot: SwitchSnapshot {
        store.snapshots[.lowPowerMode] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "battery.25percent",
                title: snapshot.isAvailable ? (snapshot.isOn ? "Low Power Mode enabled" : "Low Power Mode available") : "Low Power Mode unavailable",
                message: snapshot.warning ?? "Low Power Mode uses macOS power mode support reported by pmset."
            )

            HStack(spacing: 10) {
                Button {
                    store.toggle(.lowPowerMode)
                } label: {
                    Label(snapshot.isOn ? "Turn Off" : "Turn On", systemImage: "battery.25percent")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(.lowPowerMode))

                Button {
                    store.refreshAsync(.lowPowerMode)
                } label: {
                    Label("Refresh Status", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(.lowPowerMode))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBattery(),
                        store: store,
                        failureMessage: "Could not open Battery settings."
                    )
                } label: {
                    Label("Battery", systemImage: "battery.50percent")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            store.refreshAsync(.lowPowerMode)
        }
    }
}

private struct ChargeLimitPreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var sliderLevel = Double(ChargeLimitPolicy.defaultLimit)
    @State private var helperReady = false
    @Environment(\.locale) private var locale

    private var snapshot: SwitchSnapshot {
        store.snapshots[.chargeLimit] ?? .off
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusSummaryRow(
                symbol: "battery.75percent",
                title: snapshot.isAvailable ? (snapshot.isOn ? "Charge Limit enabled" : "Charge Limit available") : "Charge Limit unavailable",
                message: snapshot.warning ?? "Charge Limit sets the macOS charge limit, including levels below the 80% that System Settings offers."
            )

            if !store.chargeLimitAcceptsLevels {
                Text(LocalizedStringKey(ChargeLimitStatus.releaseOnlyExplanation))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !helperReady {
                // First, because nothing below works until the helper is allowed.
                VStack(alignment: .leading, spacing: 8) {
                    Text("Authorize Charge Limit once with your Mac password. Later changes and updates do not ask again.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Authorize Charge Limit") { store.installPrivilegedHelper(for: .chargeLimit) }
                            .disabled(store.privilegedHelperInstalling || !snapshot.isAvailable)
                        if store.privilegedHelperInstalling { ProgressView().controlSize(.small) }
                    }
                }

                Divider()
            }

            HStack(spacing: 10) {
                Text("Limit:")
                Slider(
                    value: $sliderLevel,
                    in: Double(ChargeLimitPolicy.minimum)...Double(ChargeLimitPolicy.maximum),
                    step: 1
                ) {
                    Text("Charge limit")
                } onEditingChanged: { editing in
                    // Sent once, when the drag ends: macOS adopts each target slowly.
                    if !editing { store.setChargeLimitLevel(Int(sliderLevel.rounded())) }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
                Text(verbatim: ChargeLimitStatus.percent(Int(sliderLevel.rounded())))
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
                Stepper(
                    "Charge limit",
                    value: Binding(
                        get: { store.chargeLimitLevel },
                        set: { store.setChargeLimitLevel($0, debounced: true) }
                    ),
                    in: ChargeLimitPolicy.minimum...ChargeLimitPolicy.maximum
                )
                .labelsHidden()
            }
            .disabled(!snapshot.isAvailable || !store.chargeLimitAcceptsLevels)

            HStack(spacing: 10) {
                Button {
                    store.toggle(.chargeLimit)
                } label: {
                    Label(snapshot.isOn ? "Turn Off" : "Turn On", systemImage: "battery.75percent")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!snapshot.isAvailable || store.isActionBusy(.chargeLimit))

                Button {
                    refreshHelperStatus()
                    store.refreshAsync(.chargeLimit)
                } label: {
                    Label("Refresh Status", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isActionBusy(.chargeLimit))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBattery(),
                        store: store,
                        failureMessage: "Could not open Battery settings."
                    )
                } label: {
                    Label("Battery", systemImage: "battery.50percent")
                }
                .buttonStyle(.bordered)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Above the limit, the Mac runs on battery while plugged in until it reaches the limit.")
                Text("macOS occasionally charges to full to calibrate the battery, whatever the limit.")
                // Looked up by its exact text: a literal percent sign is escaped in a LocalizedStringKey.
                Text(verbatim: L10n.localizedResource("System Settings may show 0% while the limit is below 80%.", locale: locale))
                Text("Turn the switch off before removing Mac Switch. Otherwise the limit stays in macOS.")
                Text("You can always change or remove the limit in System Settings > Battery > Charging.")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if helperReady {
                PrivilegedHelperStatusRow(store: store, readyTitle: "Charge Limit access is ready")
            }
        }
        .onAppear {
            sliderLevel = Double(store.chargeLimitLevel)
            refreshHelperStatus()
            store.refreshAsync(.chargeLimit)
        }
        .onChange(of: store.chargeLimitLevel) { _, level in
            sliderLevel = Double(level)
        }
        .onChange(of: store.privilegedHelperRevision) { _, _ in
            refreshHelperStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshHelperStatus()
        }
    }

    private func refreshHelperStatus() {
        DispatchQueue.global(qos: .utility).async {
            let ready = SleepHelperClient.shared.isReady
            DispatchQueue.main.async { helperReady = ready }
        }
    }
}

/// Shown once the helper is installed: its status and a way to take it off the Mac.
private struct PrivilegedHelperStatusRow: View {
    @ObservedObject var store: SwitchStore
    let readyTitle: String

    var body: some View {
        HStack(spacing: 10) {
            Label(LocalizedStringKey(readyTitle), systemImage: "checkmark.shield")
                .font(.system(size: 12))
            if store.privilegedHelperNeedsUpdate {
                Button("Update Helper") { store.installPrivilegedHelper(for: .keepAwake) }
                    .controlSize(.small)
                    .disabled(store.privilegedHelperInstalling)
            }
            Button("Remove Helper") { store.uninstallPrivilegedHelper() }
                .controlSize(.small)
                .disabled(store.privilegedHelperInstalling)
                .help(Text("Removes the helper from this Mac. Charge Limit and lid-closed Keep Awake ask for your password again the next time they need it."))
        }
    }
}

private struct EnergyModePreferencesPanel: View {
    @ObservedObject var store: SwitchStore
    @State private var selectedMode = EnergyModePreferences.storedSelection
    @State private var supportedModes: [EnergyModeSelection] = []
    @State private var isLoadingModes = false
    @State private var pendingModesRefresh = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isLoadingModes {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking supported power modes...")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else if supportedModes.isEmpty {
                RecoveryNotice(
                    symbol: "battery.50percent",
                    title: "Power modes are not available",
                    message: "macOS did not report Low Power or High Power mode support for this Mac."
                ) {
                    reportOpenResult(
                        SystemSettingsLinks.openBattery(),
                        store: store,
                        failureMessage: "Could not open Battery settings."
                    )
                }
            } else {
                Picker("Mode:", selection: $selectedMode) {
                    ForEach(supportedModes) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: selectedMode) { _, value in
                    EnergyModePreferences.selectedMode = value
                    store.refreshAsync(.energyMode)
                }
                .disabled(store.isActionBusy(.energyMode))
            }

            Text(description)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    loadSupportedModes(force: true)
                    store.refreshAsync(.energyMode)
                } label: {
                    Label("Refresh Modes", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingModes || store.isActionBusy(.energyMode))

                Button {
                    reportOpenResult(
                        SystemSettingsLinks.openBattery(),
                        store: store,
                        failureMessage: "Could not open Battery settings."
                    )
                } label: {
                    Label("Battery", systemImage: "battery.50percent")
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear {
            loadSupportedModes()
            store.refreshAsync(.energyMode)
        }
    }

    private var description: String {
        if isLoadingModes {
            return "macOS is reporting the power modes available on this Mac."
        }
        if supportedModes.isEmpty {
            return "macOS did not report Low Power or High Power mode support for this Mac."
        }
        if supportedModes.count == 1, let mode = supportedModes.first {
            return "\(mode.title) is the only power mode macOS reports for this Mac."
        }
        return "Choose which macOS power mode the Energy Mode switch toggles."
    }

    private func loadSupportedModes(force: Bool = false) {
        guard !isLoadingModes else {
            pendingModesRefresh = pendingModesRefresh || force
            return
        }
        isLoadingModes = true
        DispatchQueue.global(qos: .utility).async {
            let supported = EnergyModeSelection.supportedCases
            DispatchQueue.main.async {
                supportedModes = supported
                isLoadingModes = false
                let shouldRefreshAgain = pendingModesRefresh
                pendingModesRefresh = false
                reconcileSelection()
                if shouldRefreshAgain {
                    loadSupportedModes(force: true)
                }
            }
        }
    }

    private func reconcileSelection() {
        let supported = supportedModes
        let preferred = EnergyModePreferences.selectedMode(among: supported)
        selectedMode = preferred
        guard !supported.isEmpty else {
            return
        }
        if EnergyModePreferences.storedSelection != preferred {
            EnergyModePreferences.selectedMode = preferred
        }
    }
}

private struct AccessibilityPreferencesPanel: View {
    let kind: SwitchKind
    @ObservedObject var store: SwitchStore
    @State private var isTrusted = false
    @State private var isCheckingTrust = false
    @State private var pendingTrustCheck = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: trustIcon)
                    .foregroundStyle(trustColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trustTitle)
                        .font(.system(size: 14, weight: .medium))
                    Text(trustMessage)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                if reportOpenResult(
                    AccessibilityPermission.requestAndOpenSettings(),
                    store: store,
                    failureMessage: "Could not open Accessibility settings."
                ) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        refreshTrust(forceSwitchRefresh: true)
                    }
                }
            } label: {
                Label("Open System Settings", systemImage: "gearshape")
            }
            .buttonStyle(.bordered)

            Text(kind == .screenClean ? "Screen Cleaning locks keyboard and pointer input during cleaning mode." : "Lock Keyboard blocks keyboard input until you turn it off.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            refreshTrust()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshTrust(forceSwitchRefresh: true)
        }
    }

    private func refreshTrust() {
        refreshTrust(forceSwitchRefresh: false)
    }

    private func refreshTrust(forceSwitchRefresh: Bool) {
        guard !isCheckingTrust else {
            pendingTrustCheck = pendingTrustCheck || forceSwitchRefresh
            return
        }
        isCheckingTrust = true
        DispatchQueue.global(qos: .utility).async {
            let latest = AccessibilityPermission.isTrusted
            DispatchQueue.main.async {
                let shouldRefreshSwitch = forceSwitchRefresh || latest != isTrusted
                isTrusted = latest
                let shouldCheckAgain = pendingTrustCheck
                pendingTrustCheck = false
                isCheckingTrust = false
                if shouldRefreshSwitch {
                    store.refreshAsync(kind)
                }
                if shouldCheckAgain {
                    refreshTrust(forceSwitchRefresh: true)
                }
            }
        }
    }

    private var trustIcon: String {
        if isCheckingTrust && !isTrusted {
            return "clock.badge.questionmark"
        }
        return isTrusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
    }

    private var trustColor: Color {
        if isCheckingTrust && !isTrusted {
            return .secondary
        }
        return isTrusted ? .green : .orange
    }

    private var trustTitle: String {
        if isCheckingTrust && !isTrusted {
            return "Checking accessibility permission"
        }
        return isTrusted ? "Accessibility permission granted" : "Accessibility permission required"
    }

    private var trustMessage: String {
        isTrusted
            ? "\(kind.title) can block input events."
            : "Grant access in Privacy & Security to let \(kind.title) block input events."
    }
}

private extension SwitchKind {
    var preferenceDescription: String {
        switch self {
        case .stageManager:
            return "Toggles macOS Stage Manager and refreshes Dock so the change is applied immediately."
        case .hideWidgets:
            return "Hides desktop widgets in normal desktop mode and Stage Manager when supported by macOS."
        case .muteMicrophone:
            return "Mutes the default input device when macOS exposes mute or input-volume control."
        case .hideDesktopIcons:
            return "Hides or restores desktop icons by updating Finder and restarting it."
        case .darkMode:
            return "Use the Dark Mode options panel to choose manual, custom, or sunrise/sunset scheduling."
        case .keepAwake:
            return "Choose duration and lid-closed behavior directly from the Keep Awake row in the menu bar."
        case .screenSaver:
            return "Starts the system screen saver immediately from the dashboard action button."
        case .bluetoothAudio:
            return "Use the Bluetooth Audio options panel to choose a paired Bluetooth audio device."
        case .handoff:
            return "Allows supported tasks and Universal Clipboard to continue between this Mac and nearby iCloud devices."
        case .doNotDisturb:
            return "Control Do Not Disturb in the background with two installed shortcuts."
        case .nightShift:
            return "Use the Night Shift options panel to control its sunrise/sunset schedule mode."
        case .trueTone:
            return "Toggles True Tone when the current Mac and display report support for it."
        case .playMusic:
            return "Use the Play Music options panel to choose Automatic, Music, iTunes, or Spotify."
        case .showHiddenFiles:
            return "Shows or hides hidden files in Finder and restarts Finder to apply the change."
        case .displaySleep:
            return "Puts connected displays to sleep immediately from the dashboard action button."
        case .screenResolution:
            return "Use the Screen Resolution options panel to choose display and target mode."
        case .screenClean:
            return "Use the Accessibility options panel to grant permission before cleaning mode blocks input."
        case .lockKeyboard:
            return "Use the Accessibility options panel to grant permission before keyboard locking."
        case .lockScreen:
            return "Locks the Mac immediately from the dashboard action button."
        case .xcodeClean:
            return "Removes Xcode DerivedData contents and reports progress from the dashboard."
        case .emptyTrash:
            return "Empties Trash from the dashboard action button; if Trash is empty, it returns without asking Finder."
        case .ejectDisk:
            return "Use the Eject Disk options panel to exclude volumes that should never be ejected."
        case .emptyPasteboard:
            return "Clears the general pasteboard immediately from the dashboard action button."
        case .hideWindows:
            return "Hides regular running apps except Mac Switch from the dashboard action button."
        case .hideDock:
            return "Toggles Dock auto-hide and restarts Dock to apply the change."
        case .lowPowerMode:
            return "Toggles macOS Low Power Mode when this Mac reports support for it."
        case .energyMode:
            return "Use the Energy Mode options panel to choose the power mode this switch toggles."
        case .chargeLimit:
            return "Use the Charge Limit options panel to choose the level macOS stops charging at."
        }
    }
}

struct ScreenCleanOverlayView: View {
    let onExit: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 58, weight: .regular))
                    .symbolRenderingMode(.hierarchical)

                VStack(spacing: 8) {
                    Text("Screen Cleaning Mode")
                        .font(.system(size: 38, weight: .semibold))
                    Text("Keyboard input is locked while you clean")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                    Text("Failsafe exits automatically after 10 minutes")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.44))
                }

                Button(action: onExit) {
                    Label("Exit Screen Cleaning", systemImage: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.88))
                        .frame(minWidth: 210, minHeight: 46)
                        .padding(.horizontal, 8)
                        .background(.white, in: Capsule())
                        .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("screen-clean-exit-button")
            }
            .foregroundStyle(.white.opacity(0.9))
        }
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
