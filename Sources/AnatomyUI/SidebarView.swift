import SwiftUI
import AnatomyCore
import AnatomyRender

/// Pannello sinistro: ricerca, sistemi anatomici con visibilità e opacità,
/// albero gerarchico delle strutture, strati, segnalibri e viste salvate.
struct SidebarView: View {
    @Bindable var model: AppModel
    /// Su iPhone l'elenco sta in un foglio: scelto un movimento, si chiude.
    var onMovementPicked: () -> Void = {}
    @State private var expandedSection: Section? = .districts
    @State private var newViewName = ""

    enum Section: String, CaseIterable, Identifiable {
        case districts, systems, tree, layers, bookmarks, views
        var id: String { rawValue }
        var title: String {
            switch self {
            case .districts: return "Distretti"
            case .systems:   return "Sistemi anatomici"
            case .tree:      return "Strutture"
            case .layers:    return "Strati e taglio"
            case .bookmarks: return "Segnalibri"
            case .views:     return "Viste salvate"
            }
        }
        var symbol: String {
            switch self {
            case .districts: return "figure.stand"
            case .systems:   return "square.stack.3d.up"
            case .tree:      return "list.bullet.indent"
            case .layers:    return "square.3.layers.3d"
            case .bookmarks: return "bookmark"
            case .views:     return "camera.viewfinder"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ModeSwitcher(model: model)
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 8)
            if model.mode == .biomechanics {
                Divider()
                MovementListView(model: model, onPick: onMovementPicked)
            } else {
                searchField
                presetRow
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if !model.searchResults.isEmpty {
                            searchResultsSection
                        } else {
                            ForEach(Section.allCases) { section in
                                disclosure(section)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollContentBackground(.hidden)
            }
            Divider()
            footer
        }
        .frame(minWidth: 238)
    }

    // MARK: Ricerca

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Cerca struttura, sistema, funzione…", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.callout)
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .glassPanel(.subtle, in: Capsule(), interactive: false)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// Viste anatomiche pronte: dalla superficie al piano profondo.
    private var presetRow: some View {
        GlassGroup(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(SystemPreset.allCases) { preset in
                    let active = model.activePreset == preset
                    Button {
                        model.apply(systemPreset: preset)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: preset.symbol).font(.system(size: 12))
                            Text(preset.italianName)
                                .font(.system(size: 8, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(active ? Color.white : Color.secondary)
                    .glassPanel(active ? .accent : .subtle,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .help("Mostra: \(preset.italianName)")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                SectionHeader(title: "\(model.searchResults.count) risultati")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)

            ForEach(model.searchResults) { hit in
                Button {
                    model.selectConcept(hit.conceptID)
                    model.focusSelection()
                } label: {
                    HStack(spacing: 7) {
                        Circle().fill(Theme.color(hit.system)).frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(hit.nameIT ?? hit.nameEN).font(.callout).lineLimit(1)
                            if hit.nameIT != nil {
                                Text(hit.nameEN).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Sezioni

    @ViewBuilder
    private func disclosure(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    expandedSection = expandedSection == section ? nil : section
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: section.symbol)
                        .font(.system(size: 11))
                        .frame(width: 14)
                        .foregroundStyle(.secondary)
                    Text(section.title).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expandedSection == section ? 90 : 0))
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expandedSection == section {
                switch section {
                case .districts:
                    DistrictPicker(model: model, height: 230)
                        .padding(.vertical, 8)
                case .systems:   systemsList
                case .tree:      treeList
                case .layers:    layersControls
                case .bookmarks: bookmarksList
                case .views:     savedViewsList
                }
            }
        }
    }

    private var systemsList: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Button("Tutti") { model.showAllSystems() }
                Button("Nessuno") {
                    for s in AnatomySystem.allCases { model.setVisible(false, system: s) }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .font(.caption)
            .padding(.horizontal, 12).padding(.bottom, 2)

            ForEach(AnatomySystem.allCases.filter { (model.systemCounts[$0] ?? 0) > 0 }, id: \.rawValue) { system in
                SystemRow(model: model, system: system)
            }
        }
        .padding(.bottom, 6)
    }

    private var treeList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("", selection: Binding(get: { model.treeKind }, set: { model.setTreeKind($0) })) {
                ForEach(AppModel.TreeKind.allCases, id: \.rawValue) { k in
                    Text(k.italianName).tag(k)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)

            if model.treeRoots.isEmpty {
                Text("Nessuna gerarchia disponibile in questo dataset.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
            }
            ForEach(model.treeRoots) { root in
                TreeNodeView(model: model, node: root, depth: 0, initiallyExpanded: true)
            }
        }
        .padding(.bottom, 6)
    }

    private var layersControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rimozione progressiva degli strati")
                    .font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(model.layerDepthMin) },
                                      set: { model.setLayerDepthMin(Int($0.rounded())) }),
                       in: 0...5, step: 1)
                Text(layerDescription)
                    .font(.caption2).foregroundStyle(.tertiary)
            }

            Divider()

            Toggle("Piano di taglio", isOn: Binding(get: { model.clipEnabled },
                                                    set: { model.setClip(enabled: $0) }))
                .font(.caption)
            if model.clipEnabled {
                Picker("Piano", selection: Binding(get: { model.clipAxis },
                                                   set: { model.setClip(axis: $0) })) {
                    ForEach(ClipPlane.Axis.allCases, id: \.rawValue) { a in
                        Text(a.italianName).tag(a)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                Slider(value: Binding(get: { Double(model.clipOffset) },
                                      set: { model.setClip(offset: Float($0)) }),
                       in: -900...900)
                HStack {
                    Text("\(Int(model.clipOffset)) mm").font(Theme.monoDigits).foregroundStyle(.secondary)
                    Spacer()
                    Button(model.clipFlipped ? "Lato opposto" : "Inverti lato") {
                        model.setClip(flipped: !model.clipFlipped)
                    }
                    .buttonStyle(.plain).foregroundStyle(.tint).font(.caption)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Vista esplosa").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(model.explode) },
                                      set: { model.setExplode(Float($0)) }), in: 0...1)
            }

            Toggle("Sfuma le strutture non selezionate",
                   isOn: Binding(get: { model.ghostOthers }, set: { model.setGhostOthers($0) }))
                .font(.caption)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var layerDescription: String {
        switch model.layerDepthMin {
        case 0: return "Tutti gli strati visibili"
        case 1: return "Cute rimossa"
        case 2: return "Rimossi cute e muscoli superficiali"
        case 3: return "Rimossi anche tendini e vasi superficiali"
        case 4: return "Restano scheletro, cartilagini e organi profondi"
        default: return "Solo scheletro"
        }
    }

    private var bookmarksList: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.bookmarks.isEmpty {
                Text("Nessun segnalibro. Usa l'icona del segnalibro nella scheda anatomica.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
            }
            ForEach(model.bookmarks) { hit in
                Button {
                    model.selectConcept(hit.conceptID)
                    model.focusSelection()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "bookmark.fill").font(.system(size: 9)).foregroundStyle(.tint)
                        Text(hit.nameIT ?? hit.nameEN).font(.callout).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 6)
    }

    private var savedViewsList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Nome della vista", text: $newViewName)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                Button {
                    model.saveCurrentView(name: newViewName)
                    newViewName = ""
                } label: {
                    Image(systemName: "plus")
                }
                .help("Salva la vista corrente")
            }
            .padding(.horizontal, 12)

