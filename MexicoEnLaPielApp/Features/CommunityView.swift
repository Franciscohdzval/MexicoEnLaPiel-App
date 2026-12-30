import SwiftUI
import UIKit

struct CommunityView: View {
    let contributions: [CommunityContribution]
    let onAdd: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if contributions.isEmpty {
                    ContentUnavailableView {
                        Label("Tu voz también cuenta", systemImage: "person.3.fill")
                    } description: {
                        Text("Comparte una receta, una bebida o un lugar especial para comenzar a reunir historias de México.")
                    } actions: {
                        Button("Hacer mi primer aporte", action: onAdd)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List(contributions) { contribution in
                        VStack(alignment: .leading, spacing: 9) {
                            if let photoData = contribution.photoData, let image = UIImage(data: photoData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 180)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            HStack {
                                Label(contribution.kind.title, systemImage: contribution.kind.symbol)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(contribution.kind.accentColor)
                                Spacer()
                                Text(contribution.createdAt, style: .date)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(contribution.title)
                                .font(.headline)
                                .foregroundStyle(AppColors.verde)
                            Text([contribution.municipality, contribution.region]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(contribution.details)
                                .font(.subheadline)
                            Text("Por \(contribution.authorName?.isEmpty == false ? contribution.authorName! : "Colaborador")")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                        .listRowBackground(AppColors.crema)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Comunidad")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onAdd) {
                        Label("Aportar", systemImage: "plus")
                    }
                }
            }
        }
    }
}
