import SwiftUI

struct ReviewCards: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @State private var revealed = false
    @State private var adding = false
    @State private var editing: Card?
    @State private var hint = false
    @State private var now = Date()
    private var pending: [Card] { study.dueCards(subject: study.progress.cardSubject, at: now) }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                SubjectMenu(value: $study.progress.cardSubject, all: true, own: true)
                Spacer()
                Text("\(pending.count) 张待背")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                Button { adding = true } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        .frame(width: 40, height: 40)
                        .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                }
                .buttonStyle(SLObsidianPressStyle())
                .accessibilityLabel("新建卡片")
            }

            if let card = pending.first {
                let subjectColor = SLStudyPalette.subjectColor(id: card.subject_id)
                ScrollView {
                    SLStudyCard(cornerRadius: 26, padding: 22) {
                        VStack(alignment: .leading, spacing: 20) {
                            HStack(spacing: 8) {
                                Circle().fill(subjectColor).frame(width: 7, height: 7)
                                Text(study.seed.subject(card.subject_id))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(subjectColor)
                                Spacer()
                                if card.id < 0 {
                                    Button("编辑") { editing = card }
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                }
                            }

                            StudyText(card.front_md, heading: true)

                            if !card.mnemonic_hint.isEmpty {
                                SLStudyInset(cornerRadius: 16, padding: 12) {
                                    DisclosureGroup("记忆提示", isExpanded: $hint) {
                                        StudyText(card.mnemonic_hint).padding(.top, 8)
                                    }
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                }
                            }

                            if revealed {
                                SLStudyDivider()
                                StudyText(card.back_md)
                                    .transition(.opacity.combined(with: .offset(y: reduced ? 0 : 6)))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
                    }
                }
                .id(card.id)

                if revealed {
                    HStack(spacing: 8) {
                        ForEach(1...4, id: \.self) { rating in
                            let isGood = rating == 3
                            Button {
                                study.review(card, rating: rating)
                                now = .now
                                revealed = false
                                hint = false
                            } label: {
                                Text(Rating.labels[rating - 1])
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 52)
                                    .foregroundStyle(isGood ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                    .background {
                                        if isGood {
                                            Capsule().fill(SLStudyPalette.primaryFill(for: scheme))
                                        } else {
                                            Capsule()
                                                .fill(scheme == .dark ? Color.white.opacity(0.09) : SLMistPalette.ceramicGrey)
                                                .overlay(
                                                    Capsule().strokeBorder(
                                                        scheme == .dark ? SLStudyPalette.darkStroke() : SLMistPalette.insetDivider,
                                                        lineWidth: 0.75
                                                    )
                                                )
                                        }
                                    }
                            }
                            .accessibilityIdentifier("rate-\(rating)")
                            .buttonStyle(SLObsidianPressStyle())
                        }
                    }
                } else {
                    MainButton(title: "翻开答案", icon: "rectangle.portrait.rotate") {
                        withAnimation(reduced ? nil : .snappy) { revealed = true }
                    }
                    .accessibilityIdentifier("reveal")
                }
            } else {
                ContentUnavailableView(
                    "暂时没有待背卡片",
                    systemImage: "checkmark.circle",
                    description: Text("到期后会自动出现，也可以添加自己的卡片。")
                )
            }
        }
        .padding(20)
        .onChange(of: study.progress.cardSubject) { _, _ in revealed = false; hint = false }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if !revealed { now = .now }
            }
        }
        .sheet(isPresented: $adding) {
            CardEditor(card: Card(
                id: (study.progress.cards.map(\.id).min() ?? 0) - 1,
                subject_id: study.progress.cardSubject == 0 ? -1 : study.progress.cardSubject,
                front_md: "",
                back_md: "",
                mnemonic_hint: ""
            ))
        }
        .sheet(item: $editing) { CardEditor(card: $0) }
    }
}

struct CardEditor: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.dismiss) private var dismiss
    @State var card: Card

    var body: some View {
        NavigationStack {
            Form {
                SubjectMenu(value: $card.subject_id, own: true)
                    .slStudyRowSurface()
                Section("正面") {
                    TextField("问题或概念", text: $card.front_md, axis: .vertical)
                        .lineLimit(2...7)
                        .slStudyRowSurface()
                }
                Section("背面") {
                    TextField("答案和解析", text: $card.back_md, axis: .vertical)
                        .lineLimit(3...10)
                        .slStudyRowSurface()
                }
                TextField("提示（可选）", text: $card.mnemonic_hint, axis: .vertical)
                    .slStudyRowSurface()
            }
            .scrollContentBackground(.hidden)
            .slStudyBackdrop(.studioPaper)
            .navigationTitle("知识卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let i = study.progress.cards.firstIndex(where: { $0.id == card.id }) { study.progress.cards[i] = card }
                        else { study.progress.cards.insert(card, at: 0) }
                        dismiss()
                    }
                    .disabled(card.front_md.isEmpty || card.back_md.isEmpty)
                }
            }
        }
    }
}
