import SwiftUI

struct LocalInstallSheetView: View {
    @EnvironmentObject private var store: AppStoreManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let ipa: IPAItem

    @StateObject private var server = LocalInstallServer()
    @State private var installURL: URL?
    @State private var startupError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 4)

                AppIconThumbnail(image: store.iconImage(for: ipa), fallbackName: ipa.name, size: 84)

                VStack(spacing: 4) {
                    Text(ipa.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(ipa.bundleId)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                    Text("\(ipa.versionDisplay) • \(ipa.formattedSize)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                statusCard

                if let installURL {
                    Button {
                        openURL(installURL)
                    } label: {
                        Label("เปิดหน้าต่างติดตั้ง iOS อีกครั้ง", systemImage: "arrow.down.app.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("คำแนะนำขณะติดตั้ง:")
                        .font(.caption.weight(.semibold))
                    Text("1. เมื่อมีหน้าต่างถามให้กด \"ติดตั้ง (Install)\"")
                    Text("2. เปิดหน้านี้ค้างไว้สักครู่จนแถบส่งไฟล์ครบ 100% (ปกติ 2–5 วินาที) แล้วค่อยกลับไปดูแอปที่หน้าจอโฮม")
                    Text("3. หากเข้าแอปครั้งแรกแล้วขึ้นไม่เชื่อถือผู้พัฒนา ให้ไปที่ การตั้งค่า > ทั่วไป > VPN และการจัดการอุปกรณ์ เพื่อกดเชื่อถือ")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Spacer()
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ติดตั้งลงเครื่อง (Semi-Local)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("เสร็จสิ้น") {
                        server.stop()
                        dismiss()
                    }
                }
            }
            .onAppear {
                startLocalInstall()
            }
            .onDisappear {
                server.stop()
            }
        }
    }

    private var statusCard: some View {
        VStack(spacing: 12) {
            if let startupError {
                Label(startupError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .font(.subheadline)
            } else {
                HStack(spacing: 10) {
                    switch server.phase {
                    case .completed:
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.green)
                    case .failed:
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundColor(.red)
                    default:
                        ProgressView()
                    }

                    Text(server.statusText)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if server.phase == .transferring || server.phase == .completed {
                    ProgressView(value: server.progress)
                        .tint(server.phase == .completed ? .green : .accentColor)

                    HStack {
                        Text(ByteCountFormatter.string(fromByteCount: server.bytesSentTotal, countStyle: .file))
                        Spacer()
                        Text("\(Int(server.progress * 100))%")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
                }

                if server.activePort > 0 {
                    Text("Local Server: 127.0.0.1:\(server.activePort)")
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func startLocalInstall() {
        startupError = nil
        let fileURL = store.ipaURL(for: ipa)
        let routeName = "\(ipa.id.uuidString).ipa"

        Task {
            do {
                let port = try await server.startServing(ipaURL: fileURL, routeFileName: routeName)
                guard let itms = LocalInstallServer.buildSemiLocalInstallURL(
                    ipa: ipa,
                    port: port,
                    routeFileName: routeName,
                    plistEndpointBase: store.plistGeneratorURL
                ) else {
                    startupError = "URL ของตัวสร้าง manifest.plist ไม่ถูกต้อง กรุณาตรวจสอบในหน้าตั้งค่า (ต้องขึ้นต้นด้วย https://)"
                    return
                }

                installURL = itms
                // Brief pause to guarantee NWListener socket is accepting before iOS appstored connects
                try? await Task.sleep(nanoseconds: 250_000_000)
                openURL(itms)
            } catch {
                startupError = "เปิดเซิร์ฟเวอร์ในเครื่องไม่สำเร็จ: \(error.localizedDescription)"
            }
        }
    }
}
