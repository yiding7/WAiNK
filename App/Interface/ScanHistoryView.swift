import SwiftUI

struct LandmarkCard: View {
    let place: Landmark

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("地标已发现", systemImage: "mappin.and.ellipse").font(.caption.weight(.semibold)).foregroundStyle(ScannerTheme.rose)
            Text(place.name.display).font(.title3.bold())
            Label(place.city.display, systemImage: "location").font(.subheadline)
            Text(place.intro.display).font(.callout).foregroundStyle(ScannerTheme.mist)
        }
        .padding(14).frame(maxWidth: 280, alignment: .leading)
        .background(ScannerTheme.midnight.opacity(0.94), in: RoundedRectangle(cornerRadius: 15))
        .accessibilityElement(children: .combine)
    }
}

struct ScanHistoryView: View {
    @ObservedObject var history: ScanHistory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(history.entries) { entry in
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(entry.date.formatted(date: .long, time: .shortened)).foregroundStyle(ScannerTheme.mist)
                            switch entry.discovery {
                            case .vehicle(let result): VehicleResultCard(result: result)
                            case .landmark(let place): LandmarkCard(place: place)
                            }
                        }.padding().frame(maxWidth: .infinity, alignment: .leading)
                    }.background(ScannerTheme.skyline).navigationTitle("扫描结果")
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: icon(entry.discovery)).foregroundStyle(ScannerTheme.rose)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.discovery.title).font(.headline)
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .overlay {
                if history.entries.isEmpty {
                    ContentUnavailableView("暂无扫描记录", systemImage: "clock",
                                           description: Text("成功识别的车辆和地标会出现在这里。"))
                }
            }
            .navigationTitle("扫描历史")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .tint(ScannerTheme.rose)
    }

    private func icon(_ discovery: Discovery) -> String {
        switch discovery { case .vehicle: "car.fill"; case .landmark: "mappin.and.ellipse" }
    }
}
