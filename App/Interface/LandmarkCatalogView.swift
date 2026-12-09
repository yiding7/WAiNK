import SwiftUI

struct LandmarkCatalogView: View {
    let places: [Landmark]
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var matches: [Landmark] {
        places.filter { place in
            search.isEmpty || ([place.name.zh, place.name.en, place.city.zh, place.city.en] + place.aliases)
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }.sorted { $0.name.display.localizedStandardCompare($1.name.display) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List(matches) { place in
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name.display).font(.headline)
                    Text(place.city.display).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("已收录地标")
            .searchable(text: $search, prompt: Text("名称或城市"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .tint(ScannerTheme.rose)
    }
}