            if model.hasPreviousSession {
                Button {
                    model.restorePreviousSession()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Text("Riprendi la sessione precedente").font(.callout).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Riporta sistemi, strati, tagli e inquadratura a com'erano alla chiusura")
                .padding(.horizontal, 12).padding(.vertical, 2)

                Divider().padding(.horizontal, 12).padding(.vertical, 4)
            }

            ForEach(model.savedViews) { view in
                HStack(spacing: 6) {
                    Button {
                        model.restore(view: view)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "camera.viewfinder").font(.system(size: 10)).foregroundStyle(.secondary)
                            Text(view.name).font(.callout).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        model.delete(view: view)
                    } label: {
                        Image(systemName: "trash").font(.system(size: 9))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12).padding(.vertical, 2)
            }
        }
        .padding(.bottom, 6)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let m = model.manifest {
                Text(m.displayName).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                Text("\(m.structureCount) strutture · \(m.license)")
                    .font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}

/// Riga di un sistema anatomico: visibilità, conteggio, opacità.
private struct SystemRow: View {
    @Bindable var model: AppModel
    let system: AnatomySystem
    @State private var showOpacity = false

    var body: some View {
        let visible = model.visibleSystems.contains(system)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Button {
                    model.setVisible(!visible, system: system)
                } label: {
                    ZStack {
                        Circle()
                            .fill(Theme.color(system))
                            .frame(width: 13, height: 13)
                            .opacity(visible ? 1 : 0.22)
                        if visible {
                            Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1)
                                .frame(width: 13, height: 13)
                        }
                    }
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(visible ? "Nascondi \(system.italianName)" : "Mostra \(system.italianName)")

                Text(system.italianName)
                    .font(.callout)
                    .foregroundStyle(visible ? Color.primary : Color.secondary.opacity(0.75))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if visible, let o = model.systemOpacity[system], o < 0.99 {
                    Text("\(Int(o * 100))%")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tint)
                }

