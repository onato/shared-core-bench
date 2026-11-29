import SwiftUI

struct ProductDetailView: View {
    let result: DetailResult

    var body: some View {
        switch result {
        case let .found(product):
            ProductDetailContent(product: product)
        case .notFound:
            Text("Product not found")
        case .storageFailed:
            Text("Couldn't load this product")
        }
    }
}

private struct ProductDetailContent: View {
    let product: ProductDetail

    var body: some View {
        List {
            Text(product.title)
            Text(product.description)
            if let brand = product.brand { Text("Brand: \(brand)") }
            Text("Category: \(product.category)")
            Text("\(dollars(product.discountedPrice)), was \(dollars(product.price))")
            Text("Rating: \(String(describing: product.ratingBucket).capitalized)")
            Text(stockLabel(product.stockStatus))
            Text("Tags: \(product.tags.joined(separator: ", "))")
        }
    }
}

private func stockLabel(_ status: StockStatus) -> String {
    switch status {
    case .inStock: "In stock"
    case .lowStock: "Low stock"
    case .outOfStock: "Out of stock"
    }
}
