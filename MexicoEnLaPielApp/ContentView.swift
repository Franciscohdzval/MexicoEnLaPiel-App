import SwiftUI

struct ContentView: View {
    private let chile = Color(red: 0.62, green: 0.17, blue: 0.12)
    private let crema = Color(red: 0.98, green: 0.96, blue: 0.91)
    private let verde = Color(red: 0.16, green: 0.38, blue: 0.28)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 10) {
                        Image(systemName: "sun.max.fill")
                            .font(.title2)
                            .foregroundStyle(chile)

                        Text("MÉXICO EN LA PIEL")
                            .font(.subheadline.weight(.bold))
                            .tracking(2.2)
                            .foregroundStyle(verde)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        Text("México se
lleva dentro.")
                            .font(.system(size: 42, weight: .bold, design: .serif))
                            .foregroundStyle(verde)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Un recorrido por los lugares, sabores y tradiciones que hacen único a México.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(5)
                    }

                    HStack(spacing: 12) {
                        detailCard(symbol: "mountain.2.fill", title: "Lugares", subtitle: "Pueblos y paisajes")
                        detailCard(symbol: "fork.knife", title: "Sabores", subtitle: "Cocina regional")
                    }

                    Button(action: {}) {
                        HStack {
                            Text("Explorar México")
                            Spacer()
                            Image(systemName: "arrow.right")
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(18)
                        .background(chile, in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("La exploración estará disponible en una próxima versión")

                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(chile)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Hecho con orgullo")
                                .font(.headline)
                                .foregroundStyle(verde)
                            Text("Una app para celebrar la cultura mexicana.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(crema, in: RoundedRectangle(cornerRadius: 18))
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(chile)
    }

    private func detailCard(symbol: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(chile)
            Text(title)
                .font(.headline)
                .foregroundStyle(verde)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .padding(16)
        .background(crema, in: RoundedRectangle(cornerRadius: 18))
    }
}

#Preview {
    ContentView()
}
