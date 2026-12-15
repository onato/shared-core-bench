import SwiftUI

struct RootView: View {
    let model: AppModel

    var body: some View {
        if model.showsSettings {
            Text("Core: \(model.core.label)")
            if model.list == nil {
                Text(couldNotOpen)
            }
            ForEach(CoreKind.allCases, id: \.self) { core in
                Button(core.label) { model.choose(core) }
            }
            Text("Storage: \(model.storage.label)")
            ForEach(StorageVariant.allCases, id: \.self) { storage in
                Button(storage.label) { model.choose(storage) }
            }
            Button("Done") { model.showsSettings = false }
        } else {
            Text("Products")
                .font(.largeTitle)
            Button("Settings") { model.showsSettings = true }
            if let list = model.list {
                ProductListView(model: list)
            } else {
                Text(couldNotOpen)
            }
        }
    }

    private var couldNotOpen: String {
        "Couldn't open \(model.core.shortLabel) \(model.storage.label.lowercased())"
    }
}
