import SwiftUI

struct RootView: View {
    let model: AppModel

    var body: some View {
        if model.showsSettings {
            Text("Core: KMP")
            Text("Storage: \(model.storage.label)")
            ForEach(StorageVariant.allCases, id: \.self) { storage in
                Button(storage.label) { model.choose(storage) }
            }
            Button("Done") { model.showsSettings = false }
        } else {
            Text("Products")
                .font(.largeTitle)
            Button("Settings") { model.showsSettings = true }
            ProductListView(model: model.list)
        }
    }
}
