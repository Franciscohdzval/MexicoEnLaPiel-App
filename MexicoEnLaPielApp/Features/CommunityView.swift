import SwiftUI
import UIKit

struct CommunityComment: Identifiable, Codable {
    var id: String = UUID().uuidString
    var author: String
    var message: String
    var createdAt: Date = .now
}

struct CommunityView: View {
    let contributions: [CommunityContribution]
    let onAdd: () -> Void

    @AppStorage("userProfile.name") private var profileName = ""
    @AppStorage("community.comments.v1") private var commentsData = Data()

    private var commentsByPost: [String: [CommunityComment]] {
        (try? JSONDecoder().decode([String: [CommunityComment]].self, from: commentsData)) ?? [:]
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("UN ARCHIVO VIVO").font(.system(size: 10, weight: .bold)).tracking(1.8).foregroundStyle(AppColors.oro)
                        Text("La cultura se\ncomparte.")
                            .font(.system(size: 35, weight: .semibold, design: .serif)).tracking(-1.1).foregroundStyle(AppColors.tinta)
                        Text("Cada receta, bebida y lugar guarda una historia. Aquí empiezan las tuyas.")
                            .font(.subheadline).lineSpacing(3).foregroundStyle(AppColors.tinta.opacity(0.61))
                    }
                    .padding(.horizontal, 20).padding(.top, 20)

                    Button(action: onAdd) {
                        HStack(spacing: 13) {
                            Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 42, height: 42).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Añade una historia").font(.subheadline.weight(.semibold))
                                Text("Tu aporte ayuda a mantenerla viva").font(.caption).foregroundStyle(.white.opacity(0.72))
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.white).padding(14)
                        .background(AppColors.verdeFondo, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain).padding(.horizontal, 18)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .lastTextBaseline) {
                            Text("Aportes de la comunidad").font(.system(size: 21, weight: .semibold, design: .serif)).foregroundStyle(AppColors.tinta)
                            Spacer()
                            Text("\(contributions.count)").font(.caption.weight(.semibold)).foregroundStyle(AppColors.tinta.opacity(0.48))
                        }.padding(.horizontal, 20)

                        if contributions.isEmpty {
                            emptyState.padding(.horizontal, 18)
                        } else {
                            LazyVStack(spacing: 15) {
                                ForEach(contributions) { contribution in
                                    let postID = FeedPost(contribution: contribution).id
                                    ContributionCard(
                                        contribution: contribution,
                                        comments: commentsByPost[postID, default: []],
                                        onSendComment: { message in addComment(message, to: postID) }
                                    )
                                }
                            }.padding(.horizontal, 16)
                        }
                    }
                    Spacer(minLength: 20)
                }
                .frame(width: geometry.size.width, alignment: .leading)
            }
            .background { PremiumPageBackground() }
            }
            .navigationTitle("Comunidad").navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppColors.crema, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 13) {
            Image(systemName: "quote.opening").font(.system(size: 20, weight: .medium)).foregroundStyle(AppColors.oro)
                .frame(width: 54, height: 54).background(AppColors.oro.opacity(0.10), in: Circle())
            Text("Todo empieza con alguien que decide compartir.")
                .font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(AppColors.tinta)
            Text("Sé la primera persona en sumar un sabor, un rincón o una tradición que te importa.")
                .font(.subheadline).lineSpacing(3).foregroundStyle(AppColors.tinta.opacity(0.61))
            Button(action: onAdd) {
                Label("Compartir mi primera historia", systemImage: "arrow.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.verde).padding(.top, 3)
            }.buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColors.linea.opacity(0.58), lineWidth: 1))
    }

    private func addComment(_ message: String, to postID: String) -> String? {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMessage.isEmpty else { return nil }
        if let issue = ContributionModeration.textIssue(in: [trimmedMessage]) {
            return issue
        }
        var updated = commentsByPost
        updated[postID, default: []].append(
            CommunityComment(author: profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Colaborador" : profileName, message: trimmedMessage)
        )
        commentsData = (try? JSONEncoder().encode(updated)) ?? Data()
        return nil
    }
}

