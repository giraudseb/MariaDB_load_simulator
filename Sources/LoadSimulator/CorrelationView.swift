import SwiftUI

struct CorrelationView: View {
    @EnvironmentObject var model: AppModel
    @State private var readSite: SiteID = .dc2
    @State private var table = "dc1_data"
    @State private var originFilter: SiteID?
    @State private var cols: [String] = []
    @State private var rows: [[String]] = []
    @State private var fetchError: String?
    @State private var auto = true

    private var allTables: [String] { SiteID.allTables }

    private func owner(of table: String) -> SiteID? {
        SiteID.allCases.first { table.hasPrefix($0.prefix + "_") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    LogoView()
                    Text("Corrélation de l'origine des données").font(.headline)
                    Spacer()
                    Toggle("Actualisation auto (3 s)", isOn: $auto)
                    Button("Actualiser") { Task { await reload() } }
                }
                if !model.isConnected {
                    Text("Connectez-vous depuis la fenêtre principale pour afficher les données.")
                        .foregroundStyle(.secondary)
                }
                GroupBox("Destinations attendues pour les données de chaque site") { expectedEditor }
                GroupBox("Présence des données : table (ligne) lue sur un datacenter (colonne)") { matrixView }
                GroupBox("Contenu d'une table") { rowsView }
            }
            .padding(14)
        }
        .frame(minWidth: 880, minHeight: 700)
        .task {
            while !Task.isCancelled {
                if auto && model.isConnected { await reload() }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        .task(id: "\(readSite.rawValue)|\(table)|\(originFilter?.rawValue ?? 0)") { await loadRows() }
    }

    private func reload() async {
        await model.refreshMatrix()
        await loadRows()
    }

    private func loadRows() async {
        guard model.isConnected else { return }
        let r = await model.fetchRows(readSite: readSite, table: table, origin: originFilter)
        cols = r.cols
        rows = r.rows
        fetchError = r.error
    }

    private var expectedEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
            GridRow {
                Text("Données de")
                ForEach(SiteID.allCases) { d in Text("→ \(d.name)") }
            }.font(.caption).foregroundStyle(.secondary)
            ForEach(SiteID.allCases) { o in
                GridRow {
                    Text(o.name).font(.callout)
                    ForEach(SiteID.allCases) { d in
                        Toggle("", isOn: Binding(
                            get: { model.expected[o]?.contains(d) ?? false },
                            set: { on in
                                if on { model.expected[o, default: []].insert(d) } else { model.expected[o]?.remove(d) }
                            }))
                            .labelsHidden()
                    }
                }
            }
        }
        Text("\(SiteID.centralTable) : écrite par les quatre sites, attendue sur les quatre sites.")
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private enum CellKind { case ok, violation, missing, empty, error }

    private func evaluate(table: String, read: SiteID) -> (CellKind, String, String) {
        let o = owner(of: table)
        guard let cell = model.matrix[AppModel.cellKey(table, read)] else { return (.empty, "…", "") }
        let isExpected = o.map { model.expected[$0]?.contains(read) ?? false } ?? true
        if let e = cell.error {
            if e.contains("doesn't exist") {
                return isExpected ? (.missing, "table absente", e) : (.empty, "table absente", e)
            }
            if e.contains("Unknown column") { return (.error, "colonne manquante", e) }
            return (.error, "erreur", e)
        }
        let foreign = cell.origins.filter { o != nil && $0.key != o!.name && $0.key != "?" && $0.value > 0 }
        let detail = cell.origins.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: " ")
        if (cell.total > 0 && !isExpected) || !foreign.isEmpty { return (.violation, "\(cell.total)  \(detail)", detail) }
        if cell.total > 0 { return (.ok, "\(cell.total)  \(detail)", detail) }
        let ownTotal = o.map { model.matrix[AppModel.cellKey(table, $0)]?.total ?? 0 }
            ?? (SiteID.allCases.map { model.matrix[AppModel.cellKey(table, $0)]?.total ?? 0 }.max() ?? 0)
        if isExpected && ownTotal > 0 { return (.missing, "0  attendu", "") }
        return (.empty, "0", "")
    }

    private func color(_ k: CellKind) -> Color {
        switch k {
        case .ok: return .green
        case .violation: return .red
        case .missing: return .orange
        case .error: return .gray
        case .empty: return .secondary
        }
    }

    private var matrixView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text("Table")
                    ForEach(SiteID.allCases) { s in Text("lu sur \(s.name)") }
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(allTables, id: \.self) { t in
                    GridRow {
                        Text(t).font(.system(size: 12, design: .monospaced))
                        ForEach(SiteID.allCases) { s in
                            let (kind, text, tip) = evaluate(table: t, read: s)
                            Text(text)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .frame(width: 170, alignment: .leading)
                                .background(color(kind).opacity(kind == .empty ? 0.08 : 0.2), in: RoundedRectangle(cornerRadius: 5))
                                .help(tip.isEmpty ? text : tip)
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                Label("conforme", systemImage: "circle.fill").foregroundStyle(.green)
                Label("inattendu", systemImage: "circle.fill").foregroundStyle(.red)
                Label("attendu mais absent", systemImage: "circle.fill").foregroundStyle(.orange)
                Label("erreur de lecture", systemImage: "circle.fill").foregroundStyle(.gray)
                Spacer()
                if let d = model.matrixUpdated {
                    Text("Mis à jour à \(d.formatted(date: .omitted, time: .standard))").foregroundStyle(.secondary)
                }
            }.font(.caption)
        }
    }

    private var rowsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Lu sur", selection: $readSite) {
                    ForEach(SiteID.allCases) { Text($0.name).tag($0) }
                }.pickerStyle(.segmented).frame(width: 260)
                Picker("Table", selection: $table) {
                    ForEach(allTables, id: \.self) { Text($0).tag($0) }
                }.frame(width: 230)
                Picker("Origine", selection: $originFilter) {
                    Text("Toutes").tag(SiteID?.none)
                    ForEach(SiteID.allCases) { Text($0.name).tag(SiteID?.some($0)) }
                }.frame(width: 160)
            }
            if let e = fetchError {
                Text(e).font(.caption).foregroundStyle(.red)
            } else if rows.isEmpty {
                Text("Aucune ligne.").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 2) {
                        GridRow { ForEach(cols, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) } }
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            GridRow {
                                ForEach(Array(row.enumerated()), id: \.offset) { i, v in
                                    let isOrigin = i < cols.count && cols[i] == "origin_site"
                                    Text(v)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(isOrigin && (owner(of: table).map { v != $0.name } ?? false) ? .red : .primary)
                                }
                            }
                        }
                    }
                }
                .frame(height: 300)
                Text("Affiche les 100 dernières lignes. L'origine est en rouge si elle diffère du propriétaire de la table.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
