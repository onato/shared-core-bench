import SwiftUI

struct ProductListView: View {
    let model: ProductListModel

    var body: some View {
        List {
            ForEach(model.products, id: \.id) { product in
                ProductCell(product: product)
            }
            if model.failure != nil {
                Text("Couldn't load products")
                Button("Retry") { Task { await model.retry() } }
            } else if model.endReached {
                if model.products.isEmpty { Text("No products") }
            } else {
                ProgressView()
                    .task(id: model.products.count) { await model.loadMore() }
            }
        }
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
private func dollars(_ amount: Double) -> String {
    String(format: "$%.2f", amount)
}
