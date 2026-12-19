import SwiftUI

struct ReviewCards: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var revealed = false
    @State private var adding = false
    @State private var editing: Card?
    @State private var hint = false
    @State private var now = Date()
    private var pending: [Card] { study.dueCards(subject:study.progress.cardSubject,at:now) }

    var body: some View {
        VStack(spacing:16) {
            HStack {
                SubjectMenu(value:$study.progress.cardSubject,all:true,own:true)
                Spacer()
                Text("\(pending.count) 张待背").font(.subheadline).foregroundStyle(.secondary)
                Button { adding = true } label:{ Image(systemName:"plus").frame(width:44,height:44) }.accessibilityLabel("新建卡片")
            }
            if let card = pending.first {
                ScrollView {
                    VStack(alignment:.leading,spacing:24) {
                        HStack {
                            Text(study.seed.subject(card.subject_id)).font(.caption.bold()).foregroundStyle(Color.sea)
                            Spacer()
                            if card.id < 0 { Button("编辑") { editing = card } }
                        }
                        StudyText(card.front_md,heading:true)
                        if !card.mnemonic_hint.isEmpty {
                            DisclosureGroup("提示",isExpanded:$hint) { StudyText(card.mnemonic_hint).padding(.top,8) }
                                .foregroundStyle(.secondary)
                        }
                        if revealed {
                            Divider()
                            StudyText(card.back_md)
                                .transition(.opacity.combined(with:.offset(y:reduced ? 0 : 6)))
                        }
                    }.padding(24).frame(maxWidth:.infinity,minHeight:260,alignment:.topLeading)
                        .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:28,style:.continuous))
                }.id(card.id)
                if revealed {
                    HStack(spacing:7) {
                        ForEach(1...4,id:\.self) { rating in
                            Button {
                                study.review(card,rating:rating)
                                now = .now
                                revealed = false
                                hint = false
                            } label: {
                                Text(Rating.labels[rating-1]).font(.subheadline.bold())
                                    .frame(maxWidth:.infinity,minHeight:52)
                                    .foregroundStyle(rating == 3 ? Color.paper : Color.primary)
                                    .background(rating == 3 ? Color.sea : Color.primary.opacity(0.07),in:Capsule())
                            }.accessibilityIdentifier("rate-\(rating)").buttonStyle(SoftPress())
                        }
                    }
                } else {
                    MainButton(title:"翻开答案",icon:"rectangle.portrait.rotate") {
                        withAnimation(reduced ? nil : .snappy) { revealed = true }
                    }.accessibilityIdentifier("reveal")
                }
            } else {
                ContentUnavailableView("暂时没有待背卡片",systemImage:"checkmark.circle",description:Text("到期后会自动出现，也可以添加自己的卡片。"))
            }
        }
        .padding(20)
        .onChange(of:study.progress.cardSubject) { _,_ in revealed = false; hint = false }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(30))
                if !revealed { now = .now }
            }
        }
        .sheet(isPresented:$adding) { CardEditor(card:Card(id:(study.progress.cards.map(\.id).min() ?? 0)-1,subject_id:study.progress.cardSubject == 0 ? -1 : study.progress.cardSubject,front_md:"",back_md:"",mnemonic_hint:"")) }
        .sheet(item:$editing) { CardEditor(card:$0) }
    }
}

struct CardEditor: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.dismiss) private var dismiss
    @State var card: Card
    @State private var composing = false
    var body: some View {
        NavigationStack {
            SLDetailLayout(key: "detail.card-editor", description: "正面提问，背面留下解释。", icon: "rectangle.stack", composing: $composing) {
            Form {
                SubjectMenu(value:$card.subject_id,own:true)
                Section("正面") { TextField("问题或概念",text:$card.front_md,axis:.vertical).lineLimit(2...7) }
                Section("背面") { TextField("答案和解析",text:$card.back_md,axis:.vertical).lineLimit(3...10) }
                TextField("提示（可选）",text:$card.mnemonic_hint,axis:.vertical)
            }
            }.navigationTitle("知识卡").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") {
                            guard !composing else { return }
                            if let i = study.progress.cards.firstIndex(where: { $0.id == card.id }) { study.progress.cards[i] = card }
                            else { study.progress.cards.insert(card,at:0) }
                            dismiss()
                        }.disabled(composing || card.front_md.isEmpty || card.back_md.isEmpty).accessibilityIdentifier("save-card")
                    }
                }
        }
    }
}
