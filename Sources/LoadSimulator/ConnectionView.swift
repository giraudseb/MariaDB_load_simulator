import SwiftUI

struct ConnectionView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LogoView()
            Text("Connexion").font(.title2)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Adresse IP ou hôte")
                    TextField("127.0.0.1", text: $model.config.host)
                }
                GridRow {
                    Text("Base de données")
                    TextField("Nom de la base", text: $model.config.database)
                }
                ForEach(SiteID.allCases) { site in
                    GridRow {
                        Text("Port \(site.name)")
                        HStack {
                            TextField("Port", value: $model.config.ports[site.rawValue - 1], format: .number.grouping(.never))
                                .frame(width: 80)
                            if let r = model.testResults[site] {
                                Text(r).font(.caption)
                                    .foregroundStyle(r == "OK" || r == "Tables prêtes" ? .green : .red)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
                GridRow {
                    Text("Utilisateur")
                    TextField("Utilisateur", text: $model.user)
                }
                GridRow {
                    Text("Mot de passe")
                    SecureField("Mot de passe", text: $model.password)
                }
            }

            HStack {
                Toggle("Mémoriser les identifiants (Trousseau macOS)", isOn: $model.remember)
                Spacer()
                Button("Oublier les identifiants") { model.forgetCredentials() }
            }

            HStack {
                Button("Préparer les tables") { Task { await model.prepareTables() } }
                    .disabled(model.busy || model.config.database.isEmpty)
                Spacer()
                if model.isConnected { Button("Fermer") { model.showConnection = false } }
                Button("Se connecter") { Task { await model.connect() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.config.database.isEmpty || model.user.isEmpty)
            }
            Text("« Préparer les tables » crée les tables dcN_* dans la base indiquée, uniquement si elles n'existent pas.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 560)
    }
}
