import SwiftUI
import EmberCore

/// Find or enter a TV, connect, and walk through the Allow prompt.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var found: [(host: String, model: String)] = []
    @State private var scanning = false
    @State private var scanned = false
    @State private var manual = ""
    @State private var connecting: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Connect a TV").font(.title2.weight(.semibold))
            ForEach(Array(SetupGuide.steps.enumerated()), id: \.element.id) { i, step in
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        Circle().fill(Theme.coal).frame(width: 40, height: 40)
                        Image(systemName: step.symbol).foregroundStyle(Theme.ember)
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(i + 1). \(step.title)").font(.headline)
                        Text(step.detail).font(.callout).foregroundStyle(Theme.ashDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            HStack {
                Button(scanning ? "Scanning…" : "Scan network", action: scan).disabled(scanning)
                if scanning { ProgressView().controlSize(.small) }
            }
            if scanned && found.isEmpty && !scanning {
                Text("No TVs found. Check ADB debugging is on and the TV is on this Wi-Fi. If your TV is on a different network, type its address below.")
                    .foregroundStyle(Theme.ashDim)
            }
            ForEach(found, id: \.host) { tv in
                HStack {
                    Image(systemName: "tv")
                    VStack(alignment: .leading) {
                        Text(tv.model)
                        Text(tv.host).font(.caption).foregroundStyle(Theme.ashDim)
                    }
                    Spacer()
                    Button("Connect") { connect(tv.host) }.disabled(connecting != nil)
                }
            }

            HStack {
                TextField("TV's IP address", text: $manual)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { connect(manual) }
                Button("Connect") { connect(manual) }
                    .disabled(DeviceAddress(parsing: manual) == nil || connecting != nil)
            }

            pairingMessage
            Spacer()
        }
        .padding(28)
        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
    }

    private var pairingMessage: some View { StatusBanner() }

    private func scan() {
        scanning = true
        found = []
        Task {
            let scanner = SubnetScanner()
            var hosts: [String] = []
            for cidr in SubnetScanner.localIPv4CIDRs() { hosts += await scanner.scan(cidr: cidr) }
            // Only list them: connecting here would pop an Allow prompt on
            // every Android device on the network. Connect happens on click.
            found = hosts.map { ($0, "Device with ADB debugging on") }
            scanning = false
            scanned = true
        }
    }

    private func connect(_ raw: String) {
        guard let addr = DeviceAddress(parsing: raw) else { return }
        connecting = raw
        Task {
            await model.connect(addr)
            connecting = nil
        }
    }
}
