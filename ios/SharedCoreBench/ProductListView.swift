import SwiftUI

struct ProductListView: View {
    let model: ProductListModel

    var body: some View {
        NavigationStack {
            list.navigationDestination(isPresented: isDetailShown) {
                if let opened = model.opened { ProductDetailView(result: opened) }
            }
            .searchable(text: Bindable(model).query.text)
        }
    }

    private var isDetailShown: Binding<Bool> {
        Binding(get: { model.opened != nil }, set: { if !$0 { model.closeDetail() } })
    }

    private var list: some View {
        List {
            ForEach(model.products, id: \.id) { product in
                Button { model.openDetail(product.id) } label: { ProductCell(product: product) }
            }
            if model.failure != nil {
                Text("Couldn't load products")
                Button("Retry") { Task { await model.retry() } }
            } else if model.endReached {
                if model.products.isEmpty { Text(model.query.text.isEmpty ? "No products" : "No products match") }
            } else {
                ProgressView()
                    .task(id: model.products.count) { await model.loadMore() }
            }
        }
        .refreshable { await model.refresh() }
    }
}

private struct ProductCell: View {
    let product: ProductSummary

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(product.title)
                HStack {
                    Text(dollars(product.discountedPrice))
                    if product.discountedPrice != product.price {
                        Text(dollars(product.price)).strikethrough()
                    }
                }
            }
            Spacer()
            Text(String(format: "%.1f", product.rating))
        }
    }
}

/// `String(format:)` without a locale is not localized, so the decimal separator is `.` everywhere.
func dollars(_ amount: Double) -> String {
    String(format: "$%.2f", amount)
}
