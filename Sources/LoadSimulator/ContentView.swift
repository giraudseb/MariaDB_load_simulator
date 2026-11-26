import SwiftUI
import Charts

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LogoView()
                Text("Géo-cluster load simulator").font(.headline)
                Spacer()
                Button("Tout démarrer") { setAll(true) }
                Button("Tout arrêter") { setAll(false) }
                Button("Corrélation") { openWindow(id: "correlation") }
                Button("Connexion…") { model.showConnection = true }
            }
            .padding(12)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                SidebarView()
                    .frame(width: 250)
                Divider()
                DashboardView()
            }
        }
        .frame(minWidth: 1000, minHeight: 700)
        .sheet(isPresented: $model.showConnection) {
            ConnectionView().environmentObject(model)
        }
    }

    private func setAll(_ on: Bool) {
        guard model.isConnected else { model.showConnection = true; return }
        for i in model.sites.indices {
            model.sites[i].enabled = on
            model.apply(model.sites[i].id)
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach($model.sites) { $site in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(site.id.name).font(.headline)
                            Text(site.id.role).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Toggle("", isOn: $site.enabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .onChange(of: site.enabled) { _, _ in
                                    if model.isConnected { model.apply(site.id) } else { site.enabled = false; model.showConnection = true }
                                }
                        }
                        HStack {
                            Text("Débit").font(.caption)
                            Slider(value: $site.rate, in: 0...20, step: 1)
                                .onChange(of: site.rate) { _, _ in model.apply(site.id) }
                            Text("\(Int(site.rate)) req/s").font(.caption).monospacedDigit().frame(width: 56, alignment: .trailing)
                        }
                        MixRow(label: "SELECT", value: $site.mix.select, percent: site.mix.percent(site.mix.select)) { model.apply(site.id) }
                        MixRow(label: "INSERT", value: $site.mix.insert, percent: site.mix.percent(site.mix.insert)) { model.apply(site.id) }
                        MixRow(label: "UPDATE", value: $site.mix.update, percent: site.mix.percent(site.mix.update)) { model.apply(site.id) }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(12)
        }
    }
}

struct MixRow: View {
    let label: String
    @Binding var value: Double
    let percent: Int
    let onChange: () -> Void

    var body: some View {
        HStack {
            Text(label).font(.caption).frame(width: 50, alignment: .leading)
            Slider(value: $value, in: 0...100, step: 5)
                .onChange(of: value) { _, _ in onChange() }
            Text("\(percent) %").font(.caption).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }
}

struct DashboardView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ForEach(model.sites) { site in SiteCard(site: site) }
                }
                GroupBox("Débit par site, 60 dernières secondes") {
                    Chart {
                        ForEach(model.sites) { site in
                            ForEach(Array(site.history.enumerated()), id: \.offset) { i, v in
                                LineMark(x: .value("Temps", i), y: .value("req/s", v))
                                    .foregroundStyle(by: .value("Site", site.id.name))
                            }
                        }
                    }
                    .chartYScale(domain: 0...22)
                    .frame(height: 140)
                }
                GroupBox("Réplication") { ReplicationTable() }
                GroupBox("Journal") { LogView() }
            }
            .padding(12)
        }
    }
}

struct SiteCard: View {
    let site: SiteState

    var color: Color {
        switch site.state {
        case "Actif": return .green
        case "Erreur": return .red
        case "Connexion…": return .orange
        default: return .gray
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(site.id.name).font(.headline)
            }
            Text("\(site.qps) req/s").font(.title2).monospacedDigit()
            Text("\(site.errors) erreur(s)").font(.caption)
                .foregroundStyle(site.errors > 0 ? .red : .secondary)
            Text(site.state).font(.caption).foregroundStyle(.secondary)
            Text(site.gtid).font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ReplicationTable: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.repl.isEmpty {
            Text("En attente de la première lecture…").font(.caption).foregroundStyle(.secondary)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text("Site"); Text("Source"); Text("Retard"); Text("IO"); Text("SQL"); Text("Écart GTID"); Text("GTID")
                }.font(.caption).foregroundStyle(.secondary)
                ForEach(model.repl) { r in
                    GridRow {
                        Text(r.id.name)
                        Text(r.source)
                        Text(r.lag.map { "\($0) s" } ?? "—")
                        Text(r.io).foregroundStyle(r.io == "Yes" ? .green : (r.io == "—" ? .secondary : .red))
                        Text(r.sql).foregroundStyle(r.sql == "Yes" ? .green : (r.sql == "—" ? .secondary : .red))
                        Text(r.gtidGap.map { "\($0)" } ?? "—")
                        Text(r.gtid).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    }
                    .font(.callout)
                    if let e = r.error {
                        GridRow { Text(e).font(.caption).foregroundStyle(.red).gridCellColumns(7) }
                    }
                }
            }
        }
    }
}

struct LogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.log.suffix(12).reversed()) { l in
                Text("\(l.time.formatted(date: .omitted, time: .standard))  \(l.site?.name ?? "—")  \(l.text)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(l.isError ? .red : .secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