private struct ContributionCard: View {
    let contribution: CommunityContribution
    let comments: [CommunityComment]
    let onSendComment: (String) -> String?
    @State private var showingComments = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let data = contribution.photoData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 220).frame(maxWidth: .infinity).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            }
            HStack {
                HStack(spacing: 5) {
                    CulturalKindSymbol(kind: contribution.kind, size: 15)
                    Text(contribution.kind.title)
                }.font(.caption.weight(.semibold)).foregroundStyle(contribution.kind.accentColor)
                Spacer()
                Text(contribution.createdAt, style: .date).font(.caption2.weight(.medium)).foregroundStyle(AppColors.tinta.opacity(0.48))
            }
            Text(contribution.title).font(.system(size: 23, weight: .semibold, design: .serif)).tracking(-0.4).foregroundStyle(AppColors.tinta)
            Label([contribution.municipality, contribution.region].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "), systemImage: "mappin.and.ellipse")
                .font(.caption.weight(.medium)).foregroundStyle(AppColors.tinta.opacity(0.52))
            CulturalStorySections(kind: contribution.kind, history: contribution.details, preparation: contribution.preparation)
            Text("Por \(contribution.authorName?.isEmpty == false ? contribution.authorName! : "Colaborador")")
                .font(.caption.weight(.semibold)).foregroundStyle(AppColors.verde)

            if !comments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(comments.suffix(2)) { comment in
                        (Text(comment.author).fontWeight(.semibold) + Text("  \(comment.message)"))
                            .font(.caption)
                            .foregroundStyle(AppColors.tinta.opacity(0.78))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            HStack(spacing: 16) {
                Button { showingComments = true } label: {
                    Label("Comentar", systemImage: "bubble.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColors.verde)
                }
                .buttonStyle(.plain)
                Button { showingComments = true } label: {
                    Text(comments.isEmpty ? "Sé la primera persona en comentar" : "Ver los \(comments.count) comentarios")
                        .font(.caption)
                        .foregroundStyle(AppColors.tinta.opacity(0.56))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(14).background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(AppColors.linea.opacity(0.48), lineWidth: 1))
        .shadow(color: AppColors.tinta.opacity(0.045), radius: 16, y: 7)
        .sheet(isPresented: $showingComments) {
            CommunityCommentsSheet(title: contribution.title, comments: comments, onSend: onSendComment)
        }
    }
}

private struct CommunityCommentsSheet: View {
    let title: String
    let comments: [CommunityComment]
    let onSend: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var moderationMessage = ""
    @State private var showingModerationAlert = false
    @FocusState private var commentFieldFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if comments.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.system(size: 24))
                                .foregroundStyle(AppColors.oro)
                            Text("Empieza la conversación")
                                .font(.system(size: 22, weight: .semibold, design: .serif))
                                .foregroundStyle(AppColors.tinta)
                            Text("Comparte una recomendación, una pregunta o un recuerdo sobre (title).")
                                .font(.subheadline)
                                .foregroundStyle(AppColors.tinta.opacity(0.6))
                        }
                        .padding(.vertical, 24)
                    } else {
                        ForEach(comments) { comment in
                            HStack(alignment: .top, spacing: 10) {
                                Text(comment.author.first.map(String.init)?.uppercased() ?? "•")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(AppColors.crema)
                                    .frame(width: 34, height: 34)
                                    .background(AppColors.verdeFondo, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(comment.author).font(.subheadline.weight(.semibold)).foregroundStyle(AppColors.tinta)
                                        Spacer()
                                        Text(comment.createdAt, style: .relative)
                                            .font(.caption2).foregroundStyle(AppColors.tinta.opacity(0.45))
                                    }
                                    Text(comment.message)
                                        .font(.subheadline)
                                        .foregroundStyle(AppColors.tinta.opacity(0.78))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(13)
                            .background(AppColors.superficie, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background { PremiumPageBackground() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    ModerationNotice(fields: [draft])
                    HStack(spacing: 10) {
                    TextField("Añade un comentario…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($commentFieldFocused)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(AppColors.superficieElevada, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? AppColors.tinta.opacity(0.25) : AppColors.verde)
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Enviar comentario")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial)
            }
            .navigationTitle("Comentarios")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .tint(AppColors.verde)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert("Revisión del comentario", isPresented: $showingModerationAlert) {
            Button("Entendido", role: .cancel) { }
        } message: {
            Text(moderationMessage)
        }
    }

    private func send() {
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        if let issue = onSend(message) {
            moderationMessage = issue
            showingModerationAlert = true
            return
        }
        draft = ""
    }
}
