import SwiftUI

struct CertificatesView: View {
    @EnvironmentObject private var store: AppStoreManager
    @State private var showingAddSheet = false

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        df.locale = Locale(identifier: "th_TH")
        return df
    }()

    var body: some View {
        NavigationStack {
            Group {
                if store.certificates.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "key.viewfinder")
                            .font(.system(size: 52))
                            .foregroundColor(.accentColor)
                        Text("ยังไม่มีใบรับรองของคุณ")
                            .font(.title3.weight(.semibold))
                        Text("แอปนี้เป็นแบบนำเข้าใบรับรองเอง (BYOC)\nกรุณานำเข้าไฟล์ .p12 + รหัสผ่าน และ .mobileprovision ของคุณเองเพื่อเริ่มเซ็นแอป")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                        Button {
                            showingAddSheet = true
                        } label: {
                            Label("เพิ่มใบรับรอง (.p12 + .mobileprovision)", systemImage: "plus.circle.fill")
                                .font(.headline)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    List {
                        Section {
                            ForEach(store.certificates) { cert in
                                certRow(cert)
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    store.deleteCertificate(store.certificates[idx])
                                }
                            }
                        } header: {
                            Text("ใบรับรองที่บันทึกไว้ (\(store.certificates.count))")
                        } footer: {
                            Text("รหัสผ่านไฟล์ .p12 ถูกเก็บรักษาอย่างปลอดภัยใน iOS Keychain บนเครื่องนี้เท่านั้น")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("ใบรับรอง")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("เพิ่มใบรับรอง", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddCertificateSheet()
            }
        }
    }

    private func certRow(_ cert: CertificateItem) -> some View {
        let isSelected = store.activeCertificate?.id == cert.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(cert.displayTitle)
                            .font(.headline)
                        if isSelected {
                            StatusPill(text: "ใช้งานอยู่", color: .accentColor)
                        }
                    }
                    if !cert.provision.profileName.isEmpty {
                        Text(cert.provision.profileName)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Text("App ID: \(cert.provision.allowedBundleId)")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    store.selectCertificate(cert)
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(isSelected ? .accentColor : .secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                StatusPill(text: cert.provision.shortTypeBadge, color: .blue)
                if let exp = cert.provision.expirationDate {
                    StatusPill(
                        text: cert.provision.isExpired
                            ? "หมดอายุแล้ว (\(Self.dateFormatter.string(from: exp)))"
                            : "หมดอายุ \(Self.dateFormatter.string(from: exp))",
                        color: cert.provision.isExpired ? .red : .secondary
                    )
                }
            }

            HStack(spacing: 8) {
                ocspBadge(for: cert)
                Spacer()
                Button {
                    Task {
                        await store.checkOCSP(for: cert)
                    }
                } label: {
                    if cert.ocspStatus == .checking {
                        ProgressView()
                    } else {
                        Label("ตรวจ OCSP", systemImage: "shield.lefthalf.filled")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(cert.ocspStatus == .checking)
            }

            if let msg = cert.ocspMessage, !msg.isEmpty {
                Text(msg)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func ocspBadge(for cert: CertificateItem) -> some View {
        switch cert.ocspStatus {
        case .good:
            StatusPill(text: cert.ocspStatus.thaiLabel, color: .green)
        case .revoked:
            StatusPill(text: cert.ocspStatus.thaiLabel, color: .red)
        case .checking:
            StatusPill(text: cert.ocspStatus.thaiLabel, color: .orange)
        case .unknown:
            StatusPill(text: cert.ocspStatus.thaiLabel, color: .secondary)
        }
    }
}
