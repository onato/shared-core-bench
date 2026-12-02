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
            if let lastUpdated = model.lastUpdated {
                Text("Updated \(lastUpdated, format: .dateTime.hour().minute().second())")
                    .accessibilityIdentifier("lastUpdated")
            }
            FilterControls(model: model)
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

private struct FilterControls: View {
    let model: ProductListModel

    var body: some View {
        HStack {
            TextField("Min price", text: Bindable(model).minPriceText)
            TextField("Max price", text: Bindable(model).maxPriceText)
        }
        .keyboardType(.numbersAndPunctuation)
        Menu("Category: \(model.query.category ?? "All")") {
            ForEach(model.categoryNames(), id: \.self) { name in
                Button(name) { model.query.category = name }
            }
        }
        Menu("Sort: \(name(of: model.query.sort))") {
            ForEach(Sort.allCases, id: \.self) { sort in
                Button(name(of: sort)) { model.query.sort = sort }
            }
        }
        Button("Clear filters") { model.clearFilters() }
    }

    private func name(of sort: Sort) -> String {
        switch sort {
        case .id: "Default"
        case .priceAsc: "Price: low to high"
        case .priceDesc: "Price: high to low"
        case .ratingDesc: "Rating: high to low"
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
func dollars(_ amount: Double) -> String {
    String(format: "$%.2f", amount)
}
