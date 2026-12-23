import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: AppStoreManager
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryView(onSignedSuccess: {
                selectedTab = 1
            })
            .tabItem {
                Label("คลัง .ipa", systemImage: "square.stack.3d.up.fill")
            }
            .tag(0)

            SignedAppsView()
                .tabItem {
                    Label("เซ็นแล้ว", systemImage: "checkmark.seal.fill")
                }
                .badge(store.signedIPAs.count)
                .tag(1)

            CertificatesView()
                .tabItem {
                    Label("ใบรับรอง", systemImage: "key.fill")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("ตั้งค่า", systemImage: "gearshape.fill")
                }
                .tag(3)
        }
        .alert(
            "แจ้งเตือน",
            isPresented: Binding(
                get: { store.alertMessage != nil },
                set: { if !$0 { store.alertMessage = nil } }
            )
        ) {
            Button("ตกลง", role: .cancel) {
                store.alertMessage = nil
            }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }
}

struct AppIconThumbnail: View {
    let image: UIImage?
    let fallbackName: String
    var size: CGFloat = 52

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.accentColor, Color.indigo],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Text(String(fallbackName.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundColor(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16))
            .foregroundColor(color)
            .clipShape(Capsule())
    }
}