                Text("\(model.systemCounts[system] ?? 0)")
                    .font(Theme.monoDigits).foregroundStyle(.tertiary)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { showOpacity.toggle() }
                } label: {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 10))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(showOpacity ? Color.accentColor : Color.secondary.opacity(0.55))
                .help("Trasparenza del sistema")
            }
            .padding(.horizontal, 12).padding(.vertical, 3)
            .background(visible ? Color.primary.opacity(0.035) : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { model.setOnly(system: system) }

            if showOpacity {
                Slider(value: Binding(get: { Double(model.systemOpacity[system] ?? 1) },
                                      set: { model.setOpacity(Float($0), system: system) }),
                       in: 0.05...1)
                    .controlSize(.mini)
                    .padding(.horizontal, 38).padding(.bottom, 5)
                    .transition(.opacity)
            }
        }
    }
}

/// Nodo dell'albero gerarchico, con figli caricati solo all'apertura.
private struct TreeNodeView: View {
    @Bindable var model: AppModel
    let node: TaxonomyNode
    let depth: Int
    var initiallyExpanded = false

    @State private var expanded = false
    @State private var children: [TaxonomyNode] = []
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button {
                    expanded.toggle()
                    if expanded && !loaded {
                        children = model.children(of: node.id)
                        loaded = true
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 10)
                        .opacity(node.meshDescendants > 1 || !node.hasMesh ? 1 : 0)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)

                Button {
                    model.selectConcept(node.id)
                    model.focusSelection()
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.color(node.system)).frame(width: 6, height: 6)
                        Text(node.displayName)
                            .font(.system(size: 12))
                            .lineLimit(1)
                        if node.meshDescendants > 1 {
                            Text("\(node.meshDescendants)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.quaternary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, CGFloat(10 + min(depth, 7) * 11))   // l'indentazione si ferma: i rami profondi restano leggibili
            .padding(.trailing, 10)
            .padding(.vertical, 1.5)

            if expanded {
                ForEach(children) { child in
                    TreeNodeView(model: model, node: child, depth: depth + 1)
                }
            }
        }
        .onAppear {
            if initiallyExpanded && !loaded {
                expanded = true
                children = model.children(of: node.id)
                loaded = true
            }
        }
    }
}
